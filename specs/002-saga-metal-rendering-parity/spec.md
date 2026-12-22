# Feature Specification — SAGA Metal rendering parity

**Created** 2026-12-05

**Status** Draft for approval

The Apple renderer uses SAGA Metal. After the cutover, cameras lost native MetalFX spatial and temporal reconstruction. SAGA already supports Metal ray queries in compute. AdaEngine's existing path tracer uses a fragment shader, and SAGA's Metal render path currently rejects that shader's acceleration structure binding.

## User Scenarios & Testing

### User Story 1 — Run MetalFX in an Apple game (Priority P1)

A game developer can render at a reduced resolution and use MetalFX for the final image. Existing camera settings continue to load.

1. Given a supported device, when an ordinary window camera requests spatial upscaling below scale 1, the scene renders at the requested input size and a MetalFX spatial pass produces the configured output size.
2. Given a supported device, when a 3D camera uses automatic temporal reconstruction, a MetalFX temporal pass resolves the frame before UI compositing. The camera reports MetalFX as the active method.
3. Given an unavailable MetalFX scaler, an automatic temporal camera uses the portable reconstruction and an ordinary spatial camera uses native resolution when the capability is absent. If the spatial pass declines an otherwise valid target, the existing presentation pass draws the frame.

### User Story 2 — Use the existing path tracer with Metal ray queries (Priority P1)

A game developer can use the engine's hardware traversal path on a Metal device that supports fragment-stage ray queries, using existing scene settings.

1. Given a supported device and a scene eligible for hardware traversal, when the developer selects automatic or hardware ray-query intersection, the existing path tracer builds and binds its scene structures, uses the Metal ray-query shader, and reports hardware traversal.
2. Given a device without render-stage ray queries, or a scene requiring software traversal, when the developer renders the same scene it produces an image through the existing software BVH and retains the applicable fallback reason. Explicit software mode retains its current behavior.

### Edge Cases

- Two temporal cameras maintain independent history. A resize, cut, or explicit reset invalidates affected history before reuse.
- Pixel-perfect and foveated cameras retain their current sizing and presentation rules. Older scene files that omit a temporal method retain their existing automatic request.
- Acceleration structures remain valid through submission and are rebuilt when required by scene updates. Render-stage eligibility is checked separately from compute eligibility.

## Requirements

### Functional Requirements

- **FR-001** Restore the spatial and temporal MetalFX paths for macOS and iOS when the respective scaler and required textures are available. Runtime capability and successful scaler creation determine availability. Every path produces a defined frame on a scaler rejection.
- **FR-002** Respect existing opt-ins. The automatic temporal method chooses MetalFX on a compatible Apple renderer. Explicit portable or DLSS requests retain their current selection and fallback rules. Diagnostics show the actual implementation used.
- **FR-003** Enable fragment-stage Metal ray queries in SAGA only when the device can execute them. The AdaEngine path tracer consumes that capability. Existing compute-ray-query callers retain their capability on devices that lack render-stage support.
- **FR-004** Preserve the software path tracer and its scene eligibility checks. Scope hardware parity to the engine's existing triangle traversal on Metal. Unsupported geometry continues through the existing eligible fallback, with a reason where the engine reports one.
- **FR-005** Preserve depth, motion, and reactive-mask inputs for MetalFX temporal upscaling. Keep UI outside temporal history and preserve automatic and explicit reset behavior.
- **FR-006** Ship any required SAGA runtime and compiler changes in the dependency revision used by normal AdaEngine builds. Browser, headless, and non-Apple platform behavior retains its current capabilities and fallbacks.

## Success Criteria

### Measurable Outcomes

- **SC-001** Read back a spatial MetalFX frame at a below-native input scale and confirm the expected output dimensions and image content. Read back multiple temporal frames from the production graph, verify active MetalFX diagnostics, and validate resize/reset and independent camera histories.
- **SC-002** Run a SAGA fragment-shader hit/miss test on a Metal GPU, then run AdaEngine's production hardware-versus-software traversal scene. Assert the hardware status and apply the existing mean color error threshold of `0.005` to the same scene after convergence.
- **SC-003** Exercise native capability rejection and software or portable fallback without dropped output. Run the existing macOS GPU validation and relevant Vulkan and browser regression coverage. Record a physical iOS run for iOS support and identify unverified targets in the release evidence.

## Assumptions

- This restores spatial and temporal upscaling. Frame interpolation and MetalFX denoising have separate requirements.
- Ray tracing means the hardware traversal of AdaEngine's existing path tracer. Hybrid reflections and new lighting features remain separate work.

## AdaEngine Design

AdaRender owns Apple camera selection, the scaler state, and fallback. Submit MetalFX through SAGA's existing Metal native-pass interface in the same command sequence as the producer and consumer, with declared texture access. Reuse the current camera and temporal reconstruction interfaces. Check texture and scaler compatibility before accepting the native path and preserve per-camera history across eligible frames.

SAGA owns Metal shader generation, stage-specific capability detection, binding and resource lifetime. Use a Metal acceleration structure binding in the existing fragment-shader path and keep compute ray-query support independent. A compute port of the whole path tracer would change the engine render graph and duplicate backend validation. Reusing the fragment path keeps traversal and shading shared across backends.

Update the [spatial upscaling guide](../../Documentation/SpatialUpscaling.md), the rendering foundation guide and the engine DocC articles for upscaling and hardware path tracing. Register the DocC article in the [AdaEngine catalog](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Compile the documented camera example and check the DocC navigation and fallback descriptions against the GPU evidence.
