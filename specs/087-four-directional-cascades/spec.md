# Four directional shadow cascades

- **Work item** `087-four-directional-cascades`
- **Kind** Improvement to AdaEngine directional shadows
- **Status** Draft for design approval
- **Requested** 2026-12-30 for the Many Foxes comparison with Bevy

## User Scenarios & Testing

### Four visible shadow ranges (P1)

A developer sets `environment.shadowCascadeCount = 4`. Near and distant animated actors
cast shadows into the appropriate slices of one directional light. The cascade debug view
distinguishes all four ranges. Moving the camera across a split keeps the shadow continuous.

### Keep existing scenes stable (P1)

Loading settings without an explicit count still gives one cascade. Existing choices of
one, two or three keep their coverage, filtering, tile dimensions and defaults. Switching
between counts at runtime discards obsolete resources, cached slices and visibility counts.

## Requirements

- FR-01. Accept one through four cascades through the existing directional settings and
  clamp out-of-range counts at the public convenience setter and at render time.
- FR-02. Compute four ordered depth intervals ending at the effective shadow distance.
  Give each a distinct light matrix, culling pass, tile, receiver selection and debug tint.
  Blend across all three inner boundaries and respect the final range when fading into
  other shadow techniques. Keep filtering inside each tile.
- FR-03. Support 2048 pixels per cascade. Limit the horizontal atlas to 8192 pixels,
  retaining the current limits for smaller counts. Keep local light shadows unchanged.
- FR-04. Default the external Many Foxes benchmark to four cascades, retain a three-cascade
  control and expose individual pass counters. Leave existing game and engine presets intact.
  Use the same animated asset, viewport, shadow distance and number of actors in both trials.

## AdaEngine Design

AdaCorePipelines owns directional settings, frustum fitting, cache keys, atlas layout, lighting
uniforms and their shader consumers. Use the existing horizontal atlas for the extra slice.
This keeps the four-tile 2048 case within the existing width budget and avoids changing the
one-to-three layouts. All direct, volumetric, debug and fallback consumers must agree on split
distances and matrices. Keep the existing split and blend controls, scene format and resource
bindings. A second light would change lighting and coverage. A global increase in presets
would impose memory and frame costs on existing scenes.

Use shared shader sources across the native and WebGPU backends. Verify the Windows Vulkan
path locally. Record other platform coverage separately. No new editor panel or change to
game mechanics is part of this improvement.

## Documentation

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/EngineRenderingFoundation.md`,
already listed under Topics in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Include
the four-cascade configuration, resolution cap, atlas cost and a debug-view check. Verify the
example in the GPU tests, check DocC links and run available repository documentation checks.
Record the benchmark commands and results in the Many Foxes project.

## Success Criteria

- SC-01. Count, split, blending and atlas tests cover 1, 2, 3 and 4, invalid counts,
  finite bounds and resizing back to a smaller count.
- SC-02. A real Vulkan run shows an 8192 × 2048 atlas for four 2048 tiles, four distinct
  shadow passes, and a visible fourth range. Existing one-to-three regression tests pass.
- SC-03. Measure three and four cascades at 1920 × 1080 with 120, 1000 and 2000 independently
  animated foxes. Report mean FPS, frame-time percentiles, pass counts, and the Bevy settings.
  No pose skipping or reduction in model detail is allowed.
