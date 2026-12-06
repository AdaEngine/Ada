# Preparing and Introducing Meshlets in AdaEngine

- **Date** 2026-11-02.
- **Updated** 2026-11-03.
- **Status** The P0 baseline, Windows offline builder and sidecar, CPU reference, and native WebGPU frustum v1 are implemented. P3–P4 have a verified native WebGPU implementation. Metal hardware acceptance, P5–P6, and the performance rollout criteria remain open.
- **Design** [ADR-0028](../ArchitectureDecisions/0028-meshlets-and-portable-cluster-culling.md) documents experimental native v1. The extended roadmap remains Proposed.
- **Results** The [meshlets implementation report](../Performance/MeshletsImplementation-2026-11-03.md) records current correctness and A/B results and limitations.
- **Follow-up** [Hierarchical meshlet LOD and shadows](../Performance/MeshletLODAndShadows-2026-11-03.md) expands the original frustum-only plan. Hi-Z, cone culling, browser, and Metal acceptance remain separate.
- **Baseline** Checkout `a7f0ce13` with existing CPU visibility, LOD, and batching and the GPU Hi-Z path from ADR-0020.

The preparation phase will establish whether culling within large models helps, define the asset and GPU contracts, and produce a sequence of small, verifiable changes. V1 handles static opaque singleton draws and preserves current instancing. Hardware mesh shaders and virtualized geometry are future directions.

## 1. Order and decision points

```text
P0 baseline and target scenes
  -> P1 builder/toolchain investigation and sidecar format
  -> P2 CPU asset foundation and reference renderer
  -> P3 geometry override and Metal frustum-only GPU path
  -> P4 native WebGPU parity
  -> P5 shared Hi-Z, optional cone culling, and regression tests
  -> P6 browser acceptance and final A/B measurements
  -> rollout decision and assessment of native mesh shaders
```

P0–P2 deliver CPU preparation, a reference, and a justified GPU contract. P3–P6 deliver an implementation verified on named devices. Performance evidence is a separate rollout requirement.

Native implementation order changed to accommodate the available Windows host. The common geometry override and both backend processor sources were added, with hardware correctness first verified on WebGPU/D3D12. Metal device acceptance remains open. Native v1 uses three batched compute passes with parallel block and draw prefix scans and stable scatter. Fully visible parts keep the original draw and skip compaction. A separate meshlet map shows actual cluster IDs using a diagnostic expanded-vertex cache of up to 512 MiB and a gray fallback.

## 2. P0–P2 preparation

### P0 — Measure the original renderer

- [x] Record the commit and task-owned diff, leaving unrelated checkout changes out of the feature.
- [x] Run the existing `Render3DGPUTests/Benchmarks` baseline in release and record the configuration and results (native WebGPU, with Metal separate).
- [x] Prepare workloads with clear licenses, including a large procedural mesh, an occluder, an all-visible case, repeated instances, small parts, and four imported garden models.
- [x] Add Intel Sponza Base / Base + Ivy with pinned sources, geometry and PBR profiles, fixed routes, native Hi-Z A/B, and a resolution control. [Report](../Performance/MeshletsBenchmarkScene-2026-11-02.md).
- [ ] Confirm a large geometry-bound production model or scene. The RTX 4070 synthetic density and resolution controls were inconclusive.
- [x] Record triangle and part counts, LOD, batch counts, and the distribution of `batchRange.count` after batching.
- [ ] Measure CPU extraction, list preparation, and encoding, plus GPU geometry and prepass times on Metal. Record available frame wall time as such on native WebGPU.
- [x] Audit asset cache and export lookup, import topology conversion, backend buffer usages, and ring reuse. Native WebGPU regression tests passed. Metal and browser lifetime stress checks remain separate.

**Deliverable.** A baseline report with hardware, OS, driver, Swift and Swan versions, scene hashes, resolution, camera path, shaders and postprocessing, warmup, and variance. Record the target workload, memory budget, and A/B thresholds from the ADR. This phase measures the existing renderer.

See the [P0 report](../Performance/MeshletsP0-2026-11-02.md) for M0 implementation and evidence. Six workloads and three controls passed pixel comparisons, instancing was preserved, and 11 regression tests passed. Median throughput was nearly unchanged across 32768–2097152 triangles. The completed harness leaves the geometry bottleneck and P0 performance criteria unconfirmed.

