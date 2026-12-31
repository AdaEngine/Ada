# Feature Specification: Ada Cloud and Asset Store in adastudio

**Work item** `089-cloud-store-cli` · **Improvement** · **Status** Proposed

A creator signs in to Ada Cloud once. An agent can then download an asset, publish a free package, inspect the account's existing assets and update an owned listing from the terminal. The agent never needs a password, token or browser cookie.

## Clarifications

### Session 2026-12-31

The creator asked for Cloud authentication, downloads, uploads and updates in the existing command line. The installed desktop CLI is `adastudio`. Its existing `auth` commands own the selected Studio account. Use a separate `store` command group to keep local project asset bundles and plugin installation compatible.

## User Scenarios & Testing

### User Story 1 — Sign in once (P1)

Run `adastudio auth login`, confirm the account in the browser, then run `adastudio auth status --format json`. Later invocations use the selected account. Keep account selection, logout and session revocation compatible. On a headless host without a browser or protected credential storage, fail with a recoverable diagnostic and allow public downloads.

### User Story 2 — Download safely (P1)

Run `adastudio store download <uuid> --output ./voice.zip --format json`. Save an intact ZIP with the reported path, byte count and SHA-256. Do not expand, trust or execute its contents. An existing output remains untouched. Network errors leave no partial destination.

### User Story 3 — Publish a package (P1)

Prepare a JSON manifest with title, authorName, description, version, category, assetType, license, tags, cover and archive. Optional gallery, sourceURL and documentationURL use the Store schema. Resolve local paths relative to the manifest. Run `adastudio store publish --manifest asset.json --dry-run` to validate offline. With authority to publish, run `adastudio store publish --manifest asset.json --confirm-rights --format json`. Upload new images and the ZIP, finalize validation and publish the free listing. Return the resulting UUID and public URL.

### User Story 4 — Update in place (P1)

Use `adastudio store mine --format json` to locate an existing listing. With the same explicit rights confirmation, use `adastudio store update <uuid> --manifest update.json --confirm-rights`. Merge provided fields with owned metadata. Retain omitted media, links, tags and ZIP. A replacement archive requires a different version. The original listing ID remains unchanged.

### Edge Cases

Cover rejected, expired and switched sessions, ownership mismatches, unsupported servers, input path errors, invalid UUIDs, stale versions, failed media uploads, archive validation failures, oversized downloads, untrusted redirects and interrupted requests. A write with an unknown outcome should advise checking the listing before retrying. Avoid blindly repeating publish requests.

## Requirements

### Functional Requirements

- **FR-001** Use existing PKCE browser login and account refresh with the Studio profile. Preserve macOS Keychain and Windows Credential Manager. On Linux support the desktop callback and Secret Service when installed. Never store plaintext credentials or accept passwords or bearer tokens in command arguments.
- **FR-002** Public download requires no login. Bound transfer size, write privately to a temporary file, verify length when available and publish to a new destination only on success.
- **FR-003** Publish and update require a confirmed distribution right and an authenticated owner. Use the existing Store API, limits, metadata validation and two-phase ZIP upload. Require explicit version changes for a replacement file. Do not implement deletion or billing.
- **FR-004** Keep Cloud sessions bound to the configured account and approved environment. Send authorization only to the matching trusted Store API. Upload bytes to validated signed storage URLs without forwarding bearer credentials. Redact secrets, signed URLs and raw server bodies from all output.
- **FR-005** Support text, versioned JSON and nonzero failure codes in the existing headless dispatcher. No project, running editor, agent process or manual web upload is required. The only interactive step is user authorization during login.
- **FR-006** Validate local requests offline with dry-run. List the current user's Store items by stable ID. A metadata-only update preserves omitted properties. Reject unknown manifest fields to catch typos.

### Key Entities

A Studio account profile owns a server-bound session. The input manifest describes a free listing and explicit local paths. The returned report contains public identifiers, safely printable status, file details and diagnostics.

## Success Criteria

### Measurable Outcomes

- **SC-001** On each supported desktop, sign in, reopen the CLI and list assets without copying a token. Confirm logout and unavailable secure storage behavior.
- **SC-002** Download an actual Store ZIP and compare the reported hash to the known bytes. Preserve existing files on failures.
- **SC-003** Against a controlled test Store, publish one package, edit metadata, then replace its ZIP. Verify one stable ID, retained fields, version and bytes. Never publish disposable test data to production.
- **SC-004** Check structured reports and failures for sensitive data. Test missing rights, malformed manifests, wrong owners, redirects, stale credentials, cancellation and offline validation. Existing auth, plugin and asset commands continue to pass.

## Assumptions

Command examples use the existing Studio launch shim on macOS, Windows and Linux. Browser approval is interactive. An agent with an existing user-authorized profile can work entirely from the terminal. No unattended credential creation, separate token vault, Store deletion, paid assets, editor interface or game runtime changes are requested.

## AdaEngine Design

### Ownership and compatibility

Editor/Tooling owns command parsing, dispatch and reports. Cloud owns the authenticated transport, session refresh and Store operations. Reuse the public download client and Studio account instead of copying the browser's session. Resolve trusted production and test Store origins separately from Cloud. Enforce Store limits before writes, keep arbitrary manifest text as data and avoid publishing extra files from directories.

### User documentation

Update [StudioCLI.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCLI.md) and its [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md) entry. Demonstrate login, a TinyASR download, a dry run, publication and safe in-place updates. Document OS prerequisites, JSON fields, rights and failure recovery. Run the examples against fixtures, guide checker, DocC and offline catalog regeneration.
