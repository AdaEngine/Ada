# Implementation plan — SAGA Metal rendering parity

[Approved specification](spec.md)

## Technical context

Swift 6.2 language mode. SAGA owns validation and encoding through Metal. AdaRender adapts the ordered queue and owns camera reconstruction. Use the existing Swift Testing packages and native rendering validation. Work from SAGA revision `77a5b9793f9604d2ce28b8ff7ec501502d6e7410` so both the compiler and native-pass contracts match AdaEngine.

## Constitution check

The human approved the current design. Root GPU tests exercise the normal renderer, and SAGA tests verify the underlying fragment shader and queue contracts. Track the exact source changes, preserve other working changes, and use independent review before completion. Follow physical-device requirements when recording platform support.

## Implementation sequence

1. Add SAGA fragment ray-query GPU readback coverage. Extend render-stage MSL generation and bind the resulting resource at the render encoder. Check capability separately at pipeline creation. Include indirect resource residency and preserve validation and lifetime tracking from the existing render command contract.
2. Verify hardware and software traversal in AdaEngine on the same scene. Enable production traversal only for the Metal render-stage capability. Keep Vulkan selection and existing fallback eligibility intact.
3. Exercise MetalFX native-pass encoding and the production temporal graph. Restore spatial and temporal scalers behind Apple SDK capability checks. Validate targets before recording and keep normal presentation available when a scaler declines. Track actual temporal selection and maintain per-camera history.
4. Verify the approved dependency revision and update user documentation. Run the required validation and independent review.

The runtime data and interfaces are described in [data model](data-model.md) and [contracts](contracts/renderer.md). Run production and SAGA tests using [GPU validation](quickstart.md).