### P1 — Verify the builder and formats

- [x] Pin meshoptimizer 1.3 / `9e1f07b159d3cb777f1c67ed31fc11fd117986f4`, file SHA-256, and MIT license. Build the standalone C++ scan adapter on Windows with clang++ without a GPU.
- [ ] Verify the offline toolchain on macOS and headless Linux.
- [x] Keep the offline C++ dependency outside the runtime and WASM SwiftPM graphs. The native tool lives in `Tools/Meshlets` / `.build-tools`.
- [x] Define the float32/list/fan contract with the production importer. Use the legacy path for strips and explicitly reject unsupported sparse preparation.
- [x] Compare 64/64, 64/96, and 64/126 on utilization, duplicated references, end-to-end preprocessing, and sidecar size. [Evidence](https://github.com/AdaEngine/Ada/tree/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Preparation-2026-11-03).
- [ ] Add bounds tightness measurements and repeat profile comparisons on other production assets.
- [x] Verify the scan profile's exact triangle sequence. The native adapter expands the remap and rejects loss or reordering. Spatial reordering is pending.
- [x] Define little-endian header, part, and cluster records, a checked decoder, a 64-byte GPU descriptor, and 20-byte indirect arguments. Document the runtime geometry fingerprint and source/dependency SHA-256 receipt.
- [x] Preserve winding, seams, duplicates, and degenerates. Verify the 64/96 default and explicit reference scan.
- [x] Verify native fallback for missing, stale, and corrupt sidecars. Keep the sidecar alongside the model URL so scenes need no absolute cache paths.
- [ ] Verify full export packaging, resource lookup, hot reload, and browser delivery.

**Native Windows criteria.** The pinned CPU-only tool processes Sponza and Ivy without a GPU, preserves the exact source sequence, and rejects malformed or stale data. Cross-platform toolchain, export, and performance criteria remain open.

### P2 — Build the CPU reference

- [x] Add optional immutable data to `Mesh.Part`, decoding and validation, and cached source indices and descriptors per generation. Scan order matches source order without index reordering.
- [x] Load sidecars in `ModelAsset3D`. Geometry identity and O(1) buffer/count guards preserve fallback when source buffers are replaced.
- [ ] Complete the native hot reload and export lifecycle and verify source and sidecar generation changes in the full asset workflow.
- [x] Add `disabled/cpuReference/gpu`, decode old scenes as `disabled`, and implement the native GPU processor.
- [x] Add CPU frustum culling, affine AABB transforms, coalesced ranges, counters, and a separate cluster color map.
- [x] Compare native all-visible/frustum pixels and CPU/GPU indices against the original. This check uses existing references with cone culling and Hi-Z off.
- [x] Keep construction of shared geometry outside the render loop and preserve legacy multi-instance draws by evaluating eligibility after batching.

**Preparation criteria.** Confirm topology, bounds, ABI, and actual pixels, calculate memory ceilings, and provide a reproducible reference. P3 can start once correctness is established, independent of CPU reference performance.

## 3. Implementation stages

Each PR includes the closest relevant tests and documentation updates. Aim for roughly 300–600 source and test lines per reviewable change. Split large backend or scan changes around independently verifiable properties while completing the production path.

M0 performance criteria remain open. M1–M5 are implemented within the stated native scope, and M6–M8 have source and native WebGPU implementation, with Metal device acceptance pending. M9–M12 are future work. M13 has initial native checks and A/B data, with rollout acceptance pending.

| Stage | Phase | Work | Depends on | Completion criteria |
| --- | --- | --- | --- | --- |
| M0 | P0 | Baseline scenes and report, eligibility histogram, and memory and submission audit | — | Reproducible baseline and a selected geometry-bound singleton workload |
| M1 | P1 | Standalone pinned meshoptimizer scan adapter, C API, and offline preparation | M0 | Windows CPU generation and provenance implemented, with other host toolchains pending |
| M2 | P1 | Immutable schema, checked decoder and writer, input validation, and bounds | M1 | Triangle coverage, sidecar corruption and version tests, and explicit GPU ABI |
| M3 | P2 | Asset sidecar, cache, and export integration with per-generation GPU upload | M2 | Cold, cached, stale, and reload paths preserve access to source geometry |
| M4 | P2 | Settings, eligibility, CPU reference ranges, and debug view | M3 | Existing scene and instancing behavior is preserved, with CPU and golden equivalence |
| M5 | P3 | Per-item geometry override and instance source selection | M4 | Main pass overrides geometry while shadow, motion, and contact passes use the proper original bindings |
| M6 | P3 | Metal resources and ring, segmented scan and scatter, and indexed arguments | M5 | GPU readback matches CPU, with multi-segment, all/none, capacity, and completion tests |
| M7 | P3 | Metal main-pass integration and frustum-only A/B | M6 | Actual pixels and the first end-to-end performance report |
| M8 | P4 | Native WebGPU WGSL processor, usages, and indirect integration | M7 | Layout and scan parity, actual pixels, and Tint and validation suites |
| M9 | P5 | Shared current-frame prepass and Hi-Z preparation for legacy and meshlet paths | M8 | One prepass and pyramid per view, preserving existing GPU visibility and independent instance bindings |
| M10 | P5 | Optional meshlet Hi-Z, current-depth rules, and disocclusion regressions | M9 | Camera and object motion, occluder removal, odd sizes, and near plane without false rejection |
| M11 | P5 | Optional cone culling with transform and material restrictions | M8 | Matching rigid and positive uniform-scale cases, with verified fallback for reflection, shear, nonuniform scaling, and orthographic cameras |
| M12 | P6 | Browser export, sidecar delivery, and Swan/WASM runtime acceptance | M8, M10 | Working export on specified browser and device, with native results reported separately |
| M13 | P6 | Full regression, A/B, and rollout recommendation | M7–M12 | Correctness, performance, and memory criteria plus tested configurations |

M11 can follow frustum-only parity independently of Hi-Z. Measure its effect separately from initial A/B runs. M12 adds a resource type to the export manifest and requires a delivered sidecar and verified pixels in addition to successful WASM compilation.

The table records the original design dependencies. In implemented v1, production meshlets with `gpuOcclusion == true` use the `legacyOcclusion` fallback. The shared prepass and pyramid and meshlet Hi-Z from M9–M10 remain pending. The partition map bypasses compaction, so GPU visibility requires its own timings.

## 4. Rules that apply across stages

1. Keep builder and GPU loop construction out of the render hot path. Source and derived geometry are immutable within a generation.
2. V1 emits one compacted index segment and one indirect command per eligible singleton coarse draw.
3. Check eligibility **after** existing batching and preserve instanced batches.
4. Retain source buffers. On failure, switch the index buffer and count, arguments, and instance binding together.
5. Hi-Z is optional, uses the current frame, and is shared per view. Frustum-only culling works without a depth prepass.
6. Shadows, motion, contact, collision, navigation, and ray tracing stay independent of the main camera mask.
7. Keep synchronous readback and per-frame allocation out of the ordinary render loop. Diagnostic readback is opt-in and asynchronous.
8. Include geometry generation and device identity in the cache key. GPU completion controls resource reuse and release.
9. Use the existing renderer with a measurable fallback reason for unknown materials or deformations, missing sidecars, resource limits, and unsupported backends.

## 5. Validation matrix

| Level | Check | Evidence |
| --- | --- | --- |
| CPU unit/property tests | Triangle multiset, winding, seams, bounds, invalid inputs, profile limits | Builder preserves geometry and culling bounds are conservative |
| Asset integration | Actual temporary source and sidecar, corrupt or stale `.bin`, LOD mapping, reload, and export lookup | Production loader and cache use the sidecar or fallback as expected |
| ABI | Swift/MSL/WGSL offsets, 20-byte indirect arguments, and typed output index format | CPU and GPU read the same data |
| Backend compute | GPU readback of indices and arguments against CPU, cross-workgroup scans, zero results, and multiple segments | Compaction works on the actual backend |
| GPU pixels | Legacy vs clusters, separate frustum/cone/Hi-Z checks, transforms and cameras | Actual raster path preserves geometry |
| Pass regressions | Independent shadows, motion and contact, temporal effects, MASK/BLEND, skinning, morphing, and instancing | Feature isolation and fallback preserve current behavior |
| Lifecycle and resources | Ring completion, concurrent views, growth, resize, reload, close, and allocation failures or limits | Bindings and resources remain valid and models stay complete |
| Browser | Export bundle, HTTP runtime, and pixels on a specified browser and device | WASM/JS integration and derived asset delivery work |
| Benchmark | Alternating A/B, CPU/frame/GPU timings, memory, and counts | Performance is verified for a specific workload and device |

Use Swift Testing for new root tests. Put GPU cases under `Render3DGPUTests` to serialize access to the process-wide renderer. Record CPU-only tests and actual GPU compute as separate evidence.

## 6. Native v1 preparation and validation commands

The main suites and offline commands already exist. Run the appropriate configuration on the target device and record which backend was actually verified.

```powershell
# CPU preparation; native builder outside SwiftPM/runtime graph.
python script/build_meshlet_tool.py
python script/prepare_meshlets.py path/to/model.gltf --builder native
python -m unittest script/test_prepare_meshlets.py
swift test --filter MeshletGeometryTests
swift test --filter Render3DMeshletSettingsTests

# Real GPU meshlet indices/pixels/import/fallback coverage (enable selected backend).
swift test --filter Render3DGPUTests/Meshlets

# Existing nearest visibility regressions.
swift test --filter MeshVisibilityLOD3DTests
swift test --filter VisibleMesh3DListsEquivalenceTests

# Existing native WebGPU validation, from repository root in bash.
bash script/validate_webgpu.sh
python script/ensure_tint.py --check

# Existing Metal golden frames and performance harness: on a Metal host.
$env:ADAENGINE_GOLDEN_METAL = '1'
swift test --filter Render3DGPUTests
$env:ADAENGINE_PERF = '1'
swift test -c release -Xswiftc -enable-testing --filter Render3DGPUTests/Benchmarks

# Complete owning/regression checks after implementation.
swift test --parallel
git diff --check
```

WebGPU validation requires compatible Swan/Dawn and the Swift 6.3.2 toolchain recommended by `AGENTS.md`. Check the current manifest for package language and concurrency contracts. Browser validation additionally requires a real export and runtime smoke test. If cached modules were compiled with a different toolchain, retry using one task-owned `--scratch-path` and reuse that path for the rest of the task, leaving the shared `.build` intact. Set environment flags in a separate test session or restore them after the run.

## 7. Final report and rollout

Report a platform matrix with exact devices and versions, source/profile hashes, coverage and golden results, CPU/GPU/frame times, persistent and transient peaks, and fallback distribution. Compare baseline legacy, legacy Hi-Z, meshlet frustum-only, and meshlet Hi-Z. Measure cone culling separately. Include all-visible and instanced negative controls.

The proposed thresholds are at least 10% median frame-time improvement on the target workload, at most 3% median and 5% p95 regression on controls, and memory within the agreed P0 budget. Run at least three alternating A/B pairs and require run-to-run variance below the threshold being tested. Triangle-count reduction alone leaves these criteria open.

Keep `disabled` as the default until the criteria are met. Record one rollout decision: recommend opt-in for a verified class of devices, continue investigating a measurable bottleneck, or stop portable rollout and retain the CPU asset foundation. Investigate native mesh shaders against a specific bottleneck, such as index compaction bandwidth, using a separate capability and pipeline specification.

## 8. Preparation completion criteria

- [x] The native P0 baseline is reproducible and includes actual singleton draws, with verified counts and exact pixels.
- [x] The external Sponza scene was verified using the production importer and renderer. The run completed 64800 measured frames and passed 162 exact Hi-Z comparisons.
- [ ] A geometry-bound production workload is confirmed and the P0 performance criteria are met.
- [x] The P1 native Windows builder, profile, and sidecar contract is pinned and runs without a GPU. Other host toolchains remain pending.
- [x] P2 native topology, bounds, source lookup, and reference pixels are verified. Full hot reload and export remain open.
- [ ] Instancing, shader deformation, pass bindings, ring reuse, and export risks have concrete solutions and tests.
- [x] Native GPU frustum stages use completion-protected ownership and checked formats. Metal hardware and browser acceptance remain open.

The P0 foundation and experimental native frustum v1 are implemented, including offline scan and sidecars, CPU and GPU rendering, and a separate meshlet map. The [implementation report](../Performance/MeshletsImplementation-2026-11-03.md) records actual validation and A/B results. Hi-Z and cone culling, Metal hardware, browser and export, the full lifecycle, and performance rollout remain open. The default is still `disabled`.
