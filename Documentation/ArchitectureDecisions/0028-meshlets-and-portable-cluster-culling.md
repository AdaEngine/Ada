# ADR-0028 — Meshlets and Portable Cluster Culling

- **Status** Experimental native frustum v1 is implemented. Wider rollout remains Proposed.
- **Date:** 2026-11-02.
- **Updated** 2026-11-03.
- **Implementation** The CPU asset and reference paths and native WebGPU frustum path are implemented. Metal source was added and awaits device validation.
- **Analysis baseline** Checkout `a7f0ce13`, with local user changes preserved.
- See the [meshlet preparation and implementation plan](../Plans/2026-11-02-MeshletsPreparation.md).
- **P0 preparation** The [native baseline and audit](../Performance/MeshletsP0-2026-11-02.md) are complete. A geometry bottleneck remains to be demonstrated.
- **Native v1** The [implementation, validation, and A/B report](../Performance/MeshletsImplementation-2026-11-03.md) records the measurements and verification scope.
- **LOD extension** [Adaptive simplified parents and shadow quality](../Performance/MeshletLODAndShadows-2026-11-03.md) uses a separate opt-in hierarchy sidecar. Streaming and mesh shaders remain future work. The rest of this ADR records frustum v1 and its original roadmap.
- Related decisions are [ADR-0020](0020-gpu-visibility-and-animation-lod.md) and [ADR-0027](0027-3d-rendering-pipeline-gap-roadmap.md).

## 1. Proposed decision

Partition `Mesh.Part` geometry into small groups of triangles called meshlets and test visibility of those groups inside the selected mesh LOD. Build v1 on conventional vertex and fragment shaders, compute, and indexed indirect draws for Metal and WebGPU. Reserve hardware mesh shaders for a separate extension.

The initial target is large static opaque models that are partially in frame or occluded by other geometry. Preserve existing instancing for repeated objects. A performance gain requires the savings in the main pass to exceed the cost of visibility tests, index copying, and extra passes.

Stage 7 of ADR-0027 deferred meshlets and mesh shaders. The experiment adds opt-in static geometry support to the verified native WebGPU path. Mesh shaders, Metal and browser acceptance, and general performance gains remain open.

### Implementation status on 2026-11-03

