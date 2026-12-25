# Tasks
## Baseline
- [x] T001 Build Release, stage and benchmark the original scene on an isolated copy using Sources/AdaEngine/SceneView/SceneViewCoordinator.swift publication and PresentMon.
## User story 1
- [x] T002 [P] [US1] Test and implement editing frame budgets and diagnostics in Sources/AdaEngine/SceneView/SceneViewCoordinator.swift and Tests/AdaEngineTests/SceneViewTests.swift.
- [ ] T003 [P] [US1] Test and implement bounded detail residency in Sources/AdaAssets and mesh and mip integration in Sources/AdaScene and Sources/AdaRender.
- [ ] T004 [US1] Back up D:/Development/StormPass/Project, use shared budgets and asynchronous terrain cover in Sources/StormPass/StormRender.swift and exercise edits, cold load and reversal.
## User stories 2 and 3
- [ ] T005 [US2] Test full-quality, camera and Play boundaries with Tests/AdaEngineTests/SceneViewTests.swift and matched Storm Pass captures.
- [ ] T006 [US3] Test Editor/Tests/AdaEditorTests/EditorSettingsTreeTests.swift and implement General > Graphics in Editor/Sources/AdaEditor/UI/Editor/EditorSettingsWindow.swift and EditorSettingsTree.swift. Verify Apply, relaunch, narrow, keyboard and localization.
## Delivery
- [x] T007 Write Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneViewQuality.md, update AdaEngine.md and StudioWindowsPerformance.md, generate DocC and check navigation and examples.
- [ ] T008 Record TDD phases, GPU regressions, benchmark results, platform evidence, contribution checks and convergence. Request independent review of the final diff.

T002 and T003 can run independently. Integrate after focused tests. Validate T005 and T006 before T008.
