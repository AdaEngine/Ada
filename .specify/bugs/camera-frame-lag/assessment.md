# Bug Assessment: 3D cameras lag behind the extracted scene

- **Slug**: camera-frame-lag
- **Created**: 2026-12-26
- **Source**: pasted text
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

A first-person weapon flickers while moving after migrating Zerg Rush to the standard Core3D path.

## Symptom

Camera-relative geometry moves erratically during translation, rotation and jumping. Its local pose should stay fixed when the game moves the camera and geometry as a unit. The world transform, culling frustum, view and projection should describe one frame.

## Reproduction

1. Spawn a Camera3D with a transform and a local point near the camera using the standard camera, transform and model plugins.
2. Run preUpdate, move or turn the camera or its parent in the gameplay step, then run postUpdate.
3. Compare the published view and projection against the final global matrix and the selected lens before extraction.
4. On Windows run Zerg Rush Checks/motion.py with --inspect depth --seconds 6 during the same benchmark orbit. The fraction of depth samples below 13 in a fixed region of the weapon oscillates as the player moves. Compare the region and consecutive frames after the fix.

## Suspected Code Paths

- Sources/AdaRender/Camera/CameraPlugin.swift registers CameraSystem on preUpdate and extracts an existing GlobalViewUniform.
- Sources/AdaTransform/TransformPlugin.swift propagates gameplay poses on postUpdate.
- Sources/AdaScene/3D/Model3DPlugin.swift prepares the scene for extraction.

## Root Cause Hypothesis

High confidence. CameraSystem publishes before gameplay moves the camera, then the 3D extractor reads new geometry with the previous view. Moving by 0.1 m in one frame exceeds the distance from the eye to some of the weapon. The 2D follow controller already calls CameraSystem.refreshView after transforms propagate.

## Proposed Remediation

Use the existing CameraSystem.refreshView for the main 3D graph after both transform systems and before extraction. Keep the early camera update available to gameplay, keep 2D control independent and keep the standard projection and culling calculation.

**Files likely to change**

- Sources/AdaScene/3D/Model3DPlugin.swift
- Sources/AdaScene/3D/PerspectiveCamera.swift
- Tests/AdaSceneTests/Camera3DFrameTests.swift

**Tests to add or update**

Exercise the plugins with a root camera, a parented camera, same-frame lens changes, and a camera on another graph. Confirm that the final transform and the published view describe the same frame and that 2D behavior is unaffected.

## Risks & Considerations

Account for a new camera during an update, missing window resources and invalidating an active query. Limit extra work to 3D cameras. No public API or data migration is needed.

## Open Questions

None.
