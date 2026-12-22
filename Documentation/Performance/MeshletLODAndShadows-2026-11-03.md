# Hierarchical Meshlet LOD and Shadow Quality

Dated 2026-11-03. Follow-up to [native frustum v1](MeshletsImplementation-2026-11-03.md).

## Behavior changes

The earlier meshlets kept every source triangle and culled invisible clusters. The prepared forest now contains simplified parents for groups of clusters. Each source region uses either a parent or its descendants. Within one source mesh part, distant regions can use coarser geometry independently of nearby regions. Different materials stay separate.

The demo explicitly enables LOD with a 2 px threshold. The **LOD** button cycles through Off / 1 / 2 / 4 / 8 px. A higher threshold allows coarser geometry. The engine default remains 0 (off), and older scenes decode with LOD disabled. The `disabled` meshlet mode keeps source geometry. The map is a separate diagnostic for the selected cut. L0 retains per-ID colors, and L1–L4 are tinted cyan, orange, pink, and purple, with per-level counters. PT lighting LOD is a distinct feature.

The demo increases directional shadow maps from 1024 to **2048 pixels per cascade** and local maps from 512 to **1024 per face or tile**. Directional shadow coverage grows from **30 to 80 meters**, with a cascade split lambda of 0.85 to keep more detail near the camera. The three directional cascades use a 6144×2048 atlas. The local atlas has six faces per row and up to four lights, reaching 6144×4096. Both keep 32-bit floating-point depth, with R32F for the local atlas and RGBA32F for the directional atlas. The shadows button restores the 1024/512, 30 m, lambda 0.65 baseline for comparison. Other scenes retain their runtime defaults.

## Preparation and accuracy

`python script/build_meshlet_tool.py` now also builds the offline `MeshletLOD` tool. `python script/prepare_meshlet_lod.py <model.gltf>` writes an adjacent `.gltf.meshletlod` and receipt. Meshoptimizer 1.3 and the simplifier/index generator sources are pinned by SHA-256. The new C++ dependency is confined to the offline tool.

Leaves group up to four scan clusters and preserve the original indices exactly. A parent combines up to four adjacent nodes and attempts to halve their triangle stream using LockBorder, absolute error, and original vertex IDs. A post-simplification check compares exact boundary edges. Position-based welding across UV and normal seams is disabled. If simplification yields no reduction or changes the boundary, the group remains a forest root. This can limit depth and savings, especially on the disconnected ivy leaves.

The stored error combines accumulated simplification error with a conservative visual floor of `0.001 × diagonal` for reduced parents. The floor keeps nearby zero-error planar parents from being selected everywhere and is a heuristic for texture fidelity. Source materials and vertices are preserved. Simplified triangle streams may change the original order, so only the exact leaves retain v1's triangle-sequence guarantee.

`ADAMLOD1` version 1 is a separate little-endian resource of up to 512 MiB with a source digest and index, cluster, node, and root tables. Validation checks ranges, finite bounds and errors, acyclic parent ordering, nested source spans, exact leaves, monotonic errors, and strict parent reduction. Every complete cut is bounded by the source index count. Source geometry and existing `.meshlets` remain usable when the hierarchy is missing, stale, or corrupt.

### Full Sponza + Ivy scene

| Eligible geometry | Source triangles | Coarsest forest | Maximum level |
| --- | ---: | ---: | ---: |
| Sponza, 401 opaque primitives | 3 738 878 | 2 172 290 | L4 |
| Ivy, 2 opaque primitives | 5 065 558 | 4 455 592 | L1 |
| Total | 8 804 436 | 6 627 882 | — |

The remaining four alpha draws (8,140 triangles) stay on the regular path. The coarsest forest bounds the minimum triangle count for the prepared hierarchy. The actual cut depends on the error threshold. Together, the full hierarchies contain 173,441 flat clusters and 34,657 nodes, with an estimated 150,265,160 bytes of static index, descriptor, and node uploads. The largest flat index buffer is 66,174,564 bytes. Ivy needs 69,747 clusters in one LOD draw.

