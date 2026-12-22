# Sponza + Ivy Frame Stutter

Measured on 2026-11-03 on Windows with an RTX 4070 12 GiB, Dawn 148 / D3D12, and Swift 6.3.1+Asserts.

## Confirmed cause

`LocalShadow3DRenderNode.update` identified live cameras from the currently extracted proxy entities with `Camera` and `GlobalViewUniform`. SceneView can temporarily skip extracting a camera while its publication ring is busy, even though the source camera is still in the scene. The node discarded the camera's atlas, face fingerprints, and uniform caches, then recreated the resources and rendered the atlas again when extraction resumed.

The detailed baseline run, `local-probes`, recorded 126 slow local atlas allocations, with a maximum of 202.96 ms. CPU time for the local shadow node peaked at 249.84 ms. This recurred during the second identical camera rotation, whose slowest published frame took 273.83 ms. The longest allocation was tagged resolution=1024. The full local atlas is 6144×4096 R32F with a corresponding depth/stencil texture. Shadow quality was held constant during this measurement.

The local shadow cache now uses `ExtractedCameraRenderViewTargets.activeCameraIDs` as the authoritative set of live cameras. An empty authoritative set still releases resources for removed cameras. Standalone render worlds without this resource use the existing query fallback. The same lifetime fix applies to directional shadow scratch uniforms. Existing fingerprints still detect light and geometry movement.

## Demo warmup

The first switch to DLSS off caused a separate pause of about 2.7 s due to seven initial PBR pipeline compilations with a different depth format, each taking around 350 ms. The demo now warms up regular and temporal rasterization during loading. Each stage waits for six actual SceneView publications. The temporal stage also requires successfully encoded frames. User controls become available after warmup and restoration of the selected mode. The wait has a timeout and supports cancellation.

For GPU meshlets, warmup loads the exact leaf stream with LOD off and then restores the selected hierarchical LOD. This moves the ivy's first large v1 index stream upload into startup. Engine defaults, texture and shadow resolutions, light count, and LOD error tolerance retained their original values.

## Measurement method

The optional `ADAENGINE_SPONZA_PROFILE_STUTTER=1` scenario records actual SceneView publication intervals directly. Across all comparisons, output is 3810×1684 with DLSS Quality at 2540×1123, 12 local lights, high shadows at 80 m, GPU meshlets, and 2 px LOD. The flying light and Hi-Z are off. Each stage changes only the setting it measures.

The scenario runs a 6 s stationary stage, two identical 12 s rotations, and 12 s of camera movement. Each LOD off/on and DLSS off/on stage takes 6 s, and each baseline/high shadow and lights off/on stage takes 4 s. Image and GPU index-counter readbacks stay outside the measured interval. Graph diagnostic snapshots and JSON writes occur between intervals. Async App timings that cross an interval boundary are excluded from per-frame CPU timings.

`ADAENGINE_STALL_PROBE=1` enables monotonic slow-operation markers. These runs used `ADAENGINE_STALL_THRESHOLD_MS=15`. Markers require opt-in. `WGPU.CompletionLatency` measures through callback delivery. WPR could not start because of policy error 0xc5585011, so the run produced no GPU ETW profile.

## Final run results

Of 5,545 publication intervals, **0 exceeded 200 ms** and 2 exceeded 100 ms. All camera movement and LOD switching stages stayed below 100 ms. The table shows each stage's longest SceneView publication interval.

| Stage | Before, ms (`local-probes`) | After, ms (`final`) |
| --- | ---: | ---: |
| First full rotation | 227.88 | 54.98 |
| Repeat of the same rotation | 273.83 | 54.03 |
| Movement through the gallery | 36.10 | 55.01 |
| LOD off and rotation | 302.85 | 50.83 |
| LOD on and rotation | 224.29 | 54.78 |
| DLSS off | 2707.82 | 103.07 |
| DLSS on | 296.65 | 80.88 |
| High shadows after baseline | 123.62 | 103.78 |

P95 was 18.92 and 18.35 ms on the two rotations and 19.27 ms during movement. The measurements cover a limited, reproducible route. The worst interval during gallery movement increased. Initial compilation now runs during loading.

The remaining 103–104 ms intervals occurred once each when disabling DLSS and increasing shadow quality. A resolution change needs a new atlas, which took 30.37 ms in the final run. The repeated allocations during movement were absent. The data did not establish another GPU stall or residency mechanism, and cache ownership was unchanged. The flying light was off for the recording, so dynamic point-light shadow faces are outside these results.

## Validation

`script/validate_webgpu.sh` used release, enable-testing, the isolated scratch directory `.build-codex/meshlets-p0`, and the native DLSS runtime. **47 tests across 17 suites passed in 31.932 seconds** with filter `ShadowCacheLifetime|LocalShadowPrecision|Meshlet|DLSS|Temporal3D|WGPUCommandCompletion|TintToolchain|TintShaderCompiler`.

Two new GPU tests allocate real atlas and depth textures. The first temporarily removes the extracted Camera/GlobalViewUniform, invokes the production update, and verifies that texture identity, fingerprints, and slots survive and rendering resumes without a redraw. Removing the source camera must release the cache. The second changes the camera pose, temporal input scale, and meshlet LOD and verifies reuse of static faces. The run also covered existing GPU meshlet, temporal, DLSS, and precision tests and fresh Tint checks. The full repository suite and Metal were outside this fix's test run.

Compact summaries and logs are in `Evidence/Meshlets/Stutter-2026-11-03`. Full raw intervals and diagnostics are in the task scratch directory under `stutter/*.json`. The earlier `fixed` and `fixed-repeat` runs predate the added warmup for the finest index stream. Use `final` for the final results.
