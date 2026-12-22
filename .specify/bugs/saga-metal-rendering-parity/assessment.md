# Bug Assessment — SAGA Metal rendering parity

- **Slug**: `saga-metal-rendering-parity`
- **Created**: 2026-12-05
- **Source**: Pasted report that SAGA lacks MetalFX and Metal ray tracing
- **Verdict**: Valid
- **Severity**: Medium
- **Result**: contract-change

## Symptom and reproduction

On an Apple GPU that supports MetalFX, select spatial upscaling for an ordinary window camera or automatic temporal upscaling for a 3D camera. SAGA leaves the former at native resolution and selects portable reconstruction for the latter. The earlier Metal backend provided both native scalers. In a path-traced scene, automatic intersection selects the software BVH on Apple even when the Metal device supports ray tracing.

## Root cause

- `SAGARenderDevice` reports no spatial upscaler and only exposes a temporal upscaler through DLSS. `TemporalReconstructionMethod.resolved` selects DLSS or portable reconstruction. The SAGA cutover removed the legacy MetalFX scalers in `9bd2575d6` and retained a native-pass interop hook.
- The pinned SAGA revision `77a5b9793f9604d2ce28b8ff7ec501502d6e7410` exposes compute ray queries based on `MTLDevice.supportsRaytracing`. Its render-stage shader generator rejects Metal acceleration-structure bindings. `PathTracing3DRenderNode` traces from a fragment shader, and `SAGARenderDevice.supportsRayQueries` currently returns false for Metal. Enabling the flag alone would leave the production path unable to compile and bind its tracing shader.

## Remediation

Restore MetalFX through the existing SAGA native pass and update the camera selection contract. Extend SAGA's Metal render-stage support so AdaEngine can use its existing path tracer on GPUs with render-stage ray queries. Verify real output and fallback for each path. The combined change adds a Metal render-stage capability to SAGA and changes current camera method selection. The design is in [SAGA Metal rendering parity](../../../specs/002-saga-metal-rendering-parity/spec.md).
