# Delivery tasks
- [x] T001 Record Red in Editor/Tests/AdaEditorTests/SceneAuthoringTests.swift for unsafe selection.
- [ ] T002 [US1] Route one desktop dock and cancel on exit in EditorView, viewport, inspector and tool strip. Record Green and Refactor.
- [x] T003 [US2] Implement generic previews, mode-aware controls and numeric validation in EditorTerrainDockPanel.
- [x] T004 [US3] Implement synchronized timeline, shot navigation and Inspector pose channels in EditorCinematicPanel and EditorInspectorSidebar.
- [ ] T005 Verify both catalogs, controls, modes and compact layout against the approved images and quickstart.
- [ ] T006 Update SceneAuthoring3D.md and verify DocC links, offline index and example.
- [ ] T007 Run editor tests, convergence, contribution validation, independent review and done gate.

## Local verification on Windows

- T002 routing and cancellation are implemented. The original selection regression failed before the patch and passed after it. The later workflow evidence refresh is blocked by concurrent, unrelated Playground changes.
- T005 ran English and Russian Studio against a disposable copy of Storm Pass. The local screenshots in .build-tools/dock063 are finalTerrain.png, cameraCheck.png and finalNarrow.png. At 1160 × 810 the tab strip and tool content require scrolling. A capture during project startup showed a temporary incomplete viewport. A subsequent frame step and repeat playback showed the full shot. macOS, larger text, all focus/hover combinations and the full manual save/reopen matrix remain unverified.
- T006 updated SceneAuthoring3D and StudioTerrain. The offline documentation check verified 71 guides. Full DocC generation is unverified.
- T007 used cached SwiftPM build descriptions and the native Windows Swift compiler. The focused tests passed in mountedFinal.log (22) and surfaceFinal.log (23), including a first VOX import into an empty heightfield, mesh paint/erase, scene history, held and released gestures and camera selection. Independent re-review found no remaining major issue in the fixes. The contribution review and done gates are blocked by parallel work outside the task scope.
