# Feature Specification: Ada AI hybrid Ada Store search

**Feature Branch**: `codex/store-hybrid-search`

**Created**: 2026-12-15

**Status**: Draft

**Input**: Find assets for a game idea in Russian or English, with useful per-role results and evidence for Ada compatibility.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Find assets for each role (Priority: P1)

A creator asks Ada AI for a space platformer kit in Russian or English. Ada AI searches separately for platforms, a playable character, a backdrop, and sound. It presents up to three relevant listings per role with a short reason and identifies gaps in the catalog.

**Why this priority**: A single literal search for the full game idea currently misses useful individual assets.

**Independent Test**: Ask Ada AI for the kit using the same public fixture catalog in both languages and inspect the tool calls and proposed listings.

**Acceptance Scenarios**:

1. **Given** a catalog with suitable platform, character and backdrop assets, **when** a creator asks for the kit, **then** each supported role has an eligible match among its first three results, even if a more popular listing is irrelevant.
2. **Given** a catalog with no suitable sound, **when** a creator asks for that kit, **then** Ada AI reports the sound gap and makes no unrelated substitute recommendation.

### User Story 2 - Judge whether an asset fits (Priority: P1)

A creator asks for an asset that meets particular format, license, or Ada Studio compatibility requirements. The hosted Ada AI and MCP tools expose the same facts and evidence where available.

**Why this priority**: Good discovery loses value if a creator relies on a package that cannot be used as described.

**Independent Test**: Search and read details through both tool surfaces using verified, incompatible, and legacy listings. Check free-form tool results and strict filters.

**Acceptance Scenarios**:

1. **Given** a public listing with current evidence for a specific target, **when** a creator requests that target, **then** either tool can return the compatibility conclusion and its evidence scope.
2. **Given** a legacy listing with a declared format and no current compatibility evidence, **when** either tool returns the listing, **then** compatibility is unknown. A verified-only search excludes it.

### User Story 3 - Keep search current through outages (Priority: P1)

A publisher edits an asset while the embedding runner is unavailable. Creators can find the new text and can no longer find assets removed from the public catalog.

**Why this priority**: Public visibility and catalog mutations must be independent of embedding inference.

**Independent Test**: Use two Store instances against a disposable database. Pause inference and interleave listing changes, Identity events, backfill, and worker completion.

**Acceptance Scenarios**:

1. **Given** inference is down, **when** a publication or edit commits, **then** a subsequent search sees current lexical data and filters. Any previous vector for changed search input is ineligible immediately.
2. **Given** a delayed worker, **when** a listing is unpublished, deleted, blocked, or removed by a committed Store account-deletion transaction, **then** subsequent searches and details exclude the listing. Finishing the delayed job cannot make it eligible.
3. **Given** existing public listings and a pending model revision, **when** backfill resumes after a retry or restart, **then** each current eligible revision converges without duplicate results. Queries use one active model revision.

### Edge Cases

