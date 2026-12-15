# Tasks for Ada AI hybrid Ada Store search

## Setup and foundations

- [x] T001 Register exact files and documentation for the AdaEngine task, and establish separate Store and editor runtime test environments.
- [ ] T002 [P] Add disposable public HTTP red tests in `ada_cloud/scripts/test_store_http.py` for ranking, visibility and strict eligibility. Add typed protocol tests in `Editor/Tests/AdaEditorTests/EditorAssetStoreTests.swift`. Run each behavioral test against baseline.

## User Story 1 — Find assets for each role

- [x] T003 [US1] Implement versioned lexical search, bounded bilingual normalization, exact/typo signals and stable ranking in `ada_cloud/Sources/AssetStore/Search.swift`, using SearchDocument.searchRevision and RoleSearch.filters in [data-model.md](data-model.md). Exercise FR-001–003 without the provider.
- [x] T004 [US1] Implement typed client, hosted and MCP role search in `Editor/Sources/AdaEditor/Cloud/EditorAssetStoreClient.swift`, `Editor/Sources/AdaEditor/Agent/EditorAgentStoreTools.swift` and `Editor/Sources/AdaEditor/AdaEditorApp.swift`. Update negotiation and canonical schema/export in the editor and `ada_cloud/Sources/AICommerce`. Cover FR-001, FR-004 and FR-010.
- [ ] T005 [US1] Run the comparative relevance fixture through Store search and both documented entry points, covering SC-001 and SC-005. Include missing roles and legacy server responses.

## User Story 2 — Judge whether an asset fits

- [x] T006 [US2] Validate publisher metadata and expose provenance and package-bound trusted evidence in `ada_cloud/Sources/CloudCore/AssetStorePolicy.swift` and `ada_cloud/Sources/AssetStore/{Routes,Search}.swift`. Implement PublicListing.packageIdentity, SearchDocument.metadata, CompatibilityEvidence.target and CompatibilityEvidence.verdict in [data-model.md](data-model.md). Verify unknown, incompatible, package replacement, legacy and strict-filter cases through both tools (FR-003–005, FR-010, SC-002).

## User Story 3 — Keep search current through outages

- [x] T007 [US3] Install Store-local projection and pending state from `ada_cloud/Sources/AssetStore/Main.swift` and `ada_cloud/Sources/AssetStore/Search.swift`. Implement PublicListing.visibility, SearchDocument.searchRevision and EmbeddingWork.key in [data-model.md](data-model.md). Test moderation, deletion, account events, edits, concurrent replays and backfill (FR-006–008, SC-003).
- [x] T008 [US3] Implement bounded provider, conditional persistence and model promotion in `ada_cloud/Sources/AssetStore/SearchEmbeddings.swift`, with private vector deployment files under `ada_cloud/deploy/store`. Implement EmbeddingModel.activeRevision and RoleSearch.semanticParticipation in [data-model.md](data-model.md). Verify restart, timeout, rollback/restore, metrics and data filtering (FR-007–009, SC-003–004).

## Delivery and review

- [x] T009 Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCloudAI.md`, `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md`, owning agent guides, `Documentation/Designs/studio-marketplace-integration.md` and `ada_cloud/deploy/store/README.md`. Validate links, examples and offline guide freshness (SC-005).
- [ ] T010 Run Green and Refactor with reproducible commands, then selected integration and platform checks in [quickstart.md](quickstart.md). Run Ada contribution validation, Spec Kit convergence and independent review. Resolve findings and verify Done.

T002 precedes the production slices. T003 and T006 can be exercised before private inference. T004 uses the versioned schema and can be verified with a disposable Store. T008 depends on T007. T009 and T010 cover the combined result.

## Phase 7: Convergence

- [ ] T011 Complete installed Windows/macOS Studio and authenticated hosted Ada AI acceptance on the test Store. The local Windows tool executable exercised the production hosted-tool adapter and MCP handlers with a real disposable Store. The AdaEditor package and its full runtime remain separate verification surfaces (SC-005).
- [ ] T012 Verify the exact deployed Store Compose images and runtime limits in test, including the operator restore command. Local PostgreSQL 17 with pgvector passed real HTTP lifecycle and dump/restore. Record publish/edit latency and sustained backfill resource evidence on the representative Store test profile. The live extension check still requires access to the Store database (SC-003, SC-004).
- [ ] T013 Complete runner-bound TDD and final independent review. The local CloudCore publisher-validation Red was a behavioral assertion failure before the fix. The corresponding focused Green and later check passed. The full baseline and final cross-host evidence remain open (T002, T010).
