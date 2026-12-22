# Environment composite drops buffers for temporarily deferred cameras

- **Result**: in-contract
- **Reported**: 2026-12-07

## Reproduction

On the local third-person fixture, a delayed WebGPU completion can fill the offscreen display ring. The scene view then keeps the source camera active and temporarily assigns its embedded window as the target. Camera extraction skips the window target but still records the source camera as active. The environment composite discards its uniform ring when that camera is absent from the render query. The next frame that can render rebuilds the ring. In the late browser trace, new 624-byte buffers are repeatedly referenced at composition binding 4. The environment block at this binding consists of three matrices and 27 four-component vectors.

## Remediation and validation

Use the set of live source cameras to retain the composite uniform rings, matching the main 3D and shadow nodes. Keep the existing extracted-view handling when the render world has no source-camera resource. Test buffer reuse through one extraction gap and eviction after the source camera is removed. Re-run the local Chromium movement capture with shadows.
