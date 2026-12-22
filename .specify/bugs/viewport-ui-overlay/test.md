# Verification — UI overlays in scene Play and captured frames

- **Result**: verified for the engine and the Studio Play world; not verified in a live Studio window.

Windows 11, Swift 6.3.1.

## Red and Green (runner records)

`SceneViewUIOverlayTests` before the fix: input never reaches the overlay button, no overlay render items exist, the
view has no window and no size, a broken source is not reported (runner Red, behavioural failures). After the fix all
6 tests pass (runner Green, same test content).

With `ADAENGINE_VIEWPORT_OVERLAY_GPU=1` (real Vulkan renderer, also added to `script/validate_gpu.sh`) the captured
frame of a game with a 2D camera and with a 3D camera contains the overlay's red square at its position and the scene
colour elsewhere.

## Studio

`EditorPlayOverlayTests` passes: Scene Play's world has the overlay render pass. `EditorMultiplayerHUDRuntimeTests`
passes. `EditorScenePlayNavigationTests/viewportNavigation` timed out once in a combined run on a loaded machine and
passed twice alone; it does not touch overlays.

## Not verified

- No GUI Studio was launched (another session was recording builds there), so the overlay in the real Play viewport,
  Run window, `editor.play.capture`, and Movie Maker output are covered by the engine tests and the Play-world check,
  not by a screenshot from Studio.
- Pointer-over-overlay with touch input, resize/scale-factor change, pixel-perfect cameras and glass overlays have no test.
- A frame could in principle be signalled complete before the overlay command buffer is committed (the camera nodes
  signal first); the read happens after a main-actor hop on the same queue, and no missing overlay was observed.
