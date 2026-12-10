# Retain compositing buffers for live source cameras

## Changes

The environment composite now prunes uniform rings using `ExtractedCameraRenderViewTargets.activeCameraIDs`. This keeps the ring during a temporarily deferred render and still retires it when the source camera is gone. Worlds without the camera-target resource continue to use extracted views.

## Validation

The test uses the real render-world plugins, an active source camera ID with no extracted view, and headless GPU buffers. Before the fix, the compositor's update replaces the exact buffer on the next write. After the fix, that write returns the same buffer, and removing the active ID retires the ring. The focused WSL runner recompiled the changed production and test files and relinked them into the previous matching AdaEngine build. Red, Green and Refactor results are recorded.