## Runtime and version limits

The CPU oracle and GPU use the same bounds, error calculation, and nonoverlapping cut selection. Screen-space error uses the unjittered projection and output image size and accounts for affine scale and shear and perspective variation in clip W. Uncertainty near the near plane favors finer nodes. Frustum rejection stays separate and uses the current jittered projection. The render loop selects prepared geometry.

The GPU retains classify, group prefix, and scatter stages with one indexed indirect draw per original eligible item. Scatter uses a group of 64 threads per cluster, with adjacent index loads and stores. The dispatch is two-dimensional, with up to 1024 groups per row. The former serial loop per cluster invocation appears only in early evidence. The LOD-only limit rises to 262,144 clusters per draw, with other memory and device limits still validated. The node storage ABI is 48 bytes, the view uniform 224, the cluster descriptor 64, and indirect arguments 20. Parts with no reduction bypass LOD forest traversal and copying and use the existing path.

The map draws geometry from selected nodes and merges adjacent ranges. With a hierarchy, it reuses one expanded stream across LOD On/Off and across cameras. Off selects exact leaves from that stream. Its diagnostic cache is limited to 768 MiB and can fall back to gray. The allocation is excluded from production performance results. Full source geometry stays available for independent shadow and contact passes. LOD keeps the PT BVH intact. Mesh shaders, streaming, cluster occlusion, and cone culling are outside this version.

Temporal motion guides need the same LOD as main depth. They use a separate immutable index cache and a CPU cut so they are independent of the compacted GPU buffer's ring lease. If matching guides cannot be prepared, the main pass also uses source geometry. The accepted main cut is tracked per view and item, and motion guides preserve the cut chosen by a GPU, CPU, or map fallback.

## Validation

Final native release validation after the scatter change passed **63 tests in 19 suites in 40.569 seconds** on Windows / RTX 4070 / Dawn D3D12. `script/validate_webgpu.sh` ran fresh SPIR-V → WGSL compilation and actual GPU tests, with the Sponza executable and camera and DLSS runtime enabled. The filter was `Meshlet|LocalShadowPrecision|ShadowFiltering|Render3DDebugViewSettingsTests|PathTracing|DLSS|Temporal3D|SponzaCameraTests|WGPUCommandCompletion`. The run included reading current cache counters after On/Off/On. An earlier focused run covered 12 tests in 6 suites in 8.411 seconds. Its counts overlap with the final run.

- CPU/GPU readback covered fine, mixed, and coarse complete cuts (16 → 10 → 4 triangles), with no ancestor overlap or missing source regions, plus the near plane, an off-axis frustum, and a shared hierarchy across draws in one command.
- Actual pixels confirmed matching silhouettes and flat textures at mixed levels, a stable map of actual parent geometry, and counters for selected levels.
- The On → Off → On map check confirmed the same finest/coarse pixels and allocation reuse by reading the current resource after each frame.
- The actual glTF loader covered v1-only, valid, stale, and corrupt hierarchy cases, preserving source geometry and v1 meshlets.
- Temporal checks compared 8 curved source triangles with a flat 2-triangle parent, covering the first frame after an object moves, actual motion and depth guides, and an independent immutable index buffer.
- Shadow checks created and resized the atlas from 128 → 1024 pixels per face, invalidated static faces, and packed the actual texel size. The directional atlas was 6144×2048. Existing thin-caster and continuous cascade filtering tests also passed.
- Python/native passed **5/5 tests**, including simplification from 2048 → 602 triangles, exact boundaries, source coverage for every cut, and a regression check against rescanning all positions per node.

The run covered native Windows. Metal code was added and still requires device acceptance. The browser processor remains on fallback, and the full repository `swift test --parallel` was outside the run. Logs and receipts are in `Evidence/Meshlets/LODAndShadows-2026-11-03`.

## Native A/B methodology

