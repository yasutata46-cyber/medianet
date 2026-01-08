;; MediaNet: Blockchain Media Registry
;; ------------------------------------------------------------
;; A simple on-chain registry to:
;; - Register media assets (ownership + metadata)
;; - Register news sources and crowd-attest them toward "verified"
;; - Submit news items referencing an asset and a source
;; - Community votes to verify or dispute news items
;;
;; Constraints:
;; - No cross-contract calls
;; - No traits
;; - Clean, minimal logic focused on core features
;; ------------------------------------------------------------

;; ------------------------------------------------------------
;; Constants and error codes
;; ------------------------------------------------------------
(define-constant CONTRACT-NAME "MediaNet")

;; status codes for news
(define-constant STATUS-PENDING u0)
(define-constant STATUS-VERIFIED u1)
(define-constant STATUS-DISPUTED u2)
(define-constant STATUS-REVOKED u3)

;; error codes
(define-constant ERR-NOT-ADMIN u100)
(define-constant ERR-ADMIN-SET u101)
(define-constant ERR-THRESH-BOUNDS u102)

(define-constant ERR-ASSET-EXISTS u200)
(define-constant ERR-ASSET-NOT-FOUND u201)
(define-constant ERR-NOT-OWNER u202)

(define-constant ERR-SOURCE-NOT-FOUND u300)
(define-constant ERR-ALREADY-ATTESTED u301)

(define-constant ERR-NEWS-NOT-FOUND u400)
(define-constant ERR-ALREADY-VOTED u401)
(define-constant ERR-NEWS-FINAL u402)
(define-constant ERR-NEWS-NOT-PENDING u403)

;; threshold bounds
(define-constant MIN-THRESHOLD u1)
(define-constant MAX-THRESHOLD u100)

;; String size limits
(define-constant MAX-TITLE 128)
(define-constant MAX-URI 256)
(define-constant MAX-NAME 64)
(define-constant MAX-DESC 280)

;; ------------------------------------------------------------
;; Data variables (state)
;; ------------------------------------------------------------
(define-data-var admin (optional principal) none)

(define-data-var asset-id-counter uint u0)
(define-data-var source-id-counter uint u0)
(define-data-var news-id-counter uint u0)

(define-data-var source-threshold uint u3)
(define-data-var news-threshold uint u3)

;; ------------------------------------------------------------
;; Maps (storage)
;; ------------------------------------------------------------
;; assets: id -> tuple
(define-map assets
  uint
  (tuple (hash (buff 32)) (owner principal) (title (string-ascii 128)) (uri (string-ascii 256)) (created-at uint))
)

;; asset hash -> id (reverse index)
(define-map assets-by-hash (buff 32) uint)

;; sources: id -> tuple
(define-map sources
  uint
  (tuple (name (string-ascii 64)) (url (string-ascii 256)) (creator principal) (verified bool) (attest-count uint))
)

;; track who attested a given source
(define-map source-attestors (tuple (id uint) (who principal)) bool)

;; news: id -> tuple
(define-map news
  uint
  (tuple (asset-id uint) (source-id uint) (submitter principal) (description (string-ascii 280)) (status uint) (pos-count uint) (neg-count uint) (created-at uint))
)

;; track who voted on news
(define-map news-votes (tuple (id uint) (who principal)) bool)

;; ------------------------------------------------------------
;; Utility: option helpers
;; ------------------------------------------------------------

(define-read-only (get-admin)
  (var-get admin)
)

(define-read-only (is-admin (who principal))
  (match (var-get admin)
    admin-p (is-eq admin-p who)
    false
  )
)

(define-read-only (now)
  u0
)

;; ------------------------------------------------------------
;; ID generators
;; ------------------------------------------------------------
(define-private (next-asset-id)
  (let ((n (+ u1 (var-get asset-id-counter))))
    (begin (var-set asset-id-counter n) n)
  )
)

(define-private (next-source-id)
  (let ((n (+ u1 (var-get source-id-counter))))
    (begin (var-set source-id-counter n) n)
  )
)