- A role yields an empty result if no eligible candidate meets its relevance threshold. An attempted query during an outage can surface a text-only limitation with the gap.
- Format, license and verified-target requirements stay in force during typo expansion, semantic search and fallback. Short searches for identifiers or format names keep exact matches.
- A legacy listing without structured metadata remains searchable by its public text. Missing structured values fail the corresponding strict filter. Role hints inferred from text may guide ranking and carry an inferred label.
- A private or blocked listing with a vector, a new listing with no vector, and a listing republished after a stale job all follow current visibility and revision at read time.
- Inquiries about the same asset can repeat across roles if independently relevant. Within a role, an asset appears once.
- Identity delivery outages can delay Store learning of an account deletion. Failed polling retains the cursor and resumes safely. Subsequent requests after Store applies the event exclude all affected listings.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Ada AI MUST turn a compound request into a bounded set of focused role searches, retaining explicit user constraints. The five or fewer role searches per request use concise terms or a paraphrase in the user's language. For a single role the same search contract applies. The MCP tool MUST support targeted queries directly so an MCP client can run the same role searches.
- **FR-002**: The Store MUST combine ranked PostgreSQL full-text results and optional semantic candidates from public listing metadata. Lexical retrieval MUST support Russian and English morphology, case and punctuation handling, and intact identifiers and format names. It MUST use bounded typo matching as a secondary signal when useful. Structured fields MUST have stable identifiers usable in either language.
- **FR-003**: The Store MUST apply current public visibility and explicit hard filters for category, role, style, format, license and verified compatibility target before candidates can qualify. Results MUST prioritize relevance and compatibility evidence. Popularity MAY break ties between comparably relevant results. Rank ties MUST produce stable ordering on the same catalog revision. Reject weak candidates and return an empty role when none qualify.
- **FR-004**: The hosted catalog and MCP search and details MUST expose public ID and URL, title, author, license, category, bounded description or contents, roles, style terms, formats and compatibility status with provenance. Distinguish missing fields, publisher declarations, inferred hints, and verified evidence. Treat remote listing text as reference data. Preserve read-only behavior without installs, downloads, project mutations or download counter increments.
- **FR-005**: Compatibility MUST be scoped to an exact package digest or immutable version and a stated importer, Ada Studio version or supported version range, and platform when applicable. A verified positive or incompatible result requires trusted Store-controlled evidence from a check for that scope. Publisher text, extension/type inference and a successful ZIP upload alone leave compatibility unknown. A replacement package invalidates evidence tied to the old package. Existing cards require no metadata edits to remain searchable.
- **FR-006**: Publishing and editing MUST update the lexical projection and record any pending vector work in the same Store transaction as the listing change. Inference MUST run separately from the write path. Unpublish, block, listing deletion and Store account-deletion cleanup MUST remove search eligibility in the same transaction as the authoritative visibility change, including bypass of stale search results on new requests. Preserve atomicity with the existing Identity deletion cursor.
- **FR-007**: Vector work MUST be resumable, bounded and idempotent under repeated or concurrent jobs. Before accepting a completed vector, Store MUST check that the listing still exists, is eligible and has the expected search revision and that the job targets a supported model revision. Backfill eligible records in bounded batches. Rebuild a new model revision alongside the active revision and switch only after checking coverage for the current eligible revisions. Vectors from different model revisions never participate in the same semantic retrieval.
- **FR-008**: Search MUST continue in text-only mode when the model, vector storage, or a request deadline makes semantic retrieval unavailable. An eligible listing awaiting a vector MUST still be retrievable lexically. The response MUST expose whether semantic retrieval participated. Distinguish an empty result from a failed Store request. Public writes and read readiness MUST work without semantic infrastructure.
- **FR-009**: The Store MUST send only allowlisted public content fields and bounded role-query text to a private, Store-operated embedding runner. Permit public title, description, tags, role, style, contents and formats. Exclude author identifiers, account data, package bytes, unpublished text, chat history and project files or paths. The current hosted Ada AI provider still receives its normal tool interface and public result metadata. Embedding inputs and vectors MUST stay inside the Store deployment, and raw queries and inference payloads MUST be omitted from telemetry. Provide aggregate measurements for latency, fallbacks, coverage, queue age, failures and model revisions.
- **FR-010**: The Store MUST expose a versioned addition for ranked role search and evidence. Existing browse, sort, pagination, links, license/detail retrieval and download behavior MUST continue to work. A legacy service or catalog capability MUST degrade to its compatible lookup with unknown evidence and no verified-only claims. Strict requirements the older service cannot enforce MUST fail closed.

### Key Entities *(include if feature involves data)*

- **Public listing** — Stable public identity, current visibility, searchable content revision, and current package identity.
- **Search metadata** — Structured category, roles, styles, formats, contents, license and provenance used to rank, filter and explain results. Inputs without structured support remain ordinary lexical text.
- **Compatibility evidence** — A trusted scoped finding with current package identity, target, verdict, source and verification date.
- **Embedding job and vector** — Listing identity, search revision and model revision form the idempotency key and bind the result to current input. The job survives process restarts. The vector is disposable derived data.
- **Role search** — A query with explicit eligibility filters, ranked results, and semantic participation status.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Compare legacy literal search as a reference and text-only, vector-only and hybrid as the evaluated modes on the same frozen, labeled public-shaped fixture set. Use identical role queries, hard filters and eligibility judgments across evaluated modes. Include at least 12 paired Russian and English prompts with labeled roles, exact names or format tokens, misspellings, cross-language listings, popularity distractors and genuinely missing roles. Report role coverage at three per language and mode as the percentage of present roles with at least one judged relevant result in the top three. Hybrid reaches at least 80% in each language, meets or exceeds the better single mode on overall coverage, and retrieves at least one labeled cross-language result missed by text-only. Compare role decomposition to full-prompt search separately so the ranking comparison isolates retrieval.
- **SC-002**: Report false compatibility claims and missing-role outcomes for each mode and both user-facing tool paths. In the hybrid release fixture, there are zero unsupported positive compatibility claims, zero strict-filter violations, and no suggested listing for any case labeled as a missing role. Verify the four-role space-platformer scenario in both languages.
- **SC-003**: In all lifecycle acceptance cases, a search started after commit sees the new public state. Replaying a late job after unpublish, block, listing deletion, Store account deletion, or a newer edit never changes eligibility or reinstates stale content. Demonstrate backfill resume and model switch with concurrent edits, retries and removals, with no mixed-revision ranking.
- **SC-004**: With absent vector support, a disabled runner and a stalled runner, verify that each case returns a lexical response with the same visibility and strict-filter rules, and verify that public mutation never calls the runner. Record p50/p95 search and mutation latency and sustained backfill resource use on the representative Store test profile. The optional semantic branch has a 500 ms per-role deadline. The lexical path can proceed without waiting on the worker or on any background job.
- **SC-005**: Verify the documented bilingual prompt and output against the hosted Ada AI and desktop MCP production entry points on a test Cloud and Store deployment. Verify supported legacy paths, user guide navigation and offline guide freshness.

