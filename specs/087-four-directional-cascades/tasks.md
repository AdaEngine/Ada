# Four directional shadow cascades tasks

## Setup and safety

- [x] T001 Confirm the approved digest, register scope and confirm the single atlas and cache ownership.
- [x] T002 [US1] Record failing count, split, overlap and fourth atlas tests in Tests/AdaEngineTests/RenderQuality3DTests.swift and Tests/AdaEngineTests/Render3DSkinningBatchTests.swift.

## Four visible ranges

- [x] T003 [US1] Apply the shared limits and projection fitting in RenderQuality3D.swift, Environment3D.swift and CascadedShadow3DMath.swift.
- [x] T004 [US1] Extend DirectionalShadow3DRenderNode.swift and Lighting3D.swift with a fourth tile, visibility slot, independent list keys, projection and depth boundary.
- [x] T005 [US1] Match Main3DRenderNode.swift and flat3d.wesl for receivers, tint, all overlaps and the last edge. Update DebugView3D.swift and Tests/AdaRenderTests/BuiltInWESLShaderTests.swift.
- [x] T006 [US1] Match VolumetricFog3DRenderNode.swift and volumetric_fog_common.wgsl for both fog consumers.
- [x] T007 [US1] Enable four in Tools/ManyFoxes, retain three and verify counters in Probe/compare.py in the external project.

## Compatibility and evidence

- [x] T008 [US2] Update the numeric bounds in Editor/WebUI/src/environment-inspector.js and src/ui/inspector.jsx. Verify existing field edits and undo in test/viewport-view.test.mjs.
- [x] T009 [US2] Verify legacy modes and the four-to-three transition in Vulkan, exercise the cache, debug tint, lighting, fog and shader layouts and record Green and Refactor results.
- [x] T010 [US1] Run the controlled 120, 1000 and 2000 character comparisons, validate the captures and record the methodology in Tools/ManyFoxes/README.md.
- [x] T011 [US2] Update EngineRenderingFoundation.md, check the example and DocC links, run available guide checks and record validation limits.

## Validation notes

The approved specification is unchanged. The review tests cover integer limits, split
monotonicity and overlap, unchanged legacy behavior, WESL layout, shadow caches, moving
skins and atlas downsizing. The Vulkan test checks four nonempty passes and a fourth
receiver tint, then removes the last cascade and disables shadows. The DocC example is
linked from the engine overview. Windows Vulkan is the locally exercised backend.

### Animated scene

The external test follows [Many Foxes](https://github.com/bevyengine/bevy/blob/76295a0d268e5a72079e4c2d7ba7db18bcf259ff/examples/stress_tests/many_foxes.rs).
Both release builds used a 1920 × 1080 Vulkan window without vertical sync on Windows,
a Ryzen 9 7900X, 32 GB of RAM and an RTX 4070 with driver 610.88. Each run warmed up for
five seconds, then measured sixteen seconds. The table pools the intervals of two runs
with the second profile order reversed. Both engines used the same animated asset with
576 triangles, 24 joints and independent Run players, and 2048-pixel directional tiles.
The three- and four-cascade atlases were 6144 × 2048 and 8192 × 2048 respectively.
There were no pose skips. Each Ada player advanced on every simulation step, including
warm-up. The final camera counters in all 30 Ada runs recorded 576 triangles per actor
plus two for the ground plane.
The shadow distance was 2.8 times the outer radius parameter.
The two Bevy MSAA runs with 120 actors measured 399 and 497 FPS. Their pooled
mean below includes both. Small differences should be interpreted with caution.

Ada uses a single character entity and packed palettes for this rigidly attached single
mesh. Bevy uses its example's node hierarchy. Ada counts render intervals and Bevy counts
updates in Last. The figures indicate throughput on this host. AA, tone mapping and filter
kernels differ. The no-AA rows remove the sample count difference. Times are milliseconds.
Draw counts are from the last sampled Ada pass counters. An em dash means not recorded.

| Actors | Engine | Cascades and AA | Frames | FPS | Mean | p95 | p99 | Camera draws | Shadow draws |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 120 | Ada | 3, FXAA | 16883 | 527.5 | 1.90 | 2.39 | 2.69 | 2 | 6 |
| 120 | Ada | 4, FXAA | 16564 | 517.6 | 1.93 | 2.42 | 2.76 | 2 | 8 |
| 120 | Ada | 3, no AA | 18827 | 588.3 | 1.70 | 2.15 | 2.45 | 2 | 6 |
| 120 | Ada | 4, no AA | 17961 | 561.2 | 1.78 | 2.24 | 2.54 | 2 | 8 |
| 120 | Bevy | 3, no AA | 16619 | 519.3 | 1.93 | 2.31 | 2.54 | — | — |
| 120 | Bevy | 4, no AA | 15454 | 482.9 | 2.07 | 2.50 | 2.86 | — | — |
| 120 | Bevy | 4, MSAA 4× | 14336 | 448.0 | 2.23 | 2.89 | 3.21 | — | — |
| 1000 | Ada | 3, FXAA | 8999 | 281.2 | 3.56 | 4.28 | 4.56 | 7 | 21 |
| 1000 | Ada | 4, FXAA | 8506 | 265.8 | 3.76 | 4.48 | 4.86 | 7 | 28 |
| 1000 | Ada | 3, no AA | 8978 | 280.5 | 3.56 | 4.29 | 4.68 | 7 | 21 |
| 1000 | Ada | 4, no AA | 8566 | 267.7 | 3.74 | 4.41 | 4.68 | 7 | 28 |
| 1000 | Bevy | 3, no AA | 7169 | 224.0 | 4.46 | 5.24 | 5.71 | — | — |
| 1000 | Bevy | 4, no AA | 6386 | 199.5 | 5.01 | 5.78 | 6.33 | — | — |
| 1000 | Bevy | 4, MSAA 4× | 6254 | 195.4 | 5.12 | 5.89 | 6.53 | — | — |
| 2000 | Ada | 3, FXAA | 4976 | 155.5 | 6.43 | 7.46 | 8.03 | 13 | 39 |
| 2000 | Ada | 4, FXAA | 4909 | 153.4 | 6.52 | 7.46 | 7.88 | 13 | 52 |
| 2000 | Ada | 3, no AA | 5018 | 156.8 | 6.38 | 7.32 | 7.72 | 13 | 39 |
| 2000 | Ada | 4, no AA | 4898 | 153.0 | 6.54 | 7.54 | 8.16 | 13 | 52 |
| 2000 | Bevy | 3, no AA | 4243 | 132.6 | 7.54 | 8.52 | 9.21 | — | — |
| 2000 | Bevy | 4, no AA | 3633 | 113.5 | 8.81 | 9.84 | 10.62 | — | — |
| 2000 | Bevy | 4, MSAA 4× | 3654 | 114.2 | 8.76 | 9.74 | 10.36 | — | — |

An additional Ada configuration instantiates all model nodes as ECS entities and keeps
independent animation and four cascades with FXAA. Its FPS, p95 and p99 were as follows.

| Actors | FPS / p95 / p99 |
| ---: | ---: |
| 120 | 518.5 / 2.42 / 2.71 |
| 1000 | 124.5 / 9.27 / 9.83 |
| 2000 | 66.4 / 16.61 / 18.07 |
