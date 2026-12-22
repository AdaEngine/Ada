# Meshlets v1 — Implementation and Validation, 2026-11-03

## Implemented behavior

Version 1 adds prepared clusters at full model detail, a CPU reference, GPU frustum culling, and a separate cluster map. The regular renderer stays the default for the engine and existing scenes. Sponza enables the experimental GPU mode. One button cycles through `disabled / cpuReference / gpu`, and the adjacent meshlet map button colors the clusters.

Native WebGPU was tested on Windows with an RTX 4070, D3D12, Swift 6.3.1, and pinned Swan/Dawn 148. The Metal processor was implemented but had no build or device validation on this machine. The browser processor still returns `nil`. This version supports frustum culling. Combined meshlet Hi-Z and cone culling are separate stages. Enabling existing Hi-Z selects the legacy renderer.

### Data preparation

`script/build_meshlet_tool.py` builds a separate CPU tool with meshoptimizer 1.3, commit `9e1f07b159d3cb777f1c67ed31fc11fd117986f4`, and verifies the sources and license by SHA-256. The C++ dependency stays outside the SwiftPM runtime and WASM graphs. `script/prepare_meshlets.py --builder native` writes an adjacent `.gltf.meshlets` file and JSON receipt. The Python reference scan provides an independent comparison. The profile of 64 vertices and 96 triangles preserves the original sequence of all triangles, including winding, duplicates, and degenerates.

The full Sponza + Ivy scene contains **8,812,576 triangles, 122,845 clusters, and 407 primitives**. The source `.gltf` and `.bin` files were retained. Both `lighting-pt.gltf` files were also prepared. The meshlets serve raster rendering and leave PT LOD and software BVH tracer performance unchanged. Provenance and comparisons of 64/64, 64/96, and 64/126 are in `Evidence/Meshlets/Preparation-2026-11-03`.

Version 1 of the `ADAMSHL1` disk format uses explicit little-endian fields, with 24 bytes for a header, 28 for a part, and 32 for a cluster. The reader enforces a 64 MiB limit and validates sizes, ranges, coverage, finite bounds, unique part identities, and the normalized-geometry digest. Unsupported, stale, missing, or corrupt sidecars fall back to source geometry. A change to source-buffer identity or index count invalidates prepared data. Editing GPU buffer contents in place requires a new mesh generation. Automatic hot reload and export packaging for derived files remain pending. For manual delivery, put the sidecar beside the model.

### Rendering and limits

Eligibility is checked after existing coarse culling, LOD, and batching. It requires static opaque PBR, a singleton batch, a triangle list, prepared data, and a draw pass that explicitly implements `MeshletGeometryDrawPass`. Instancing, MASK/BLEND, skinning, morphing, Shader Graph, parallax, force-visible draws, and unknown passes use regular geometry. Ivy is OPAQUE in this dataset. Four BLEND draws for the architecture retain the fallback.

The CPU reference merges adjacent visible ranges. The GPU tests a conservative world-space AABB against six frustum planes using the same rules, including affine reflection, nonuniform scaling, and shear. A part fully inside the frustum uses the original draw immediately. For partially visible parts, three compute passes per view classify clusters, run a prefix scan in groups of 256 threads, and scatter indices. Primitive order is preserved, with one indexed indirect draw per original coarse draw. In the GPU ABI, the descriptor is 64 bytes, the view is 144 bytes, and indexed arguments are 20 bytes.

Compute and its consuming raster pass use the same command buffer. The completion handler releases the ring slot, or the slot is released when an unsubmitted command is destroyed. Original buffers remain available for fallback, shadow, motion, and contact passes. Allocation, capability, or indirect draw failures restore the original index buffer and count together. Regular frames skip CPU readback of GPU counts.

Each buffer is capped at 128 MiB, the device-owned immutable upload cache at 256 MiB, transient resources at 192 MiB per ring slot, and inactive draw-resource caches at 32 MiB per slot. The limits are 65,536 clusters per draw and 524,288 per encode. Device limits are checked separately. These budgets apply individually and can coexist. Caches persist when the mode is switched Off and are released with their owners.

### Meshlet map

`DebugView3D.meshlets` assigns a stable color to the actual local cluster ID. Full geometry preserves the silhouette, and surfaces without an eligible map appear gray. The debug path creates the expanded vertex stream on first use, caps it at 512 MiB, and uses one draw per part without visibility compaction. The map switches the demo to full-scene raster rendering and disables DLSS for 1:1 output. PT remains a separate mode. Production A/B measurements exclude the map's time and memory.

## Validation

