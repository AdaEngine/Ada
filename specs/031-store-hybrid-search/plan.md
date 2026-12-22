# Implementation Plan: Ada AI hybrid Ada Store search

**Branch**: `codex/store-hybrid-search`
**Date**: 2026-12-15
**Spec**: [spec.md](spec.md)

## Summary

Add a versioned Store search and scoped compatibility metadata. Reuse the public Store's record visibility and database transaction boundary. Add an optional private inference runner and vector storage. Preserve the existing browse API. Expose the new contract through the typed Studio client, hosted catalog and MCP tools.

## Technical Context

Swift 6.2 language mode, Vapor and SQLKit for AssetStore, SwiftPM AdaEditor for desktop tool clients, PostgreSQL 17 for lexical and optional exact vector ranking. Run inference in the independent Store Compose project with a pinned multilingual E5 small artifact and bounded CPU concurrency. See [research](research.md).

## Constitution Check

Human approved the exact spec revision before this plan. No editor UI implementation or render changes. Test public entry points. Report exact runtime and platform evidence. Preserve unaffected API versions and restrict implementation to the two linked worktrees.

## Project Structure

### Documentation (this feature)

[Research](research.md), [data model](data-model.md), [HTTP and tool contract](contracts/search.md), [quickstart](quickstart.md), and implementation tasks.

### Source Code (repository root)

- In `ada_cloud`, use `Sources/AssetStore` for routes, projection and jobs, `Sources/CloudCore/AssetStorePolicy.swift` for publisher input checks, `deploy/store` for the optional model and vector profile, and `scripts/test_store_http.py` for disposable Store integration tests. Adapt hosted `Sources/AICommerce` contract negotiation and provider guidance.
- In `AdaEngine`, use `Editor/Sources/AdaEditor/Cloud` and `Agent` for the client and tools, the canonical `Editor/Sources/AdaEditor/Assets/AdaAIToolContract.json`, and `Editor/Tests/AdaEditorTests` for typed tests. Update the Cloud AI guide, Editor Guide navigation, offline source snapshot where applicable, and durable Marketplace design.

### Task-owned paths

`AdaEngine` paths are relative to its worktree. The contributor runner records
each planning artifact under `specs/031-store-hybrid-search/`, plus:

- `Documentation/Designs/studio-marketplace-integration.md`
- `Editor/Documentation/AgentGuides/agent-tools.md`
- `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCloudAI.md`
- `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md`
- `Editor/Sources/AdaEditor/AdaEditorApp.swift`
- `Editor/Sources/AdaEditor/Agent/EditorAgentStoreTools.swift`
- `Editor/Sources/AdaEditor/Agent/EditorCloudAgentService.swift`
- `Editor/Sources/AdaEditor/Agent/EditorCloudToolCatalog.swift`
- `Editor/Sources/AdaEditor/Assets/AdaAIAssetStoreSearchContract.json`
- `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json`
- `Editor/Sources/AdaEditor/Cloud/EditorAssetStoreClient.swift`
- `Editor/Sources/AdaEditor/Cloud/EditorCloudAIStream.swift`
- `Editor/Sources/AdaEditor/Cloud/EditorCloudAccount.swift`
- `Editor/Tests/AdaEditorTests/EditorAssetStoreTests.swift`
- `Editor/Tests/AdaEditorTests/EditorCloudAgentTests.swift`
- `Editor/scripts/export-ada-ai-tool-contract.py`

`ada_cloud` paths are relative to the linked service worktree:

- `Sources/AICommerce/StudioProvider.swift`
- `Sources/AICommerce/StudioToolCatalogDataV5.swift`
- `Sources/AICommerce/StudioToolCatalogDataV6.swift`
- `Sources/AICommerce/StudioToolContract.swift`
- `Sources/AssetStore/Main.swift`
- `Sources/AssetStore/Routes.swift`
- `Sources/AssetStore/Search.swift`
- `Sources/AssetStore/SearchEmbeddings.swift`
- `Sources/AssetStore/SearchMetrics.swift`
- `Sources/CloudCore/AssetStorePolicy.swift`
- `Sources/CloudRuntime/Server.swift`
- `Tests/AICommerceTests/StudioProviderTests.swift`
- `Tests/CloudCoreTests/AssetStorePolicyTests.swift`
- `deploy/store/README.md`
- `deploy/store/check-restore.sh`
- `deploy/store/compose.search.yaml`
- `scripts/store_search_benchmark.py`
- `scripts/store_search_lifecycle.py`
- `scripts/test_store_http.py`

## AdaEngine Validation

Run an HTTP assertion red first, then the same production-path assertions on stock and vector-enabled Store. Test projected revisions, visibility, stale writes and fail-closed filters. Verify both negotiated contract versions, exact deadline and fallback errors. Run the fixed-judgment RU/EN study and real hosted and MCP example from [quickstart](quickstart.md). Run Ada contribution checks and independent review. Capture absent environment prerequisites explicitly.