# Core3D browser startup and presentation

- **Slug** webgpu-core3d-presentation
- **Created** 2026-12-26
- **Severity** high
- **Verdict** reproduced on Windows with Chrome and an NVIDIA adapter

## Report

A release build of a Swift first-person game reached the first wave in the simulation. The WebGPU canvas initially showed no output. After exporting the missing particle variants the canvas still showed the title menu several seconds into a fight.

## Reproduction

1. Export a Core3D scene using the Swift WebAssembly SDK and the Ada web exporter. Include a camera with indirect lighting and visible particles on the first frame. Zerg Rush uses this combination during warmup.
2. Run the export in a desktop browser with WebGPU. Read the render world's `RenderGraphDiagnostics` records after a few updates. Compare the count returned by `__adaSAGAHost.metrics().presentedFrames` to a changing HUD or a known menu transition.
3. After the shaders load, start combat and check the canvas for the same transition. A frame encoded on the Swift side can still be waiting for browser pipeline creation and presentation.

## Root causes

- The exporter only emitted the single-target particle shader. `Particles3DRenderNode` requests a shader with `PARTICLE_INDIRECT` for two color targets. The optional third target adds `PARTICLE_REFLECTION_RESPONSE`. A missing module throws before the window can present.
- The browser window used an unlimited presentation queue. Swift could submit frames on each animation callback while the ordered device queue was still compiling the first pipelines. The display kept showing stale states after the player moved on.

## Proposed remediation

Export each attachment layout and let a browser window reuse SAGA's two-presentation bound. Yield at drawable acquisition if both slots are taken. This keeps the browser event loop free to finish the older frame.

## Risks

Closing a window must wake suspended acquisitions. WebXR and windows with custom surfaces also use the browser backend. Preserve the existing retirement path, offscreen exclusion and native platform scheduling.
