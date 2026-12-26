# Bug Fix: Publish the final 3D camera pose before extraction

- **Slug**: camera-frame-lag
- **Fixed**: 2026-12-26
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The early camera update computes a useful viewport for gameplay. It ran before gameplay movement and before global poses propagated. Main3D could then extract the previous view with the new geometry. Refresh the existing camera and view uniform after global transforms settle.

## Changes

| File | Change | Notes |
| --- | --- | --- |
| `Sources/AdaScene/3D/Model3DPlugin.swift` | Modified | Registers the final view update on postUpdate |
| `Sources/AdaScene/3D/PerspectiveCamera.swift` | Modified | Runs after both root and child transform propagation, filters by Main3D, calls the existing camera refresh and updates the uniform in place |
| `Tests/AdaSceneTests/Camera3DFrameTests.swift` | Added test | Exercises the real schedule with a texture target and the stock plugins |
| `Tests/AdaSceneTests/Camera3DIsolationTests.swift` | Added test | Moves actual 2D and 3D camera bundles together and checks the frustum and the preserved orthographic view |
| `Tests/AdaEngineTests/Render3DCameraEffectsTests.swift` | Updated test | Checks the first moved image, matrix, next stationary image and first image after a cut on the GPU |

## Tests Added or Updated

`Camera3DFrameTests.publishesFinalView(parented:)` changes a root or parent pose and field of view between preUpdate and postUpdate. It checks the resulting view, projection, combined matrix, agreement with the camera and a camera without a graph. The additional isolation test supplies both render graphs and checks that after the transform changes only the 3D camera has its view refreshed.

The GPU motion-history test compares the uniform to the current transform immediately after translation. It checks the next stationary image against the settled view. A cut must move on its first image, discard blur history and match the next stationary image.

## Local Verification

- Ran the scoped Swift test with the contribution runner. Both cases reproduced the stale matrices on the original code. Both passed after the repair and again after replacing temporary collection storage with declared component references.
- Removed an unused texture helper and redundant imports in Model3DPlugin. The terrain fallback uses the shared texture cache.
- The Windows Vulkan scene test and its measurement limits are described in [test.md](./test.md).

## Deviations from Assessment

None. The change is internal. It preserves the 2D follow path, early camera availability and all public component and rendering APIs.

## Follow-ups

Keep render extraction and movement in the same frame when adding new 3D camera controllers. The existing camera setup contract and user instructions are unchanged.