- Optional immutable `MeshletGeometry` on `Mesh.Part` provides CPU validation, cached aggregate bounds, and generation identity. Missing data or replacement of the original buffer or count retains the legacy draw.
- The standalone C++ adapter `Tools/Meshlets/MeshletScan.cpp` uses `meshopt_buildMeshletsScan` from meshoptimizer 1.3, commit `9e1f07b159d3cb777f1c67ed31fc11fd117986f4`, with pinned SHA-256 and the MIT license. The builder stays outside the SwiftPM, runtime, and WASM graphs.
- `.gltf.meshlets` and `.glb.meshlets` store contiguous ranges of the original triangle sequence at full detail. The importer validates digests and bounds. See the [format and tool](../../Tools/Meshlets/README.md) and [receipts and profiles](https://github.com/AdaEngine/Ada/tree/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Preparation-2026-11-03).
- The modes are `disabled`, `cpuReference`, and `gpu`. Coarse visibility, LOD, and batching precede eligibility. Native GPU uses three batched compute passes for classification and local prefix scans, per-draw block-sum scans, and scatter with indexed indirect output. A fully visible part uses cached aggregate bounds and the original draw without compaction.
- `DebugView3D.meshlets` displays stable colors for actual meshlet IDs. The partition map skips visibility compute, limits the expanded vertex cache to 512 MiB, and uses gray for unsupported surfaces or surfaces exceeding the budget.
- Shadow, motion, contact, and fallback paths retain original buffers and mappings. **Meshlet Hi-Z, cone culling, spatial reordering, browser delivery, and Metal hardware acceptance remain open.** Production meshlets fall back to the legacy path if legacy GPU occlusion is enabled. Shared meshlet Hi-Z is pending.

The remaining sections record the target design. Shared Hi-Z, cone and sphere support, expanded export, and platform acceptance describe future work unless listed as implemented above.

## 2. Existing AdaEngine integration points

| Integration point | Verified behavior | Design implication |
| --- | --- | --- |
| [`Mesh.swift`](../../Sources/AdaRender/Mesh/Mesh.swift) | `Mesh.Model` contains `Mesh.Part`, which holds material index, topology, descriptor, vertex and index buffers, and optional morph targets | Clusters belong to one part and preserve material boundaries |
| [`MeshDescriptor.swift`](../../Sources/AdaRender/Mesh/MeshDescriptor.swift) | CPU positions and `indicies: [UInt32]` are available, with multiple topologies supported | The builder accepts a validated triangle list. Other topologies stay on the original path. |
| [`ModelAsset3D.swift`](../../Sources/AdaScene/3D/ModelAsset3D.swift) | glTF primitives become descriptors. Fans are expanded into lists and strips stay as strips. | Match the sidecar to the transformed geometry. V1 accepts triangle lists, and strips use fallback. |
| [`VisibleMesh3DLists.swift`](../../Sources/AdaCorePipelines/CorePipelines/VisibleMesh3DLists.swift) | CPU frustum and distance culling, mesh LOD, instance packing, and batching produce per-view and per-pass lists | Coarse culling and LOD precede meshlet culling |
| [`GPUVisibility3D.swift`](../../Sources/AdaCorePipelines/CorePipelines/GPUVisibility3D.swift) | The existing opaque and mask depth prepass precedes GPU Hi-Z and instance compaction | Reuse conservative visibility rules. Frustum-only meshlets work without Hi-Z. |
| [`GPUVisibility.swift`](../../Sources/AdaRender/Misc/GPUVisibility.swift) | Backend-neutral processor and `IndexedIndirectArguments` with five 32-bit fields | Extend the existing indirect contract and reuse the arguments format |
| [`RenderBackend.swift`](../../Sources/AdaRender/Backends/RenderBackend.swift) | `RenderDevice.createGPUVisibilityProcessor()` is optional, and `CommandBuffer` currently lacks a public compute encoder | Provide a narrow, optional processor for meshlets |
| [`Model3DPlugin.swift`](../../Sources/AdaScene/3D/Model3DPlugin.swift) | `Model3DDrawPass` selects buffers. Motion and contact bypass the existing indirect path. | Select geometry explicitly for each pass |
| [`WGPURenderCommandEncoder.swift`](https://github.com/AdaEngine/Ada/blob/e2a0b8dc5b5dc7f5b4aae4cef5e91978d8e6cdf1/Sources/AdaRender/Backends/WebGPU/Misc/WGPURenderCommandEncoder.swift) | Native indirect draw has a separate WASM JavaScript bridge | Test exported browser projects separately |
| [`Render3DPerformanceBenchmarkTests.swift`](../../Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift) | The benchmark harness exposes GPU pass timestamps on Metal and wall time on current WebGPU | Report GPU, CPU, and frame timings separately |

Runtime is implemented through `MeshletGeometry`/`MeshletSidecar`, `Meshlet3D`, `MeshletMap3D`, and backend processors. The sidecar is a separate validated derived resource outside `Mesh` asset coding.

## 3. V1 scope

**In scope.** Offline preparation for imported triangle-list models, immutable meshlet data, a CPU reference, GPU frustum culling and compacted indices for singleton batches, Metal and native WebGPU, safe fallback, diagnostics, and A/B measurements. Hi-Z and cone culling follow the frustum-only path in separate verifiable changes. Browser support has its own acceptance stage before enablement.

**Existing renderer.** Multi-instance batches, BLEND and MASK, skinning, morphing, Shader Graph, vertex displacement, unknown vertex deformations, and dynamic geometry use the current renderer. V1 supports standard opaque PBR that preserves coverage inside the original triangles. Parallax depth and other depth changes need separate validation and remain excluded. Evaluate eligibility per draw.

**Later work.** Native Metal mesh and object shaders, expanded instancing, independent shadow meshlet culling, conservative animated bounds, procedural runtime builders, compression, cluster hierarchies, automatic LOD simplification, streaming, and virtualized geometry. Flat meshlet partitioning organizes rendering geometry while collision, navigation, and ray tracing keep their original meshes.

## 4. Ownership and dependencies

| Module | Responsibility |
| --- | --- |
| `AdaRender` | CPU schema and validation, optional `Mesh.Part` data, GPU layout, processor protocol, and backend implementations |
| `AdaCorePipelines` | Settings, eligibility after coarse visibility, LOD, and batching, per-view and pass state, orchestration, and counters |
| `AdaScene` | Sidecar association during `ModelAsset3D` loading, passing optional meshlet data, and selecting original or compacted geometry in `Model3DDrawPass` |
| `AdaAssets` | Reuse existing asset paths, cache, and resource lookup while keeping renderer clusters separate from glTF |
| `Tools/Meshlets` and `script/prepare_meshlets.py` | Standalone native adapter and sidecar generation outside the SwiftPM and runtime graphs |
| Native build tool / Editor | Run preprocessing and deliver sidecars with asset bundles, keeping the offline builder independent of `AdaScene` |

The offline tool builds separately from SwiftPM and needs no GPU device. Python preparation reproduces the importer's float32 and fan-to-list rules. Strips remain on fallback, and sparse accessors are rejected explicitly. Any expanded normalization needs equivalence tests.

## 5. Asset preparation

### 5.1. Builder

The adapter uses the meshoptimizer 1.3 C API with pinned commit and file hashes and the MIT license. `script/build_meshlet_tool.py` builds the standalone tool in `.build-tools` independently of existing third-party targets. Windows clang++ was verified. macOS and Linux remain pending. The runtime has no direct Swift C++ dependency.

The current profile uses **64 vertices / 96 triangles**. The [preparation evidence](https://github.com/AdaEngine/Ada/blob/6f6398b27922d1c3f532c83f41f3cf1a9397d9cd/Evidence/Meshlets/Preparation-2026-11-03/profile-comparison.json) compares 64/64, 64/96, and 64/126 on utilization, duplicated references, and size. This experiment used PT LOD assets. Bounds tightness, renderer A/B, and hardware tuning require separate measurements. [meshoptimizer mesh shading](https://meshoptimizer.org/#mesh-shading)

The baseline profile uses sequential `meshopt_buildMeshletsScan` and preserves primitive order. Each cluster covers a contiguous portion of the source triangle list. Coplanar equal-depth surfaces can change depth-test winners after a reorder, even with opaque materials. Spatial `meshopt_buildMeshlets` is a separate profile available only with an explicit `allowPrimitiveReordering` import option in the digest and profile, starting at `coneWeight = 0`. It may tighten bounds and requires separate all-visible pixel comparisons and asset pipeline agreement on order changes.

Process geometry in the following order.

1. Obtain the normalized triangle list, vertex order, and part identity used by the runtime importer.
2. Check topology, index count divisibility by three, ranges, finite positions, sizes, and overflow.
3. Partition each part and existing LOD independently. Preserve vertices on either side of UV, normal, and tangent seams.
4. Retain every oriented source triangle occurrence exactly once, including duplicates and degenerates. Skip degenerates for cone fitting and disable cone culling when no usable normals remain. If the builder discards degenerates, retain them in bounds-only clusters or reject the sidecar.
5. For the baseline profile, check the exact triangle sequence after flattening clusters. For the reorder profile, check the multiset and explicit import permission. Compute conservative bounds, trim temporary arrays, and serialize the schema and hash.

For a pinned version and profile, identical normalized input produces deterministic output. Verify byte equality separately across CPUs and toolchains. Cache keys include builder and schema versions, and correctness rests on triangle coverage and bounds.

### 5.2. CPU schema and sidecar

The implemented `MeshletGeometry` is an immutable `Sendable` value with cluster ranges and local AABBs, a cached aggregate AABB, a generation UUID, and unmodified global `UInt32` indices shared with copy-on-write. `Mesh.Part.meshlets` is optional and defaults to `nil`, preserving existing initializers and geometry. The native builder validates the local remap and triangle stream, which the runtime sidecar omits.

The current descriptor has offsets, counts, and a local AABB. Spheres and cones are future data. Clusters inherit their part's material and vertex layout. The native adapter reconstructs each local index and rejects any missing or reordered source triangles, including degenerates. Only valid output is written as a sidecar.

The `<asset-name>.meshlets` sidecar has a 24-byte `ADAMSHL1` header with schema, profile, and count, followed by 28-byte part and 32-byte cluster records. Fields are little-endian. Check ranges, integer conversions, and decoded size before allocating memory. The limits are 64 MiB and 65,536 part records. The disk layout uses explicit fields independent of Swift struct layout and `MemoryLayout<Vector3>`. An adjacent JSON receipt records builder provenance and source and dependency SHA-256 hashes. The geometry fingerprint is in the part record.

The runtime uses FNV-1a 64 over float32 positions and normalized UInt32 indices and counts as a cache fingerprint. The receipt separately records SHA-256 for glTF/GLB and external buffers. Runtime validation checks bounds and coverage of the entire current source sequence. Eligibility checks material and deformation. Data identity includes the geometry fingerprint.

In native v1, `ModelAsset3D` loads the sidecar next to the source model URL. Scenes need no absolute cache path. Missing, stale, corrupt, or unsupported sidecars produce a diagnostic and preserve the source mesh. The C++ builder runs offline only. Native lookup was verified with temporary glTF files. Broader hot reload, export, and browser delivery remain separate.

Procedural `Mesh.generate` uses meshlets only when prepared data is explicitly supplied. Keep construction out of the first draw and the render loop.

## 6. GPU representation and memory

CPU, disk, and GPU layouts have separate contracts. The 64-byte GPU descriptor contains a `uint4` range, `float4` AABB minimum, `float4` AABB maximum, and a reserved `uint4`. Verify CPU/GPU ABI separately from the disk format. Sphere and cone data would use separate buffers, preserving the v1 stride.

In the implemented scan profile, cluster order follows the original triangle order, so disk storage avoids reordered or duplicate CPU indices. The backend uploads storage-readable source indices and descriptors once per generation. Original buffers remain available for fallback and other passes. A separate reordered stream is only needed for a future spatial profile.

Allocate a resource ring per active view sized by `maxFramesInFlight`. It holds meshlet visibility flags, prefix offsets, a compacted index buffer, indirect arguments, and optional diagnostic counters. Static geometry buffers are shared across views and instances. Visibility and output belong to their individual cameras.

The upper bound on compacted output for selected draws is `sum(sourceIndexCount) * 4` bytes, plus scan scratch, descriptor and input buffers, and arguments. Use checked arithmetic before encoding. The ring multiplies transient memory by the number of in-flight slots, and additional views count toward the same device budget.

Enforce engine settings and the real device's `maxBufferSize`, storage binding limits, and dispatch limits together. Set the initial budget using P0/P1 results. The existing WebGPU processor's 128 MiB limit applies alongside device limits. If bounds or budget are exceeded, use the complete original draw **before** starting compute.

On Metal, wrap output in a backend-native `IndexBuffer`. WebGPU needs `STORAGE | INDEX` for indices and `STORAGE | INDIRECT` for arguments, plus required transfer usages only. The common `createIndexBuffer` lacks guaranteed compute-write usage, so the processor allocates these buffers. Keep raw native handles inside the backend and out of `AdaCorePipelines`.

## 7. Execution contract

### 7.1. Modes

Add the proposed `MeshVisibilitySettings3D.meshlets` field.

| Mode | Behavior |
| --- | --- |
| `disabled` | Existing renderer and the default for v1 and older scenes |
| `cpuReference` | Implemented CPU frustum reference with coalesced indexed ranges for diagnostics |
| `gpu` | GPU processor for eligible draws and the regular path for other draws |

Native v1 leaves cone and meshlet Hi-Z settings for later. Legacy Hi-Z is independent of `gpu`, and explicitly enabling it currently selects the legacy fallback. Older scenes decode as `disabled`. An `auto` mode requires a measured selection rule.

### 7.2. CPU reference

The CPU reference selects eligible singletons (`batchRange.count == 1`) after coarse culling, LOD, and batching, tests local AABBs against the frustum, and merges adjacent visible source ranges. It uses no cone culling. A fallback threshold for high range counts needs benchmark evidence and is still pending. The reference serves diagnostics.

The CPU reference provides an oracle for topology, bounds, frustum tests, and GPU compaction. Hi-Z needs a CPU model of the same depth pyramid for an equivalent reference. Expect more draw calls in the diagnostic CPU path.

### 7.3. Portable GPU path

V1 handles **singleton batches after existing batching**. Preserve multi-instance batches and continue to use their existing geometry and GPUVisibilityProcessor.

Each eligible part gets one reserved output segment and one indirect draw regardless of meshlet count.

1. The first batched compute pass classifies meshlets against the frustum and runs a workgroup-local prefix scan. Cone and Hi-Z are pending.
2. The second batched pass scans block sums for each draw and calculates the final `indexCount`. It preserves deterministic meshlet ID order without unordered atomic appends.
3. The third batched pass scatters global indices into the bounded segment using local and block offsets. The number of passes stays constant as singleton draw count grows.
4. Finalization writes `IndexedIndirectArguments(indexCount: total, instanceCount: 1, firstIndex: segmentStart, baseVertex: 0, firstInstance: 0)`. Fully invisible parts get `indexCount = 0`. Arguments are rewritten every frame.
5. The main raster pass uses the original vertex buffers and material shaders with the new index buffer. Instance data refers to the original singleton through the slot 3 offset, which optional instance compaction must preserve.

The CPU knows command count from the number of selected coarse draws. V1 requires no GPU-to-CPU draw-count readback, multi-draw or count extensions, vertex pulling, or bindless materials. The source index count bounds capacity, keeping valid scan and scatter writes within the reserved segment.

The processor returns a typed index buffer, arguments, per-item offsets, and encode status. Store geometry overrides per view, pass, and frame with `Mesh.Part` left immutable. If the result is absent, use the original draw. If indirect encoding is unsupported, restore the original index buffer, index count, and instance binding as a unit.

WebGPU requires `firstInstance = 0` without `indirect-first-instance`, so use zero regardless of feature availability. End the compute pass before raster reads the output, with correct buffer usages and transitions. [WebGPU drawIndexedIndirect](https://www.w3.org/TR/webgpu/#dom-gpurendercommandsmixin-drawindexedindirect)

### 7.4. Integration with existing GPU visibility

**Current native v1.** With `gpuOcclusion == true`, production meshlets select the `legacyOcclusion` fallback. The partition map operates independently of visibility. The following P5 design covers the planned shared pyramid and meshlet Hi-Z.

With `gpuOcclusion == false`, meshlets use frustum and cone culling without a depth prepass. With `gpuOcclusion == true`, split items into disjoint subsets for eligible singleton meshlet draws and remaining legacy draws. Keep shared `Active3DInstanceBuffers.instances` compatible with the original singleton offsets.

Retain the input instance buffer for the meshlet subset and give legacy compaction a separate binding or selection. First, geometry overrides need to select the instance source per item. Share one current-frame occluder prepass and one pyramid per view when needed. Extracting shared Hi-Z preparation from the existing processors requires a separate change with ADR-0020 regression tests.

```mermaid
flowchart TD
    A[ExtractedMesh3DSources] --> B[Coarse frustum/distance culling and mesh LOD]
    B --> C[Existing batching]
    C --> D[Select geometry path per item]
    C --> P[Optional current-frame occluder prepass and shared Hi-Z]
    D --> E[Legacy geometry and instance visibility]
    D --> F[Eligible singleton meshlet visibility]
    P --> E
    P --> F
    F --> G[Scan, scatter, and indexed indirect arguments]
    E --> H[Main PBR pass]
    G --> H
```

## 8. Conservative visibility

- **Frustum.** Transform the affine AABB using the absolute linear matrix, as in `MeshVisibility3DMath.transformed`, including nonuniform scale and shear. Reject sidecars with NaN, Inf, or invalid geometry. Disable meshlet rejection for untrustworthy instance transforms. Image correctness still requires a valid transform.
- **Sphere.** If needed, use a proven upper bound on the linear transform's stretch for the world-space radius. Maximum basis-vector length can underestimate stretch under shear. V1 frustum and planned Hi-Z use AABBs.
- **Cone.** Disabled in v1. A future stage uses meshoptimizer's documented bounds and cone convention, including apex and angular extent. Initially allow only single-sided standard materials, positive determinant, and rigid or positive uniform-scale transforms. Use frustum only for reflected, nonuniform, sheared, and singular transforms and degenerate cones. Orthographic projection needs its own view direction logic and tests before enabling cone culling.
- **Force visible.** Preserve the existing meaning by using the regular path for the complete item with visibility rejection disabled.
- **Hi-Z.** Use current depth convention `[0, 1]`, near 0 and far 1, and a max-depth pyramid. Reject only if the nearest bounds depth is strictly beyond the conservative maximum plus bias. Reverse-Z needs its own reduction and test.
- **Projected bounds.** Keep geometry when it intersects the near plane, `w <= 0`, the camera is inside the bounds, projection is invalid, or occlusion cannot be proved. Expand the rectangle for raster and jitter precision, and pick a mip that covers the entire rectangle, including odd-sized edges. Use the same current projection for depth prepass and visibility.
- **Hi-Z source.** Use full source eligible opaque geometry and currently valid legacy occluders. Shadow casters are independent of main-camera visibility, and transparent surfaces stay outside the solid occluder set.

Meshlet Hi-Z uses current-frame depth, so verify camera and object movement, teleports, and wall removal against the current frame. The prepass still submits full geometry. Benchmark the cost of that vertex work alongside main-pass savings.

## 9. Other passes and lifecycle

V1 directional and local shadows, motion vectors, and contact depth use original part buffers and the original instance mapping. Their visibility is independent of the main camera's masks. Meshlet culling for individual shadow faces is a separate stage, including shadow cache digests and light-space bounds. Picking, physics, navigation, baking, and ray tracing continue to use the original mesh.

Check main-camera motion and contact correctness with dedicated golden and temporal tests. Original geometry must produce equivalent coverage and transforms. Apply overrides only while encoding the matching main pass, then clear them before the next view or pass. LOD changes select data for the new LOD with its own IDs and visibility.

The offline CPU builder currently runs as a standalone CLI over source files, independent of `World`, UI, and GPU state. A future Editor wrapper should use a structured task over an immutable snapshot. Upload and encoding run in the current backend synchronization context. Shared handles require documented locking and lifetime guarantees.

The GPU geometry cache key includes asset generation and render-device identity. Reload or reimport replaces source and sidecar as one generation. Keep old GPU buffers until commands complete. Reuse ring slots only after GPU completion. Audit the existing P0 submission contract, and add completion-token-based reuse if needed.

Resize recreates view-sized Hi-Z while retaining static clusters. Closing a camera releases view state after GPU work completes. A device change or resource loss invalidates the corresponding GPU cache. Resource shortages use the original renderer and record a reason counter. The render thread stays independent of background preparation and synchronous readback.

## 10. Capabilities and mesh shader extension

The implemented `RenderDevice.createMeshletVisibilityProcessor()` is optional and defaults to `nil` for third-party conformers. The protocol accepts validated geometry and source buffers, a transform, projection, and a command buffer. It returns typed output indices and arguments, or `nil` for fallback. Depth context and richer failure statuses are future additions. The general GPUVisibilityProcessor remains independent.

| Backend | V1 | Enablement criteria |
| --- | --- | --- |
| Metal | Source implementation with compute, compacted indices, and indexed indirect draws | Hardware compilation, pixels, and timings still need validation |
| Native WebGPU | Implemented WGSL frustum, scan, and scatter, storage/index output, and indexed indirect draw | Windows/D3D12 has real GPU tests. See the implementation report for limits, fallback, and A/B. |
| Browser WebGPU | Same algorithm with separate Swan/WASM integration | Verify export, build, and runtime on the selected browser. Use fallback until verified. |
| Headless and other unsupported configurations | CPU data tests and regular rendering path | The processor reports unsupported |

Standard WebGPU has no mesh or object shader stages, so the portable path uses compute and indexed draws. [WebGPU render pipelines](https://www.w3.org/TR/webgpu/#render-pipelines)

Metal mesh shading and indirect mesh submission are distinct capabilities. The Apple feature table used for this design lists mesh shading from Apple7 and indirect mesh arguments and ICB mesh draws from Apple9. A future native path must check GPU family, OS/API availability, and pipeline limits separately. Direct mesh draw support can also be useful. [Metal Feature Set Tables](https://developer.apple.com/metal/capabilities/)

MSL mesh and object shaders need a separate pipeline descriptor, shader stages and reflection, and raster output compatible with PBR, motion, and shadows. Add these stages with a real backend implementation. Plan that extension or ADR after measuring portable v1.

## 11. Diagnostics and acceptance criteria

Add per-view counters for eligible and fallback items with reasons, candidate, visible, and rejected meshlets, source and submitted triangles, indirect draws, CPU ranges, persistent and transient bytes, and ring peak. Break out frustum, cone, and occlusion rejection. Read GPU counters asynchronously only in debug and benchmark runs. Clearly label CPU estimates and actual GPU counts.

Provide stable local meshlet ID colors, an AABB overlay, eligibility and fallback reasons, selected LOD, and visibility. Keep overlays independent of production visibility. Report reasons even when only some parts of an asset are supported.

### Correctness

- CPU builder covers exact triangle sequence for the baseline, multiset with winding and multiplicity for reorder, seams, coplanar equal-depth surfaces, normalized non-indexed input, empty, tiny, degenerate, and invalid input, and all LODs.
- Bounds checks cover all referenced positions inside the AABB or sphere, NaN and Inf rejection, and conservative frustum tests with affine transforms.
- File and GPU ABI checks cover versions, endianness, ranges, corrupt and truncated sidecars, stale dependencies, Swift/MSL/WGSL offsets, and the 20-byte indirect stride.
- Compute checks compare GPU output indices and arguments with the CPU reference for partial, none, and all-visible cases, multi-workgroup scans, multiple segments and views, ring reuse, growth, and forced allocation or limit fallback. Tests may use readback.
- Pixel checks compare source mesh and all-visible clusters, then frustum, cone, and Hi-Z separately. Cover materials and UV seams, orthographic and perspective views, reflection, nonuniform scale, shear, LOD switches, camera cuts, occluder removal, and the near plane.
- Regression checks cover instancing and existing GPU Hi-Z, independent shadows, motion and contact, TAA and temporal upscaling, Shader Graph, MASK/BLEND, skinning, morphing, and force-visible fallback.
- Use Swift Testing for new package tests. Nest GPU suites under serialized `Render3DGPUTests` and verify against existing golden references.

### Performance

Compare four modes: legacy with Hi-Z off, legacy with current Hi-Z, meshlet frustum-only, and meshlets with shared current-frame Hi-Z. Measure cone on/off separately. Use a single partially visible large mesh, an occluded interior, an open all-visible mesh, many small parts, thousands of repeated instances, and two cameras.

Keep camera paths, LOD, resolution, materials, postprocessing, and shader warmup fixed, with at least three alternating A/B pairs. Record sustained frame median and p95, CPU list preparation and encode time, Metal GPU pass timings, memory, and estimated index bandwidth. Include future Hi-Z cost in totals. Report WebGPU wall time as wall time. Disable debug readback and overlays during timing. Initial native frustum-only measurements are in the [implementation report](../Performance/MeshletsImplementation-2026-11-03.md). See the [benchmark methodology](0027-3d-rendering-pipeline-gap-roadmap.md#performance-pass-1-2026-10-17).

To recommend `gpu` on a class of devices, verify full geometry coverage, at least 10% median frame-time improvement on a target large model or interior above run-to-run noise, at most 3% median and 5% p95 regression in all-visible and instanced controls, and memory within a preset budget. These are proposed criteria. Repeat measurements when variance exceeds the threshold.

Frame time must improve alongside reductions in triangles or draws. If compaction bandwidth or the depth prepass outweighs the benefit, keep the feature opt-in, narrow eligibility using a measured threshold, or investigate native mesh shaders. Keep the default gated on measurements.

## 12. Alternatives considered

| Option | Assessment |
| --- | --- |
| Start with Metal mesh shaders | Could eliminate compacted index traffic. Requires a new shader and pipeline contract and lacks WebGPU parity. |
| One draw call per meshlet | Simple prototype for reference or debugging with CPU and driver submission cost growing with cluster count. |
| One GPU indirect command per meshlet | Fixed CPU encode work persists without additional submission support. V1 uses one command per original singleton. |
| Split all instanced batches | Loses existing batching and multiplies output memory. Excluded. |
| Vertex pulling with global instance and meshlet IDs | Could scale instancing. Requires changes to vertex input and material shaders and is a future experiment. |
| CPU-only meshlet culling | Useful reference and low-cost experiment. Many visible ranges can limit performance. |
| Start with hierarchy, streaming, and cluster LOD | Requires a separate asset residency and simplification project beyond the initial culling experiment. |

## 13. Decisions to resolve during preparation

1. P0 identifies a geometry-bound scene and measures the portion of singleton geometry left after batching.
2. P1 pins the meshoptimizer version and native tool build and defines the format, digest, primitive order policy, and sidecar delivery.
3. P2 measures cluster sizes and defines persistent and transient budgets and minimum eligible geometry size.
4. P3–P4 define typed geometry overrides and per-item instance selection, and verify ring reuse after GPU completion.
5. P5–P6 measure portable performance on Metal and WebGPU and decide whether to prototype native mesh shaders.

The CPU asset foundation can proceed independently. GPU enablement depends on its acceptance criteria, with `disabled` as the default until measurements are available.