The release validation build using `script/validate_webgpu.sh` passed **48 tests in 13 suites in 28.573 seconds**. The filter was `Meshlet|Render3DDebugViewSettingsTests|PathTracing|DLSS|Temporal3D|SponzaCameraTests|WGPUCommandCompletion`, with `ADAENGINE_VALIDATE_SPONZA=1` and `ADAENGINE_DLSS_TESTS=1`. Coverage included fresh SPIR-V → WGSL compilation, actual GPU pixels and readback, all/none/partial compaction, multiple draws, 255/256/257 and 65,536 cluster boundaries, ring exhaustion and reuse, affine camera and object transforms, the debug map, and fallback for a custom DrawPass. ModelAsset3D tests use temporary glTF files with missing, valid, stale, and corrupt sidecars. The filter also covers PT, DLSS, temporal, camera, and completion regressions. See `Evidence/Meshlets/Implementation-2026-11-03/validate-meshlets-seventh.log.gz`.

`python script/test_prepare_meshlets.py` passed **3/3 tests**, including native builder invocations for three profiles. `git diff --check` passed. This run covered the dedicated native validation package. A full cross-platform `swift test --parallel` run was outside its scope.

Earlier related suites covered shadow filtering, skinning batches, and existing WebGPU visibility. Four old golden-image mismatches occurred byte-for-byte in the previous baseline. The SHA-256 hashes of the actual PNGs match the pre-meshlet captures. The comparison is in `Evidence/Meshlets/Implementation-2026-11-03/legacy-golden-comparison.json`. Reference images were retained.

## A/B methodology

`ADAENGINE_SPONZA_PROFILE_MESHLETS=1` compares the three modes on the full scene. Directional shadows are identical across modes. DLSS, local lights, the flying light, Hi-Z, and the map are disabled. Initial warmup is three seconds of the exterior view and a six-second full gallery rotation. Gallery rotation and stationary exterior then run in three alternating rounds, each with a one-second warmup and a four-second measurement. This gives 18 cases at a fixed window size and resolution.

The run measures SceneView publication intervals and CPU render graph encoding time. GPU timestamps and native Present are outside these measurements. It reads the actual GPU index count after each measurement as a single sample. Fully visible parts bypass compaction, so the count may be absent. Candidate, fast-path, and fallback triangles are recorded separately.

The first serial-scan prototype ran slower than the legacy renderer. The original JSON is saved as `initial-serial-scan-benchmark.json.gz`. Those measurements prompted a fully visible bypass, parallel scan within groups, and batched compute encoding in three passes per frame. The final results use the revised implementation.

### Final native results

All 18 cases ran at **1890 × 843**. FPS per repeat is `1000 / mean(published interval)`. The table shows medians across the three repeats, and p95 is the median of the three individual p95 measurements. CPU encoding is the median of `Main3DRenderNode` timing samples and is measured separately from frame time.

| View / mode | FPS | Mean interval, ms | p95, ms | Main CPU encode, ms |
| --- | ---: | ---: | ---: | ---: |
| Gallery / disabled | 122.79 | 8.144 | 10.206 | 2.460 |
| Gallery / cpuReference | 116.17 | 8.608 | 10.943 | 2.467 |
| Gallery / gpu | 102.75 | 9.732 | 11.837 | 3.748 |
| Exterior / disabled | 56.33 | 17.751 | 35.764 | 5.640 |
| Exterior / cpuReference | 52.53 | 19.035 | 38.558 | 7.382 |
| Exterior / gpu | 64.09 | 15.603 | 35.407 | 5.605 |

In the gallery, legacy repeats recorded 122.79 / 123.08 / 120.89 FPS, and GPU repeats recorded 102.75 / 99.94 / 108.28 FPS. The GPU mean interval was about 19.5% longer, and CPU encoding also cost more. The last samples show that culling ran, with 134–136 compacted draws, 56–58 fully visible draws, and four alpha fallbacks. The sampled compacted index count was 1,546,164–1,592,766. This sample covers compacted draws only and was taken at the end of the run.

In the exterior view, all 403 eligible parts took the fully visible bypass, so there was no compaction or readback. Four alpha fallback draws remained. Legacy repeats recorded 56.33 / 54.13 / 60.02 FPS, and GPU repeats recorded 64.06 / 68.78 / 64.09 FPS. Every meshlet was retained, so meshlet rejection cannot account for the difference. High p95 and publication variability require a separate frame-pacing and native Present investigation before this control can establish a speedup. CPU encoding was nearly identical.

**Rollout criteria were unmet.** The target gallery path still regresses, and portability and the full ADR validation set remain open. The feature is available for functional investigation and visual debugging, with performance gains on this Sponza scene still unconfirmed. The engine defaults to `disabled`, and the demo lets users compare modes explicitly. Future work includes reducing per-draw uniform uploads and CPU planning, tightening bounds or spatially reordering triangles with separate correctness checks, then investigating shared Hi-Z or native mesh shaders. The current result covers frustum culling only.

Raw and summary JSON plus stdout and stderr are saved in `Evidence/Meshlets/Implementation-2026-11-03`. The map toggle was tested in the live demo and shows the floor, walls, columns, arches, and ivy across the full scene. Gallery and exterior screenshots are in the same directory.
