# Validation scenarios: Dynamic Global Illumination, Milestone 3

How the milestone is proven. Evidence (log paths, measured values) is added here as each phase completes, as in
Milestone 2's quickstart. Entities and limits are in [data-model.md](data-model.md); decisions in
[research.md](research.md).

## Prerequisites

- Windows with Vulkan (reference GPU RTX 4070), Swift 6.3.1 native toolchain; macOS and Linux are claimed only with
  their own pixel evidence (plan, Platform evidence).
- An isolated scratch path for builds (`--scratch-path .build-tools/gi014-test`), never the shared `.build`.

## Commands

- Unit tests (headless): `ADAENGINE_HEADLESS=1 swift test --scratch-path .build-tools/gi014-test --filter ScreenProbes3DTests`
  and the Milestone 1 and 2 unit suites (`SceneDistanceField3DTests`, `SurfaceCache3DTests`,
  `GlobalIllumination3DSettingsTests`).
- GPU suites: `script/validate_gpu.sh` (all of `Render3DGPUTests`), or one suite with `ADAENGINE_GOLDEN_SAGA=1 swift test
  --filter Render3DGPUTests/ScreenProbes` during development.
- Benchmark (quiet machine): `ADAENGINE_PERF=1 ADAENGINE_GOLDEN_SAGA=1 swift test -c release -Xswiftc -enable-testing
  --filter Render3DGPUTests/Benchmarks`, the Milestone 2 benchmark scene.
- Runner: `python script/check_contribution.py run --task 014-dynamic-gi-screen-probes --stage review`.

## Scenarios

Every metric is computed from rendered pixels. Room fixtures are those of Milestone 2 (`Render3DSurfaceCacheTests`).

| Scenario | Story | Check | Limit |
| --- | --- | --- | --- |
| Atomics and formats proof | Assumption | Compute pass increments a storage-buffer counter and writes `rgba_16f` and `r32f` storage textures; values read back | Exact |
| Still room, frame to frame | US1.1 | After 60 frames, change of each flat-wall pixel's indirect light between frames | 2% of its value (SC-305) |
| Still room, along a row | US1.2 | Sky visibility debug view, pixels four apart on a flat wall | 0.02 (SC-305) |
| Coloured bounce on a wall | US1.3 | Indirect light along a wall lit only by bounce, no voxel-sized patch | 0.02 |
| Roof removed and returned | US2.1 | Frames until indirect and sky light reach 90% of the settled change | 6 (SC-306) |
| Occluder moving across the floor | US2.2 | Frames the floor behind it keeps darkened sky light | 6 (SC-306) |
| Sun field visibility after a change | US2.1 | Frames until 90% of the change, light without shadow maps | 4 (SC-306) |
| Fast camera turn | US2.3 | Newly visible surfaces plausible, no light of replaced surfaces | 6 frames |
| Sphere in a lit room | US3.1 | Indirect light step between neighbouring pixels through the centre, silhouette excluded | 0.02 (SC-308) |
| Normal-mapped wall | US3.2 | Indirect light correlates with the normal map's bumps; absent with the map removed | Correlation > 0.5 |
| Thin column before a bright wall | US3.3 | Column pixels within 2 px of the edge, share of the difference toward the wall | 10% (SC-307) |
| Ball on a thin floor | US3.4 | Milestone 2 `ballOnThinFloor` | Unchanged |
| Glossy floor, closed and open room | US4.1 | Environment reflection of the floor, closed against open | 10% |
| Method off | US4.2, US5.1 | Golden frames of existing scenes | Unchanged |
| Temporal upscaling at 0.75 | US5.2 | US1 to US3 checks at that render resolution | Same limits |
| Probe view and status | US6 | Markers at probe pixels; `regularProbes`, `extraProbes` > 0 where depth breaks | As stated |
| Sun shadow rule | Decision 5 | No soft field fringe around a shadow-map shadow; field shadow beyond the last cascade | Pixel rows |
| Milestones 1 and 2 | FR-313 | Their GPU suites, unchanged | Pass |

## Budgets

- **SC-303**: total dynamic GPU time in the Milestone 2 benchmark scene at 1920x1080, release, at most 4.5 ms
  median; record the probe passes separately.
- **SC-304**: memory added over the 013 commit at most 64 MiB per view (plan, Budgets); record the snapshot's
  `memoryBytes` and `probeMemoryBytes`.

## Example and documentation

- The article's room example is rerun on the final code and its output recorded.
- The walk-through demo (`.build-tools/gi-walk`) is captured at the same poses before and after: still room, sphere,
  thin column, glossy floor; captures go to `.build-tools/shots/gi014/`.
- DocC analysis of the article and `Editor/scripts/update-offline-documentation.py --check`.
