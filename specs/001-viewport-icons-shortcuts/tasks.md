# Tasks — Viewport Icons and Tool Shortcuts

## User Story 1

- [x] T001 [US1] Cover typed and explicit markers in Editor/Tests/AdaEditorTests/EditorGizmoTests.swift.
- [x] T002 [US1] Resolve glyphs in Editor/Sources/AdaEditor/EditorGizmoOverlayModel.swift and render cached symbols in the scene viewport.

## User Story 2

- [x] T003 [US2] Exercise focused input and guard conditions in Editor/Tests/AdaEditorTests/EditorTransformGizmoTests.swift.
- [x] T004 [US2] Add the shared tool bindings, routed actions, and localized tooltips in Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportControls.swift and its owning scene UI.

## User Story 3

- [x] T005 [US3] Apply the thicker scene draw style in Editor/Sources/AdaEditor/UI/Editor/EditorTransformGizmo.swift and the viewport.

## Delivery

- [x] T006 Update Editor/Documentation/EditorGuide.md and its offline catalog, then run localization and documentation checks.
- [ ] T007 Run Editor checks and native visual and input verification against quickstart.md.

## Validation

- Windows packaged Studio displayed the filled markers and wider tool strokes in 2D and 3D. A 3D capture shows the Rotate shortcut and thicker rings.
- The 24 OffscreenViewport tests and 28 focused editor tests passed. The offline documentation generator verified all 52 guides.
- Full acceptance remains open. Strict SwiftLint reports 24 findings on unchanged lines. The localization scanner reports an unrelated missing rig warning translation, and the broader localization run reported a Movie Maker frame-rate test failure. macOS and iOS visual checks require their target environments.
