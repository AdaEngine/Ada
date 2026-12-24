# Implementation plan for 3D flight controls

## Summary and technical context

Use the approved revision 1. Extend the native editor camera in Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportModel.swift with per-view, main-actor navigation state. Use normalized platform wheel deltas. Keep camera position independent from speed adjustment. Clear transient data on cancellation and view switches. Preserve mouse capture across wheel phases in Sources/AdaUI/DSL/OffscreenViewport.swift. No persisted data or scene picking.

## Constitution check

The accepted design and proposal cover the input and visual states. Swift Testing exercises production input, camera updates, cancellation and gauge readings. Preserve unrelated work and use the existing observation and drawing mechanisms. No public API or third-party dependency is needed.

## Structure and verification

1. Reproduce the RMB wheel translation and capture loss in Editor/Tests/AdaEditorTests/EditorViewportNavigationTests.swift and Tests/AdaUITests/OffscreenViewportTests.swift. Check speed, Shift, movement, scroll reversal, invalid input and isolation.
2. Keep the readout in the viewport. Draw it in a noninteractive canvas in EditorSceneViewportView.swift with the existing Studio colors, fonts and Material icons. Verify expiration, direction, precision, localization and small bounds. Inspect a native render against preview.png on Windows, macOS and Linux where available.
3. Update Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneAuthoring3D.md. Verify links in AdaEngine.md and StudioTerrain.md, offline listing, DocC, and both scenarios in blank and terrain views. Run focused tests, contribution checks, convergence and independent review. Report unavailable hardware or tools.

## Risks

Guard against a lost button release, interaction with brush and transform drags, stale gauges in an idle frame and expensive full editor layout invalidation. Do not change Play or a scene camera.

