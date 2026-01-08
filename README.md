MediaNet is a simple, on-chain registry to prove ownership of media assets and to assess the credibility of news sources and submissions.

Goals:
- Register immutable media assets by content-hash with an owner and metadata.
- Maintain a catalog of news sources with crowd attestations toward “verified”.
- Allow anyone to submit news items that reference an asset and a source, and let the community vote to verify or dispute them.
- No cross-contract calls, no traits. Clean and minimal logic.

Key Concepts:
- Asset: A registered media item identified by an auto-incremented id and a content hash.
- Source: A publisher or account that can be attested by participants; enough attestations marks it verified.
- News: A submission connecting an asset and a source with a description; the community votes to verify or dispute.

Access control:
- A bootstrap function lets the first caller set the admin. Admin can tune thresholds; all other actions are permissionless except ownership operations which are owner-only.

Status/Thresholds:
- Default thresholds are set to 3. Admin may update them within safe bounds.

Build and Check:
- Contracts are in `contracts/` with `.clar` extension.
- Run `clarinet check` to ensure the contract compiles.

Testing (optional):
- The project scaffolds a basic test setup. You can add tests under `tests/`.

Functions Overview (selected):
- `register-asset` → create a new asset; returns asset-id
- `transfer-asset` → owner transfers asset
- `add-source` → create a new source
- `attest-source` → vote to verify a source
- `submit-news` → create a news item
- `vote-news` → verify or dispute a news item
- `set-thresholds` → admin-only; adjust quorum
- Read-only getters are provided for assets, sources, news, tallies, and status flags.

See the contract for complete details.
