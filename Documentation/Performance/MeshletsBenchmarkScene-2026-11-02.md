# External Benchmark Scene for Rendering and Meshlets

- Selection date was 2026-11-02.
- **Intel Sponza 2022** provides two workload levels, Base and Base + Ivy.
- Both archives are pinned by SHA256. The native importer, camera poses, and Hi-Z pixel equivalence were verified, and the baseline was recorded. A geometry bottleneck remains to be demonstrated.
- The machine-readable descriptor is [intel-sponza.json](../../Tools/3DAssets/BenchmarkScenes/intel-sponza.json).
- Related work includes the [P0 baseline](MeshletsP0-2026-11-02.md) and [ADR-0028](../ArchitectureDecisions/0028-meshlets-and-portable-cluster-culling.md).

## Scene selection

[Intel GPU Research Samples](https://www.intel.com/content/www/us/en/developer/topic-technology/graphics-research/samples.html) publishes Sponza in glTF and an Ivy add-on with fully modeled plants. Base supplies architecture, corridors, and occlusion. Ivy adds large opaque draws for testing culling within a part. The scene serves as the external P0 baseline, with the geometry bottleneck still to be demonstrated.

The figures use accessors, mesh primitives, and node references from the **glTF files inside the official archives**. Original material boundaries and mesh instances are preserved.

| Metric | Base | Ivy add-on | Combined |
| --- | ---: | ---: | ---: |
| Triangles, counting mesh nodes | 3747018 | 5065558 | 8812576 |
| Meshes | 115 | 2 | 117 |
| Primitives / parts | 405 | 2 | 407 |
| Largest part, triangles | 84602 | 4905636 | 4905636 |
| Materials | 27 OPAQUE, 1 BLEND | 2 OPAQUE | 29 OPAQUE, 1 BLEND |
| Geometry buffer | 139973456 bytes | 269978952 bytes | 409952408 bytes |

Base has 83 opaque parts with at least 10000 triangles and one mesh node per mesh. Both Ivy parts are opaque and exceed 100000 triangles. The heavier workload tests both many separate parts and very large geometry in a single draw.

The geometry profile excludes 8140 BLEND triangles from Base, leaving 3738878 triangles across 401 parts and 112 meshes. With Ivy it has 8804436 triangles across 403 parts. Three BLEND-only mesh records are removed and `node.mesh` references renumbered, while nodes and transforms are preserved. The PBR profile retains all original primitives, including BLEND.

## Sources and format

| Asset | Official download | glTF entry |
| --- | --- | --- |
| Base | [main_sponza.zip](https://cdrdv2.intel.com/v1/dl/getContent/830833), 3987608266 bytes | `main_sponza/NewSponza_Main_glTF_003.gltf` |
| Ivy | [pkg_b_ivy1.zip](https://cdrdv2.intel.com/v1/dl/getContent/726656), 1383921436 bytes | `pkg_b_ivy/NewSponza_IvyGrowth_glTF.gltf` |

Both archives were downloaded in full to an external cache. The descriptor pins the SHA256 hashes of the archives, glTF entries, and geometry buffers. Extraction verifies ZIP CRCs. The receipt records the size and SHA256 of each source file and the generated geometry profile. Original glTF files, buffers, PNGs, and credits are retained verbatim.

All primitives use glTF mode 4 (triangle list) and have no required extensions. Base contains 72 PNG images and optional `KHR_lights_punctual`. Ivy declares no extensions. The selected glTF files require no Draco, meshopt compression, KTX2, or DDS.

The current `NativeGLTFLoader` skips the optional `KHR_lights_punctual` extension with a warning. The benchmark supplies fixed lights. The Windows baseline below verified native import and runtime pixels. PBR requires the exporter rounding correction described below.

Both archives include `credits_license.txt`, containing CC-BY-4.0 and a separate introductory usage notice. Preserve each full file and author credits with the separately downloaded assets, which retain their original licenses. Large third-party binaries and textures stay outside Git.

## Why this profile suits meshlet testing

The flat P0 grid did not show a geometry bottleneck on the RTX 4070. Here, corridors overlooking the atrium, paths behind columns, and different floors vary how much spatial geometry is visible. Static opaque Ivy also fits v1's scope with no skinning, morphs, or alpha-masked foliage.

Record CPU preparation and encoding, GPU geometry and prepass times, and frame throughput, then run separate resolution and geometry/opaque controls. CPU draw submission and fragment shading may still dominate even at high triangle counts.

Compacted indices for one Ivy part can take up to **56.14 MiB per slot**, or around **168.42 MiB for a three-slot ring**. This exceeds the initial P0 budget of 32 MiB per view. The GPU stage needs a justified desktop memory budget or another emission strategy. Verify that the heavy part takes the new path before counting Ivy as supported. This stage keeps the existing budget.

## Comparison protocol

1. **Dataset.** Run Base and Base + Ivy as separate presets. Preserve source transforms, vertex and triangle order, material boundaries, and instances. Keep the source meshes separate at full detail.
2. **Cameras.** Use the atrium, lower corridor, and upper gallery. [Versioned routes](../../Tools/3DAssets/BenchmarkScenes/intel-sponza-routes.json) define source camera keyframes, linear position / shortest-arc nlerp, 600 samples, a 60° FOV, near 0.05, and far 200. A local Y rotation of π converts glTF camera −Z to AdaEngine +Z. Movement follows the sample index. Route names identify areas of the scene, and these rendering routes run without character collision.
3. **Geometry profile.** Use the opaque subset, a fixed simple material and lighting, and no screen-space effects. Explicitly exclude one Base BLEND material and report it in the counters. Apply the profile during benchmark setup and keep source mesh files intact.
4. **PBR profile.** Use original materials and 4096×4096 PNGs, fixed lighting and shadows, and the same resolution. A separate `benchmark-pbr.gltf` corrects one export rounding error at `materials/12/emissiveFactor/2` for `light_bulb`, from `1.00000012 → 1`. The [glTF schema](https://raw.githubusercontent.com/KhronosGroup/glTF/main/specification/2.0/schema/material.schema.json) restricts emissiveFactor to [0, 1], and the strict importer rejects the source with `invalidMaterial(12)`. All other values, part boundaries, buffers, textures, and transforms are preserved. The descriptor and receipt pin the correction, and production validation stays strict. SSAO/SSR are off. PBR uses three directional shadow cascades, and geometry omits shadows. Keep postprocessing settings equal across A/B and turn off anti-aliasing.
5. **Modes.** Compare existing CPU visibility and GPU Hi-Z. Add meshlet frustum culling and meshlet Hi-Z once implemented.
6. **Metrics.** Record a per-view batch-size histogram, eligibility and fallback reasons, candidate and submitted triangles, peak memory, CPU extraction/list/encode times, GPU pass times where available, and frame throughput. Measuring GPU time on Windows requires external GPU profiling or separate timestamp instrumentation.
7. **Correctness.** Capture baselines for fixed poses, independent shadows, Hi-Z off/on, and camera motion behind columns. Require equivalent content and image quality before comparing performance. Keep new golden GPU cases under `Render3DGPUTests`.
8. **A/B.** Run at least three alternating pairs after warming shaders and assets, using identical profiles and preserving raw samples. Exclude asset loading and decoding, route construction, readback, and debug overlays from steady-state timing.

## Other scenes considered

- [Amazon Lumberyard Bistro / ORCA](https://developer.nvidia.com/orca/amazon-lumberyard-bistro) is a useful second scene for independent exterior and interior results. The official source lists CC-BY-4.0 and FBX/Falcor. The inspected [NVIDIA RTXDI glTF version](https://github.com/NVIDIA-RTX/RTXDI-Assets/tree/main/bistro) uses `KHR_materials_pbrSpecularGlossiness`, `KHR_materials_transmission`, and `MSFT_texture_dds`, which the current native importer lacks. A comparable PBR benchmark requires verified material and texture conversion.
- The Khronos Sample Assets `Sponza` is a different variant whose [LICENSE.md](https://github.com/KhronosGroup/glTF-Sample-Assets/blob/main/Models/Sponza/LICENSE.md) lists the Cryengine Limited License Agreement for model files. The selected dataset uses the Intel variant.

## Reproduction

`script/fetch_benchmark_scene.py` downloads the two pinned archives with resume support, verifies lengths and SHA256 hashes, and extracts only glTF dependencies and full notices. Source and derived profiles live in an external cache. `receipt.json` receives `status: complete` only after both archives are prepared successfully. Archives total about 5.37 GB, with additional disk space needed for resume chunks and extracted files.

```powershell
python script/fetch_benchmark_scene.py
python script/fetch_benchmark_scene.py --verify
python -m unittest discover -s script -p test_fetch_benchmark_scene.py
python script/webgpu_validation_package.py .build-codex/meshlets-p0/validation-package

# Native WebGPU; use the pinned Tint from Tools/Tint.
$env:ADAENGINE_WEB_EXPORT = '1'
$env:ADAENGINE_GOLDEN_WEBGPU = '1'
$env:TINT_EXECUTABLE = 'D:/Development/AdaEngine/.build-tools/tint/bin/x86_64-windows/tint.exe'
$env:ADAENGINE_SHADER_SOURCE_ROOT = 'D:/Development/AdaEngine'
$env:ADAENGINE_SPONZA_BASELINE = '1'
$env:ADAENGINE_SPONZA_ASSETS = 'D:/Development/AdaEngine/.build-codex/benchmark-assets/intel-sponza/assets'
$env:ADAENGINE_SPONZA_ROUTES = 'D:/Development/AdaEngine/Tools/3DAssets/BenchmarkScenes/intel-sponza-routes.json'
$env:ADAENGINE_SPONZA_OUTPUT = 'D:/Development/AdaEngine/.build-codex/sponza-baseline'
swift test --package-path .build-codex/meshlets-p0/validation-package --scratch-path .build-codex/meshlets-p0 -c release -Xswiftc -enable-testing --no-parallel --filter Render3DGPUTests/SponzaBenchmark
python script/summarize_sponza_baseline.py .build-codex/sponza-baseline/sponza-baseline.json
```

Replace the example paths with paths for your checkout. On Metal, use `ADAENGINE_GOLDEN_METAL=1` in place of the WebGPU selector. Defaults are both presets, both quality profiles, three routes, 1280×720, 60 warmup + 600 measured frames, and three alternating Hi-Z off/on pairs. Environment overrides use the `ADAENGINE_SPONZA_` prefix and include `PRESET` (`sponza-base` / `sponza-ivy` / `all`), `QUALITY` (`geometry` / `pbr` / `all`), `ROUTE` (route ID / `all`), `WIDTH`, `HEIGHT`, `FRAMES`, `WARMUP`, and `ROUNDS`. Use separate output directories for different controls.

All GPU suites remain nested under serialized `Render3DGPUTests`. The opt-in benchmark leaves the regular rendering path intact and requires local copies of external assets, with no network download during the test. Each pair compares exact pixels at three fixed poses and checks that images contain scene content. PNG readback and import are excluded from throughput timing. The summary rejects incomplete and duplicate A/B rounds. Raw JSON is saved after every completed pair. Interrupted runs produce partial reports.

The geometry profile preserves two-sided rendering for source opaque materials, including Ivy. `singletonTriangles` counts geometry candidates, with full meshlet eligibility checked separately. Keep cone culling disabled for double-sided materials.

Lighting is fixed to a directional light with intensity 3 and Euler rotation [-0.4, 0.5, 0]. Imported lights, skybox, and IBL are off. PBR uses +3 EV to show the shaded interior, and geometry uses 0 EV. Auto exposure is off and the tone mapper is ACES. Exposure is held constant across Hi-Z off/on. All source textures retain their resolution. The 75 unique RGBA8 textures with mip chains total an estimated 6.25 GiB of texture data. The benchmark did not measure peak process memory or VRAM.

## Native baseline results

Windows 11 Pro 10.0.26300, Ryzen 9 7900X, RTX 4070, driver 610.88 / 32.0.16.1088, Swift 6.3.1, and native WebGPU / Dawn D3D12. Swan was `790df787281e9cf1c2358a11bb42b2ec2df01029` and Dawn was 148.0.7778.97. The release build used `-enable-testing` and a task-local Dawn bundle from the existing pinned cache, leaving shared `.build` intact. Builds and downloads were idle during the final measurements. Shared desktop activity was uncontrolled.

Two completed runs included 72 measurements at 1280×720 and 36 geometry controls at 640×360, for **64800 measured frames** and three alternating pairs per case. All **162 exact pixel comparisons** for Hi-Z off/on passed. Each reference frame and the last measured frame confirm that the actual camera matrix matches the requested pose in the same frame. The harness publishes the root camera's world matrix before preUpdate to avoid the latency of regular postUpdate propagation. The report records `cameraPoseProtocol: same-frame-root-world-pose-v1`.

[Raw 720p](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/native-720p.json), [full CPU and census summary](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/native-720p.md), [raw 360p](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/geometry-360p.json), [360p summary](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/geometry-360p.md), [provenance and hashes](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/manifest.json).

The table reports median throughput in ms/frame across all three rounds, including queue drain. Native WebGPU uses 90-submission windows with queue completion. Throughput excludes import, warmup, readback, geometry digest, and separate CPU diagnostics.

| Preset | Profile | Route | 720p Hi-Z off | 720p Hi-Z on | 360p Hi-Z off |
| --- | --- | --- | ---: | ---: | ---: |
| Base | geometry | atrium | 2.129 | 2.541 | 1.988 |
| Base | geometry | ground-floor-corridor | 2.399 | 3.012 | 2.524 |
| Base | geometry | upper-gallery | 2.341 | 2.640 | 2.551 |
| Base | PBR + shadows | atrium | 6.319 | 6.907 | — |
| Base | PBR + shadows | ground-floor-corridor | 7.455 | 8.169 | — |
| Base | PBR + shadows | upper-gallery | 7.673 | 8.203 | — |
| Base + Ivy | geometry | atrium | 2.110 | 2.889 | 2.243 |
| Base + Ivy | geometry | ground-floor-corridor | 2.737 | 2.869 | 2.447 |
| Base + Ivy | geometry | upper-gallery | 2.646 | 3.132 | 2.424 |
| Base + Ivy | PBR + shadows | atrium | 6.452 | 7.326 | — |
| Base + Ivy | PBR + shadows | ground-floor-corridor | 7.554 | 8.381 | — |
| Base + Ivy | PBR + shadows | upper-gallery | 7.510 | 8.267 | — |

At the final poses, Base geometry has 1.65–3.01 million triangles and 168–309 batches. With Ivy it has 6.72–8.08 million triangles and 170–311 batches. Every batch contains one instance, confirming that the large geometry reaches the renderer as separate draws. This indicates potential meshlet coverage, with materials and deformation still subject to eligibility checks.

Reducing pixel count by a factor of four produced no consistent geometry-profile speedup. Adding 5.07 million Ivy triangles also failed to produce a comparable increase in time. Hi-Z improved none of the 720p profiles in this capture. Variability and shared desktop activity make small differences inconclusive. **A geometry bottleneck remains unconfirmed.** The run collected 0 GPU pass timestamp samples. CPU app-update wall time measures a different interval. PBR enables original materials and shadows together, so both can contribute to the difference from geometry.

The potential compacted index output for the visible Ivy scene is 76.87–92.42 MiB per slot, or about 230.62–277.27 MiB for a three-slot ring, excluding scratch and static meshlets. This exceeds the original 32 MiB per-view ADR budget. This stage allocated none of that output and did not measure resident peak VRAM or process memory.

The focused release product built, both final Sponza runs passed, and 11 visibility, indirect, camera motion, resize, frame reuse, and metrics regression tests passed (the opt-in `prepareCost` test was skipped). Seven loader checks, three summary checks, and Tint hash and reader/writer smoke checks passed. Offline validation confirmed SHA256 hashes for both archives and all 85 prepared files. Production shader and backend sources were unchanged. [Regression log](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/regression.log), [asset verification](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/asset-verification.log), [receipt](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Sponza-2026-11-02/assets-receipt.json).

This Windows run left Metal, the browser runtime, the full root test matrix, the full native validation script, exclusive CPU encode time, and GPU timestamps unverified.

**Decision.** The scene is available as a reproducible external baseline. P0 performance criteria remain unmet. The next performance stage needs GPU timestamps or a profile on the target backend and a validated memory strategy before GPU meshlet rollout. CPU builder and schema work can proceed independently. This stage delivered the baseline and its harness.
