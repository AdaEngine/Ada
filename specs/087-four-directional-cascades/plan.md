# Implementation plan for four directional shadow cascades

## Scope and constraints

The signed design is `spec.md`. This is a Swift 6.2 AdaCorePipelines improvement with
shared WESL/WGSL shaders. Retain the single directional atlas, independent local-light
passes, one-cascade default and PCF/PCSS behavior. No new dependency, preset, serialized
field, panel, asset or backend is required. The existing editor number field and resolution
availability should use the renderer's allowed range without changing layout or styling.

## Design decisions

1. Give ShadowSettings3D one count limit and a derived effective tile size. Clamp at the
   convenience property, math and renderer boundaries. Keep the existing single-map
   projection and near/far sanitization. Preserve the existing fitting and overlap formula.
2. Fit and cull the fourth slice. Reserve four separate stable and four moving list keys,
   reset the statistics for the complete range, and handle camera/count/size changes.
   Test both the main path and the small static atlas path. At 2048 pixels per tile, width
   is 8192. Reuse the cache's byte guard to avoid an extra oversized copy.
3. Preserve the public split vector's far limit and count. Append the new projection and
   depth information to the Swift and shader layouts in lockstep. Select the same four
   intervals in forward shading, debug tint, volumetric visibility and shadow-gap queries.
   Use the previous edge to compute each transition width, including final field coverage.
   Clamp every sample to the chosen tile. Existing shadow filter code already takes bounds.
4. In the external benchmark project, expose the count on Many Foxes. Run three and four
   on the same actor count, seed, asset, viewport, shadow distance and antialiasing. Keep
   a separate matched single-sample comparison against the native Bevy stress example.
   Report actual render settings, per-pass data, mean FPS and frame-time percentiles.

## Validation and delivery

First record failing behavior tests for clamping, frustum coverage, the actual atlas,
fourth range and returning to a smaller count. Compile the owning Swift module and test
objects in a Windows debug overlay with the same dependencies as the existing harness.
Check the reflected shader ABI, render Vulkan frames, run the existing three-cascade golden,
fog and cache coverage where supported, and rerun after refactoring. Run the existing
contribution checks and list unavailable platform jobs separately. Inspect status and hash
originals before applying identical edits in the shared engine checkout. Do not mix in
unrelated ongoing changes. Request an independent review of implementation and evidence.

## Documentation

For game developers, extend `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/EngineRenderingFoundation.md`
under Shadows. Existing navigation in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` reaches
this article. Include a working four-map example, budget, clamping, debug tint and
compatibility. Verify example APIs in the Vulkan test, check navigation and run the
repository guide checks. Record benchmark methodology and captures in Tools/ManyFoxes.

## Constitution check

The unchanged design has explicit approval. The plan retains the owning APIs, separate
test evidence, existing editor controls, independent review and required platform gates.
There is no new subsystem, migration or out-of-scope change.
