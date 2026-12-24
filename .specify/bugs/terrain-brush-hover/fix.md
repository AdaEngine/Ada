# Bug Fix: Terrain brush hover

- **Slug**: terrain-brush-hover
- **Fixed**: 2026-12-24
- **Assessment**: ./assessment.md
- **Status**: applied

## Changes
Process the latest hover once during the viewport world update, after camera motion. Retry while the pointer is stationary so newly published terrain can be picked. Compare the hit, geometry revision and radius before invalidating cached drawing commands. Keep stroke endpoints separate from hover during saves. Suppress mismatched targets and clear stale feedback on cancellation or tool changes.

## Files
Under Editor/Sources/AdaEditor/UI/Editor the change covers EditorSceneViewportModel.swift, EditorSceneViewportTerrain.swift, EditorSceneViewportSourceTerrain.swift, EditorSceneViewportMeshTerrainSculpt.swift and EditorTerrainDockPanel.swift. Tests in Editor/Tests/AdaEditorTests/EditorTerrainSourceViewportTests.swift cover the same-frame, stationary, camera, selected target and save cases. Concurrent web and scripting changes are unrelated and untouched, though the shared validation runner included their paths in its scope.

## Tests and limitations
The focused red test saw a missing hit before presentation. The review follow-up reproduced the stale pointer 1.855 m from the requested position, a retained hover after cancellation and a different terrain under the selected target. Both tests passed on the updated code. See test.md for the regression suite. UI appearance and assets are unchanged.