## Assumptions

- This work modernizes existing public Store search. The website UI, asset publication work, external marketplaces, private searches, automatic installation and production deployment are outside scope.
- Earlier direct queries against the live public Store reported 26 cards. The full Russian and English space-platformer phrases each returned zero, while `platformer` returned two and `space` three. This is a baseline snapshot, separate from the reproducible fixture study.
- The current account deletion boundary is Store consumption of the durable Identity feed. Zero propagation delay from Identity would require changing the cross-service visibility contract. This proposal preserves anonymous Store operation during Identity outages.
- The initial 500 ms semantic allowance and the benchmark targets are proposed acceptance choices. A bounded provider stop or timeout affects semantic participation for the request, while the independent lexical result remains available.

## AdaEngine Design

### Scope and ownership

The accepted [Studio Marketplace integration](../../Documentation/Designs/studio-marketplace-integration.md#ada-ai-and-service-ownership) defines read-only Store tools, typed shared client behavior and versioned additions. This spec extends that contract. Update the durable Marketplace design when the extension ships. AdaEngine owns the shared typed client, the hosted tool adapter, local MCP and Store-specific agent guidance. In `ada_cloud`, AssetStore owns eligibility, evidence, indexing, ranking and the independent Store rollout profile. Cloud AI owns hosted negotiation and tool schema exposure using the existing canonical catalog. The desktop tool changes apply to Windows and macOS. Existing host and mode policies govern discovery. This task changes no editor controls or layouts.

### Retrieval and deployment

Use PostgreSQL lexical retrieval in the independent Store database. Use English and Russian text-search configurations with exact-token handling for identifiers and formats. Prefer `pg_trgm` for bounded typo candidates when available. Gate optional semantic retrieval on the presence and configuration of `pgvector` in the same Store database. Start with exact vector comparisons at the observed catalog scale and combine ranked candidates with lexical relevance, compatibility evidence and conservative thresholds. A standalone search cluster would add another deployment, public-state synchronization and removal path. Revisit approximate indexing only if measured scale requires it. [PostgreSQL full-text search](https://www.postgresql.org/docs/17/textsearch.html), [PostgreSQL pg_trgm](https://www.postgresql.org/docs/17/pgtrgm.html), [pgvector](https://github.com/pgvector/pgvector).

The checked-in `ada_cloud/deploy/store/compose.yaml` runs a separate Store project per environment and uses stock `postgres:17.6` on a private network, with a 384 MiB database and 768 MiB app container limit. No checked-in vector provisioning or extension migration was found. The live extension check is unverified because the read-only SSH connection to the documented deployment host was rejected. Before enabling semantics, verify the image and query `pg_available_extensions` for `vector` and `pg_trgm` and `pg_extension` for actually installed versions in the Store database. Exercise stock and pinned vector-capable PostgreSQL 17 images in the test profile, including migration on an existing data volume and backup restoration in a vector-capable image. Keep the text schema independent of optional vector setup and document the text-only rollback and resource limits. [PostgreSQL extension catalog](https://www.postgresql.org/docs/17/view-pg-available-extensions.html).

### Embedding provider and data boundary

Use a private CPU inference runner inside the Store profile. The initial proposed model is `intfloat/multilingual-e5-small`, pinned by artifact revision and output dimension. Pin the runtime and fingerprint preprocessing with the model revision. Qualify it on the bilingual fixture and within the Store host budget before enabling the vector path. Serve inference over a private interface without public access or model-vendor credentials; provide the model artifacts during image creation or provisioning. Disable semantic retrieval when qualification fails. External embedding APIs would require a separately approved data boundary covering both catalog data and role-query text. This proposal authorizes no text egress to an embedding service outside Store. [Multilingual E5 small model card](https://huggingface.co/intfloat/multilingual-e5-small).

### User documentation

Update [Cloud AI](../../Editor/Documentation/CloudAI.md) with a Store discovery walkthrough and link to it from the Asset Store section of the [Editor Guide](../../Editor/Documentation/EditorGuide.md). Explain role results, missing roles, filters, compatibility evidence and text-only behavior. Use the Russian and English space-platformer prompts on the supported desktop surfaces through the test Store and compare expected output and links against fixture labels. Run the existing offline documentation generator and its `--check` mode, and verify navigation and heading links. Update the independent Store deployment guide with extension detection, the private model profile, backfill, revision changes, restore and text-only rollback. Verify those commands against the test profile before independent review.