(define-private (next-news-id)
  (let ((n (+ u1 (var-get news-id-counter))))
    (begin (var-set news-id-counter n) n)
  )
)

;; ------------------------------------------------------------
;; Administration
;; ------------------------------------------------------------
(define-public (bootstrap-admin)
  (begin
    (if (is-some (var-get admin))
        (err ERR-ADMIN-SET)
        (begin (var-set admin (some tx-sender)) (ok true)))
  )
)

(define-public (set-thresholds (source-th uint) (news-th uint))
  (begin
    (if (is-admin tx-sender)
        (if (and (>= source-th MIN-THRESHOLD) (<= source-th MAX-THRESHOLD) (>= news-th MIN-THRESHOLD) (<= news-th MAX-THRESHOLD))
            (begin (var-set source-threshold source-th) (var-set news-threshold news-th) (ok true))
            (err ERR-THRESH-BOUNDS))
        (err ERR-NOT-ADMIN))
  )
)

;; ------------------------------------------------------------
;; Asset management
;; ------------------------------------------------------------
(define-public (register-asset (hash (buff 32)) (title (string-ascii 128)) (uri (string-ascii 256)))
  (begin
    (if (is-some (map-get? assets-by-hash hash))
        (err ERR-ASSET-EXISTS)
        (let ((id (next-asset-id)))
          (begin
            (map-set assets id {hash: hash, owner: tx-sender, title: title, uri: uri, created-at: (now)})
            (map-set assets-by-hash hash id)
            (ok id)
          )
        )
    )
  )
)

(define-public (transfer-asset (asset-id uint) (to principal))
  (match (map-get? assets asset-id)
    asset
      (if (is-eq (get owner asset) tx-sender)
          (begin
            (map-set assets asset-id {hash: (get hash asset), owner: to, title: (get title asset), uri: (get uri asset), created-at: (get created-at asset)})
            (ok true)
          )
          (err ERR-NOT-OWNER))
    (err ERR-ASSET-NOT-FOUND)
  )
)

(define-read-only (get-asset (asset-id uint))
  (map-get? assets asset-id)
)

(define-read-only (get-asset-id-by-hash (hash (buff 32)))
  (map-get? assets-by-hash hash)
)

(define-read-only (get-asset-owner (asset-id uint))
  (match (map-get? assets asset-id)
    a (some (get owner a))
    none
  )
)

;; ------------------------------------------------------------
;; Source registry and attestations
;; ------------------------------------------------------------
(define-public (add-source (name (string-ascii 64)) (url (string-ascii 256)))
  (let ((id (next-source-id)))
    (begin
      (map-set sources id {name: name, url: url, creator: tx-sender, verified: false, attest-count: u0})
      (ok id)
    )
  )
)

(define-public (attest-source (id uint))
  (match (map-get? sources id)
    s
      (let ((k {id: id, who: tx-sender}))
        (if (is-some (map-get? source-attestors k))
            (err ERR-ALREADY-ATTESTED)
            (let ((already (get verified s))
                  (cnt (+ u1 (get attest-count s)))
                  (th (var-get source-threshold)))
              (begin
                (map-set source-attestors k true)
                (if (or already (>= cnt th))
                    (map-set sources id {name: (get name s), url: (get url s), creator: (get creator s), verified: true, attest-count: cnt})
                    (map-set sources id {name: (get name s), url: (get url s), creator: (get creator s), verified: false, attest-count: cnt}))
                (ok true)
              )
            )
        )
      )
    (err ERR-SOURCE-NOT-FOUND)
  )
)

(define-read-only (get-source (id uint))
  (map-get? sources id)
)

(define-read-only (get-source-verified (id uint))
  (match (map-get? sources id)
    s (some (get verified s))
    none
  )
)

(define-read-only (has-attested (id uint) (who principal))
  (is-some (map-get? source-attestors {id: id, who: who}))
)

