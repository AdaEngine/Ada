# Implementation Plan: Progressive scene loading

## Summary
Use one preview world per document. Discover distinct dependencies with the existing scene cache, create lightweight entities with transforms and parentage before import, then attach ready assets to their original owners. Preserve exclusive access around world mutations and allow frames between batches. Keep the final presentation callback as the only successful unlock point.

## Technical Context
Swift 6.2 language mode. AdaEditor owns document state, AdaUI controls and scene presentation. Preserve the existing loader for ordinary Play, immersive editing and single live edits. Retain the current session scope, resource-root checks, cancellation and renderer lifetime. No scene format or dependency changes.

## Constitution Check
The user approved the English specification and visual. Use real loader tests before changes, localized Studio conventions, a separate review and explicit reporting of unavailable platforms.

## Project Structure
- EditorSceneAssetCache, EditorSceneFileLoader and EditorSceneProgressiveLoad carry discovery, dependency readiness, hierarchy, diagnostics and bounded installation. The viewport model owns preview mappings, guides, invalidation and generation checks.
- EditorSceneDocumentEditor and EditorViewModels coordinate transient edit ownership. Check command, history and viewport input paths. EditorSceneLoadingProgress and EditorSceneViewportView replace the centered overlay with the approved bottom strip.
- Address the additional toolbar hover report using the existing EditorSceneToolbarButton and localized command help. Keep icon labels, focus and pointer use independent of scene progress.
- Update Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md for authors, using a delayed pair of models. Verify its existing AdaEngine.md Topics link, guide inventory, offline sync and DocC conversion.

## Validation
Use EditorSceneAssetCacheTests, EditorScenePresentationTests and targeted AdaUI checks. Exercise slow and failed imports, stale frames and real snapshots. Compare large-scene measurements on identical inputs. Run contribution gates and independent review before closing.
