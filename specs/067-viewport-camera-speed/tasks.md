# Tasks for 3D navigation

## Phase 1. Input protection
- [x] T001 Reproduce capture loss in Tests/AdaUITests/OffscreenViewportTests.swift and isolate wheel phases from held buttons in Sources/AdaUI/DSL/OffscreenViewport.swift. Check cancellation.

## Phase 2. Speed
- [x] T002 [US1] Record Red with RMB, translation, movement and Shift tests in Editor/Tests/AdaEditorTests/EditorViewportNavigationTests.swift.
- [x] T003 [US1] Implement speed, input guards and lifecycle in EditorSceneViewportModel.swift. Run Green and Refactor.

## Phase 3. Zoom and feedback
- [x] T004 [US2] Exercise ordinary scrolling, reversal, timeout, switching and small layouts in EditorViewportNavigationTests.swift.
- [x] T005 [US2] Integrate the shared overlay into EditorSceneViewportView.swift with localized readings, precision, Studio icons and colors. Check both gestures again.

## Phase 4. Delivery
- [ ] T006 Update SceneAuthoring3D.md and verify AdaEngine.md, StudioTerrain.md, offline navigation and the DocC examples.
- [ ] T007 Check native presentations against preview.png, input across platforms and both example scenarios.
- [ ] T008 Run contribution validation, convergence, independent review and done verification. Record limits.