;; ------------------------------------------------------------
;; News submissions and votes
;; ------------------------------------------------------------
(define-public (submit-news (asset-id uint) (source-id uint) (description (string-ascii 280)))
  (begin
    (if (is-none (map-get? assets asset-id))
        (err ERR-ASSET-NOT-FOUND)
        (if (is-none (map-get? sources source-id))
            (err ERR-SOURCE-NOT-FOUND)
            (let ((id (next-news-id)))
              (begin
                (map-set news id {
                  asset-id: asset-id,
                  source-id: source-id,
                  submitter: tx-sender,
                  description: description,
                  status: STATUS-PENDING,
                  pos-count: u0,
                  neg-count: u0,
                  created-at: (now)
                })
                (ok id)
              )
            )
        )
    )
  )
)

(define-read-only (get-news (id uint))
  (map-get? news id)
)

(define-read-only (get-news-status (id uint))
  (match (map-get? news id)
    n (some (get status n))
    none
  )
)

(define-read-only (get-news-tally (id uint))
  (match (map-get? news id)
    n (some {pos: (get pos-count n), neg: (get neg-count n)})
    none
  )
)

(define-read-only (has-voted (id uint) (who principal))
  (is-some (map-get? news-votes {id: id, who: who}))
)

(define-private (news-final? (status uint))
  (or (is-eq status STATUS-VERIFIED) (or (is-eq status STATUS-DISPUTED) (is-eq status STATUS-REVOKED)))
)

(define-public (vote-news (id uint) (approve bool))
  (match (map-get? news id)
    n
      (let (
            (k {id: id, who: tx-sender})
            (status (get status n))
           )
        (if (news-final? status)
            (err ERR-NEWS-FINAL)
            (if (is-some (map-get? news-votes k))
                (err ERR-ALREADY-VOTED)
                (let (
                      (pos (if approve (+ u1 (get pos-count n)) (get pos-count n)))
                      (neg (if approve (get neg-count n) (+ u1 (get neg-count n))))
                      (th (var-get news-threshold))
                     )
                  (begin
                    (map-set news-votes k approve)
                    (if (>= pos th)
                        (map-set news id {asset-id: (get asset-id n), source-id: (get source-id n), submitter: (get submitter n), description: (get description n), status: STATUS-VERIFIED, pos-count: pos, neg-count: neg, created-at: (get created-at n)})
                        (if (>= neg th)
                            (map-set news id {asset-id: (get asset-id n), source-id: (get source-id n), submitter: (get submitter n), description: (get description n), status: STATUS-DISPUTED, pos-count: pos, neg-count: neg, created-at: (get created-at n)})
                            (map-set news id {asset-id: (get asset-id n), source-id: (get source-id n), submitter: (get submitter n), description: (get description n), status: STATUS-PENDING, pos-count: pos, neg-count: neg, created-at: (get created-at n)})))
                    (ok true)
                  )
                )
            )
        )
      )
    (err ERR-NEWS-NOT-FOUND)
  )
)

(define-public (revoke-news (id uint))
  (match (map-get? news id)
    n
      (if (is-eq (get submitter n) tx-sender)
          (if (is-eq (get status n) STATUS-PENDING)
              (begin (map-set news id {asset-id: (get asset-id n), source-id: (get source-id n), submitter: (get submitter n), description: (get description n), status: STATUS-REVOKED, pos-count: (get pos-count n), neg-count: (get neg-count n), created-at: (get created-at n)}) (ok true))
              (err ERR-NEWS-NOT-PENDING))
          (err ERR-NOT-OWNER))
    (err ERR-NEWS-NOT-FOUND)
  )
)

;; ------------------------------------------------------------
;; Convenience getters
;; ------------------------------------------------------------
(define-read-only (get-thresholds)
  {source: (var-get source-threshold), news: (var-get news-threshold)}
)

(define-read-only (get-counters)
  {assets: (var-get asset-id-counter), sources: (var-get source-id-counter), news: (var-get news-id-counter)}
)

(define-read-only (who-am-i)
  tx-sender
)

;; End of contract