GPU LOD Off / 2 / 8 are compared during gallery rotation and in a stationary exterior view, in three alternating rounds. Each case warms up for 1 second and measures for 4 seconds after a shared 3-second exterior and 6-second gallery warmup. DLSS, local and flying lights, Hi-Z, and the map are off. Directional shadows use 2048 pixels per cascade and 80 m coverage in every case. Each case records its LOD and shadow settings.

The benchmark constrains SceneView to 1120×400 logical points regardless of native window size. It records actual pixel resolution and stops if it changes across frames or cases. The first run resized the native window from 1890×784 to 3810×1638 and was excluded from the performance comparison. It is saved as `rejected-window-resize-benchmark.json.gz`.

The run measures SceneView publication intervals and CPU render graph encoding time. After each measurement, it reads GPU arguments inside `withExclusiveWorldAccess` alongside a snapshot of one completed frame. Subsequent frames cannot replace the output or ring buffer during readback. The value represents one sample. Fewer triangles establish geometry reduction, while performance of the portable compaction path must be measured separately.

### Final results

All 18 cases used **1680×600 output pixels**, 2048/1024 shadows, and 80 m directional coverage. FPS per repeat is `1000 / mean(published interval)`. The table shows medians across the three repeats, and p95 is the median of the three individual p95 values. CPU encode is the median of the last 32 graph records per case, aggregated as the median across repeats.

| View / GPU LOD | FPS | Mean interval, ms | p95, ms | Main CPU encode, ms |
| --- | ---: | ---: | ---: | ---: |
| Gallery / Off | 101.77 | 9.826 | 12.195 | 4.384 |
| Gallery / 2 px | 103.06 | 9.703 | 12.433 | 4.554 |
| Gallery / 8 px | 101.79 | 9.824 | 12.205 | 4.573 |
| Exterior / Off | 84.87 | 11.783 | 13.523 | 5.745 |
| Exterior / 2 px | 74.23 | 13.471 | 15.488 | 7.493 |
| Exterior / 8 px | 72.96 | 13.706 | 15.660 | 7.572 |

Gallery repeats recorded Off 101.55 / 102.51 / 101.77 FPS, 2 px 100.76 / 103.07 / 103.06 FPS, and 8 px 101.79 / 102.18 / 101.63 FPS. The differences are within run-to-run noise, leaving a speedup unconfirmed. The final GPU, fast-path, and fallback samples total about 1.08–1.10 million triangles Off, 0.806–0.813 million at 2 px, and 0.737–0.755 million at 8 px. These samples represent the final camera poses only.

The exterior view is stationary. Triangle counts fell from **8,812,576 to 6,705,172 at 2 px (−23.9%)** and to 6,637,032 at 8 px. All three readback samples match. At 2 px, GPU compaction produced 18,463,677 indices (divide by 3 for triangles), plus 542,473 fast-path triangles and 8,140 alpha fallback triangles. There are 129 active GPU LOD draws. The 274 parts without reductions use the regular path. With LOD Off, all 403 eligible parts take the fully visible bypass and produce no compaction output.

Exterior FPS at 2 px is about 12.5% lower, and CPU encoding costs about 1.75 ms more. The original scatter reached only 32–34 FPS outside. Coalesced scatter performed considerably better, though the earlier run used 30 m shadow coverage, so settings differ. Both early datasets are saved separately.

**Performance rollout criteria remain unmet.** Hierarchical LOD and the visual map work. The portable compaction path has yet to show a general performance gain. Engine defaults remain disabled / pixelError 0, and the demo explicitly enables 2 px for investigation. Future work would reduce CPU overhead and per-draw compute submission, then measure global batching or native mesh shaders separately.

## Live demo

The live demo verified both gallery and exterior views with the map and normal rendering. It used 12 local lights, high shadows at 80 m, and 2 px LOD. DLSS Quality encoded at 1260×523 → 1890×784 with 0 fallbacks. This was a functional check. The map automatically disables temporal scaling and shows the actual geometry of selected nodes. The floor, walls, pillars, and ivy all remain visible. Normal and debug screenshots are stored with the evidence.
