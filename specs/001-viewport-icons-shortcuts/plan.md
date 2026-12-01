# Implementation Plan — Viewport Icons and Tool Shortcuts

## Summary

Extend the native Scene viewport marker overlay and reuse the toolbar's tool action for focused keyboard input. Apply a thicker drawing style to the existing transform handle geometry in the scene viewport.

## Technical Context

Swift 6.2 language mode and SwiftPM under Editor. Shared AdaUI covers native desktop and touch. Scene serialization, game input and the browser shell retain their current interfaces. Cache icon textures across frames and classify only entities already matched by the marker query.

## Constitution Check

The contributor approved the English design and both visual proposals. Changes stay in the native editor and its tests and guide. Verification runs through the contribution workflow and an independent reviewer.

## Project Structure and Validation

- Resolve marker style alongside the existing metadata in EditorGizmoOverlayModel.swift. Use filled silhouettes derived from the bundled Material Symbols in shared editor resources. Cache textures, preserve custom color and size, and layer icon draws with camera guides and the scene transform gizmo.
- Keep the focused viewport input and its toolbar action in EditorSceneViewportModel.swift, EditorSceneViewportView.swift and EditorSceneViewportControls.swift. Use one binding per tool and a localized tooltip format in the existing toolbar button.
- Pass the 4-point scene style to EditorTransformGizmo.swift from the native scene drawing path. Preserve shared preview and immersive defaults.
- Extend EditorGizmoTests and EditorTransformGizmoTests to exercise projected icon classification and viewport keyboard dispatch. Use real scene input and the existing interaction host for runtime coverage.
- Update Editor/Documentation/EditorGuide.md and regenerate its offline catalog. Run the existing localization and offline documentation checks.
- Use SwiftPM Editor tests, the editor contribution profile and the Windows native validation path. Inspect normal and narrow native 2D and 3D views, all four tooltips, and foreground text and Play input. Record platform and hardware evidence actually available.
