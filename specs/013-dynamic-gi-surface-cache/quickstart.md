# Validation scenarios and recorded evidence

## Phase 1: CPU path (SC-206)

Benchmark `farPlacementsCostAlmostNothing` (release, `Render3DGPUTests/Benchmarks`): collecting placements with
401 near sources and 100,000 far sources: median **0.292 ms** (budget 0.5 ms). Before reading the source bounds in
place, the same collection took 3.44 ms. A first run with an array concatenation inside the timing showed 11 ms and
was a measurement mistake.

Fields that complete later are appended to the shared mesh data instead of repacking it
(`lateFieldsKeepOffsets`).

## Phase 2: volume formats

`SAGAVolumeFormatTests` on Windows (Vulkan): `rgba16f` and `rgba8` 3D volumes are written by compute, loaded
exactly and linearly filtered. Gate passed.

## Phase 3: sun visibility (user story 1)

`Render3DGPUTests/SurfaceCache` on Windows (Vulkan, RTX 4070): the closed room under the sun receives at most 5%
of the open room's light, light that nothing blocks keeps at least 90%, removing the roof shows a sun patch within
30 frames, a light with shadow maps takes the smaller visibility, an opted-out roof lets the sun through.

Plan step 5 gate: traced per fragment at full resolution in `flat3d.wesl`, the sun cost 12.6 ms of the geometry pass
in the benchmark scene (13.8 ms, `.build-tools/gi009-perf-m2c.md`, against 1.2 ms with the trace disabled,
`.build-tools/gi009-perf-exp1.md`). The trace
moved to the half-resolution sky pass, stored unblended in the alpha of the indirect target and widened by camera
distance in the main pass; geometry fell to 1.4 ms. All `SurfaceCache` and Milestone 1 GPU tests pass after the move
(`.build-tools/gi009-room-sunfix.log`, `.build-tools/gi009-room-m1.log`).

Noise fixes after the walk-through demo: the trace starts from a point that moves within a voxel and is filtered
with the bounced light. Review N2 found that a history of 0.15 per frame left the shadow of a returning roof behind:
`closingTheRoofDarkensTheRoom` (room surfaces block light but do not bounce it) failed with 32% of the sun light still
on the floor ten frames after the roof closed (`.build-tools/gi009-room-roof-red2.log`), and passes with the sun
visibility blended at 0.5 (`.build-tools/gi009-room-roof-green.log`). All 30 tests of the two GI suites pass
(`.build-tools/gi009-room-n2.log`). Without silencing the bounces the same room keeps its bounced light: the fixture's
walls are white (albedo 1), and light traded among them in a closed room hardly decays; the article mentions it.

The demo also showed a bright edge under a ball on its 0.2 m ground. The sky trace started two voxels out from the
ball, which lay inside or below the ground, and its cones left through the far side. `ballOnThinFloor` reproduces it
with a 60 m wide, 0.2 m thick slab and the ball 7 m from the camera: 0.886 at the lower edge of the ball in the sky
visibility view (`.build-tools/gi009-room-ball-red3.log`; a first version on the room's floor passed once the floor
was a voxel thick, so the test moved to the wide slab). The trace now starts just outside a receiver that another
surface faces within two voxels, and stops at once with that surface's light where they touch: the edge reads 0
(`.build-tools/gi009-room-ball-green2.log`), and all 31 GI tests pass (`.build-tools/gi009-room-rim2.log`). In the
demo the edge is gone (`.build-tools/gi-walk-shots/rim-fixed.png`).

## Phase 4: bounced light and emitters (user stories 2 and 3)

Same suite, all passing (`.build-tools/gi009-room-all.log`):

| Scenario | Test | Result |
| --- | --- | --- |
| US2.1 sun patch lights the ceiling, rises and settles | `floorPatchLightsTheCeiling` | black sky, ceiling open along one wall: the covered ceiling at least 1.2x brighter than with the method off and brighter than before the sun; over 120 frames no sample falls by more than 2%; last two samples within 5% |
| US2.2 red wall bleeding | `redWallBleeds` | red/green >= 1.15 on white surfaces next to the red wall; 1.0 +/- 0.02 with the method off |
| US2.3 sun change followed | `sunPatchFollowsTheSun` | after the sun is turned off, the added light falls below 10% within 60 frames |
| US2.4 no unbounded growth | `indirectLightConverges` | after 120 frames, frame-to-frame change below 2% |
| US3.1 emissive panel | `emissivePanel` | wall next to the panel at least 1.3x the far floor |
| US3.2 moving point light | `movingPointLight` | left/right balance changes at least 2x within 30 frames |
| US3.3 emitter leaves the range | `emissiveMeshLeavesTheRange` | light at most 10% of its value within 60 frames (albedo 0.5 walls) |

Fixture note: with albedo 1 walls a closed room keeps reflecting light without loss, so the "leaves the range" case
uses albedo 0.5 walls as the specification's convergence scenario does.

Implementation change from data-model.md, recorded there: one radiance volume per level with a results buffer and a
store pass instead of two alternating volumes, 128 MiB instead of 192 MiB per view. Behaviour (no voxel reads a value
written in the same refresh) is unchanged.

Milestone 1 contract adjustments: the memory assertion of `closedRoom` moved from 128 MiB to the 256 MiB of SC-204, and
cache light is not added where lightmaps or baked probes hold light (`bakedLightAndEmission` keeps passing unchanged).

## Phase 5: status and debug views (user story 5)

`SceneDistanceField3DTests` (`statusHoldsSurfaceCacheFields`, `dynamicLightingSuppressesOtherIndirectLight`,
`deviceWithoutComputeFallsBack`) and `SurfaceCache3DTests` (13 tests: budgets, scheduling, release, light selection and
reasons) pass. GPU: `surfaceColorView`, `surfaceLightView`, `indirectLightView` pass; screenshots
`gi-view-surface-color.png`, `gi-view-surface-light.png`, `gi-view-indirect.png` in the golden output directory.

A compute pass that the device fails to create is a fallback with the device's message (review finding N4, FR-212):
`failedPipelineFallsBack` failed while the failure was not read (`.build-tools/gi009-n4-red.log`) and passes with it
(`.build-tools/gi009-n4-green.log`); the GI headless suites (80 tests) and the GI and surface cache GPU suites (31 tests,
`.build-tools/gi009-room-n4.log`) pass afterwards.

## Phase 6: convergence (T031 to T039)

- **T032, T037** (unit, `SurfaceCache3DTests`): changed regions are refreshed first and boosted, a light change names
  its regions, and reassigned bricks beyond the budget are cleared. Red `.build-tools/gi009-conv-red1.log`, green
  `.build-tools/gi009-conv-green1.log`. GPU: `movingPointLightUnderLoad` with more than 1,000 occupied bricks: the
  side the light left falls to half and the side it reached doubles within 30 frames (`.build-tools/gi009-room-conv2.log`).
  The test was written after the implementation; its Red is the unit tests above.
- **T033, T039** (unit, `SceneDistanceField3DTests`): placements near the edge are kept, surface materials are reused,
  unchanged placements reuse the resolution, and mesh data is only appended until a release packs it. Red
  `.build-tools/gi009-conv-red2.log`, green `.build-tools/gi009-conv-green2.log`. The first green run failed only because
  the test module was stale after a layout change of `SurfaceMaterial3D`; a rebuild of the test file passed.
- **T035**: `surfacelessMeshes` counts meshes whose colour data is over budget; Red with the count removed
  (`.build-tools/gi009-t035-red.log`), green `.build-tools/gi009-t035-green.log`. Such a mesh keeps blocking light and has
  no surface slot, so the colour pass writes nothing for it.
- **T031** (GPU): `closedRoomStaysDarkUnderEveryDirectionalLight`. Red with the field visibility of the additional
  lights removed from `flat3d.wesl`: the closed room received 0.251 against 0.733 for the open one
  (`.build-tools/gi009-room-t031red.log`); green in `.build-tools/gi009-room-conv2.log`.
- **T038** (GPU): `floorPatchLightsTheCeiling` now uses a sun patch through a strip left open by the ceiling, with a black
  sky so that the sun is the only light. Its first version compared with the method off under a grey sky that lights the
  ceiling directly and failed (with 0.196, off 0.244, `.build-tools/gi009-room-conv1.log`); with the black sky it passes,
  and the ceiling rises monotonically over 120 frames. The memory test uses the 128 MiB of data-model.md plus the results
  buffer.
- All dynamic global illumination GPU suites: 33 tests in 3 suites passed (`.build-tools/gi009-room-conv2.log`).
- **Review fixes after the convergence tasks**: a brick is boosted at most every 16 frames and a change in between
  boosts it then, and a change of every brick takes no share before the round robin. Red with both disabled: 64 boosts
  in 64 frames against at most 20, 224 of 512 bricks refreshed in four frames of a turning sun, and a change during the
  pause boosting at once (`.build-tools/gi009-p3-red.log`, `.build-tools/gi009-p3-red2.log`); green
  `.build-tools/gi009-p3-green.log`. Reassigned bricks are cleared before the light pass, the additional directional
  lights respect `receiveShadows`, and the registry keeps its previous resolution without the shared data, so that
  appending a field no longer copies all of it; a reused resolution carries the current data
  (`unchangedPlacementsAreReused`). The full GPU validation after these fixes passes 477 tests in 85 suites
  (`.build-tools/gi009-gpu-final7.log`).
- **Second review fixes (P7 to P9)**: a point or spot light that changes while a directional light changes still names
  its regions, and a region prioritizes a brick that a change of every brick boosted last without waiting; a change of
  every brick re-arms a brick only after 16 refreshes of it (`SurfaceCache3D.rearmRefreshes`), so a turning sun boosts
  a quarter of the refreshes however many bricks are cached; a brick that wraps to a place without surfaces is cleared
  in that frame. Red: the local change was never boosted under a turning sun, every refresh of a 2048-brick cache was
  boosted, `changes(since:)` named no regions when the sun changed, and the wrapped brick was neither cleared nor
  refreshed (`.build-tools/gi009-p789-red.log`); green 27 tests (`.build-tools/gi009-p789-green.log`). The full GPU
  validation after these fixes passes 477 tests in 85 suites (`.build-tools/gi009-gpu-final8.log`).
- **T034** (FR-208 reverse case, research.md R9): the scene field holds two distances per voxel in two `r32f` volumes,
  to the geometry that blocks light and to the geometry that lights its neighbours without blocking light; `contributesLight` takes the value of `isOccluder`
  when it is not given. Red: `GlobalIlluminationOccluder3D(isOccluder: false)` lit its neighbours by default and a
  light-only entity was not collected (`.build-tools/gi009-t034-red-unit.log`); on the GPU an emissive panel with
  `isOccluder: false, contributesLight: true` left the wall below it at 0.0 (`.build-tools/gi009-room-t034red.log`).
  Green: 72 unit tests (`.build-tools/gi009-t034-green-unit.log`) and all 41 dynamic global illumination GPU tests
  in 6 suites, including the light-only panel and a light-only roof that lets the sun through
  (`.build-tools/gi009-room-t034green2.log`; with one `rg32f` volume first, `.build-tools/gi009-room-t034green.log`).
- **Third review fixes (T034)**: the independent review found that a runtime change of `isOccluder` or
  `contributesLight` never composed the bricks again, and that a light-only surface gathered bounced light while rays
  passed it, which adds energy in a closed room. The human decided that a light-only surface stores only direct light
  and emission, and that `contributesLight` follows `isOccluder` until it is set (research.md R9).
  - Runtime changes (unit, `participationChanges`): Red, none of a light-only change, a lighting change or new surface
    colours refreshed a brick (`.build-tools/gi009-r1-red.log`); Green with 65 unit tests (`.build-tools/gi009-r1-green.log`).
  - Energy (GPU, `lightOnlyPartitionAddsNoEnergy`): a 4 by 4 m light-only partition of albedo 0.9 in the white room.
    Red, the far wall saturated at 1.0 against 0.22 without the partition (`.build-tools/gi009-room-r2red2.log`);
    Green with the panel and roof tests (`.build-tools/gi009-room-r2green4.log`), at 1.34 times the light without the
    partition in the diagnostic run (`.build-tools/gi009-room-r2diag.log`, 0.297 against 0.222). With grey walls it gave 2.34
    times before the fix and 1.4 after (`.build-tools/gi009-room-r2diag2red.log`, `.build-tools/gi009-room-r2diag2.log`).
    A frame-to-frame convergence check was dropped from this test: in the white room it varied by 2% per frame with
    the partition (`.build-tools/gi009-room-r2green3.log`) and drifted by a third over 120 frames without it, so it
    measured the room, not the partition.
  - Following `isOccluder` (unit, `lightContributionFollowsLaterOcclusionChanges`): Red, turning `isOccluder` off
    after creation left `contributesLight` on (`.build-tools/gi009-r3-red.log`); Green with 67 unit tests
    (`.build-tools/gi009-r3-green.log`). `occluderFieldsAreReflected`, added with the change and not part of the Red
    run, checks that Studio's reflected fields stay `isOccluder` and `contributesLight`.
  - The two inherited maps of the extraction became one, so each entity's opt-out is looked up once per frame.
  - Seams (second re-review, human decision "fix now"): the cache told a light-only voxel apart by comparing the two
    thickened distances, while the material pass coloured it from the nearest placement by unthickened distance, so
    within about 1.5 voxels of a light-only object touching an occluder the two could disagree. The material pass now
    marks the voxel in the albedo alpha (1 blocks light, 0.75 lights only) and the cache reads that mark. No image-level
    Red was found: in `lightOnlyPanelOnAWallGathersNoBounce`, a non-emissive light-only panel flat on the far wall, the
    cache stored 0.0 where the panel lies and the edges showed no seam before the change as well
    (`.build-tools/gi009-room-r4diag.log`, `.build-tools/shots/r4/`; the first run, `.build-tools/gi009-room-r4red.log`,
    only failed its precondition, a bare wall above 0.02 where it measured 0.013, which was then set to 0.005); the
    test stays as a regression check. Where a light-only panel touches a wall, `surfaceColor` prefers the wall's voxel
    and `surfaceLight` may show the panel's. Green with
    the four light-only GPU tests (`.build-tools/gi009-room-r4green.log`).
  - Studio (second re-review, human decision): the inspector shows a field missing from the scene as off, so a new
    occluder component shows `contributesLight` off while it follows `isOccluder`, and `isOccluder` has shown the same
    since Milestone 1. Left to a separate Studio task with a visual proposal; the article notes it.
  - Accepted without change: `hasLightOnly` follows the current instances, so when the last light-only placement goes
    and another arrives before its bricks are composed again, a few frames read stale light-only distances. The
    memory test restates the allocation formula; the GPU memory figures of Budgets match it.

## Final validation

The final review profile (`.build-tools/gi013-review-run.log`) passed the build, swift-analysis, Python, web,
localization, offline documentation and runtime smoke checks. `verify --stage done` stays blocked; the human accepted
this and authorized the commit on 2026-12-08.

- Accepted as blocked or failed: swift-lint (145 issues: the 133 of the baseline and 12 in the unchanged
  `OpenGLTexture.swift`), editor-analysis on Windows, web-analysis-build without the adawebsite panels, the runner's
  gpu timeout (`validate_gpu` passed 481 tests in 85 suites, `.build-tools/gi009-gpu-final12.log`) and the macOS and
  Linux platform matrix.
- swift-tests: only `AdaScriptNativeImportTests` fails, because a native compiler file is missing in this environment.
- editor-tests: the six failures of `.build-tools/gi009-editor-base.log`, recorded before Milestone 2, and
  `nativeCurveFieldsCommitOneUndoAndShareTheirPayloadWithTheAgentAndRealToolVM`, which ends the test process without a
  result here as it already did then (`.build-tools/gi009-editor-curve.log`).
- TDD record: the recorded Green of `SurfaceCache3DTests` predates T034, which rewrote one memory assertion from
  `MemoryLayout<SIMD2<Float>>.stride` to `2 * MemoryLayout<Float>.stride`. Both are 8 bytes, so the asserted value is
  unchanged, but the file hash differs from the recorded one. The T034 Red and Green runs are listed above.

## Example

The complete example of the article was built as a temporary executable target and run on Windows (Vulkan) on the
final code for 45 seconds (`.build-tools/gi009-demo-run.log`). It prints `active dynamic`, pending meshes falling from 7
to 0 while the 4 unique wall meshes become represented, 65536 cached voxels, 1 light and 176 MiB. An earlier run printed
239 MiB because it counted the albedo and emission volumes twice (64 MiB, see Budgets). Captures of that earlier code with the method off and
dynamic: `.build-tools/shots/demo/off00000000.png`, `.build-tools/shots/demo/dynamic00000000.png` (sun patch on the floor
through the skylight, bounced light on the ceiling, red tint from the red wall). The temporary target was removed.

## Budgets (SC-203, SC-204, SC-206)

Release build, Windows, Vulkan, NVIDIA RTX 4070, 1920x1080, `dynamicGlobalIlluminationBudgets`: 400 spheres, 16 moving
boxes, moving camera, sun and 8 point and spot lights, 180 measured frames. Two runs before the review fixes
(`.build-tools/gi009-perf-m2d.md`, `.build-tools/gi009-perf-m2e.md`), one after them
(`.build-tools/gi009-perf-m2f.md`), one after the noise fixes (`.build-tools/gi009-perf-m2g.md`) and one on the final code
after the sun history and ball-rim fixes (`.build-tools/gi009-perf-m2i.md`, fifth value), one after the convergence
tasks T031 to T039 (`.build-tools/gi009-perf-conv3-budgets.md`, sixth value), one after the review fixes
(`.build-tools/gi009-perf-conv4-budgets.md`, seventh value) and one after the second review fixes
(`.build-tools/gi009-perf-conv5-budgets.md`, eighth value), and two after T034
(`.build-tools/gi009-perf-conv7.log`, run right after the full GPU validation, ninth value;
`.build-tools/gi009-perf-conv7b.log`, on a quiet machine, tenth value), and two on the final code after the third
review fixes (`.build-tools/gi009-perf-conv9b.log`, eleventh value; `.build-tools/gi009-perf-conv9c.log`, twelfth).
`.build-tools/gi009-perf-conv9.log` ran while the walkable demo was open and is not used. A run between m2g and m2i (`m2h`)
overlapped builds of other sessions and is not used:

| method | median GPU ms | median globalIllumination ms | geometry ms |
| --- | ---: | ---: | ---: |
| off | 1.667 / 1.662 / 1.669 / 1.670 / 1.652 / 1.653 / 1.661 / 1.660 / 1.647 / 1.652 / 1.651 / 1.651 | 0.000 | 0.996 / 0.997 / 0.990 / 0.992 / 0.981 / 0.979 / 0.979 / 0.980 / 0.985 / 0.982 / 0.982 / 0.981 |
| dynamic | 4.097 / 4.096 / 4.478 / 3.999 / 3.963 / 3.981 / 4.030 / 4.077 / 4.415 / 4.525 / 5.181 / 4.507 | 2.134 / 2.124 / 2.042 / 2.099 / 2.071 / 2.074 / 2.077 / 2.187 / 2.493 / 2.475 / 2.714 / 2.479 | 1.437 / 1.415 / 1.221 / 1.226 / 1.217 / 1.225 / 1.221 / 1.223 / 1.231 / 1.564 / 1.612 / 1.521 |

- **SC-203**: on the final code the dynamic method costs 3.53 ms and 2.86 ms in total (budget 4.0 ms), and Milestone 2
  adds 1.97 ms and 1.29 ms to the 3.213 ms of Milestone 1 (budget 2.0 ms). The larger values come from one run whose
  `globalIllumination` (2.714 ms) and frame times were above the other run of the same code; it stays within both
  budgets, the second by 0.03 ms. After T034 and before the third review fixes: 2.77 ms and 2.87 ms in total, 1.20 ms
  and 1.31 ms added. The benchmark holds no light-only geometry, yet
  `globalIllumination` grew from 2.19 to 2.48-2.49 ms: every composed brick writes the second volume, the material pass
  reads it, and the traces carry the code of the light-only distance behind a uniform flag (the single `rg32f` volume
  measured 2.89-2.97 ms, research.md R9). The dynamic geometry pass measured 1.52 to 1.61 ms in three of the four quiet
  runs after T034, against 1.22 ms before it (1.231 ms in the fourth); its cause was not investigated, and the totals
  above include it. Before T034 the dynamic method cost 2.42 ms in total; after the first review fixes
  2.37 ms, after the convergence tasks 2.33 ms, before them 2.31 ms. Milestone 1 measured 3.213 ms of GPU time in the
  same scene, so Milestone 2 adds 0.86 ms (budget 2.0 ms). The planner change of the second review fixes does not
  change the work of a frame (128 bricks); the 0.11 ms more of `globalIllumination` is within the run-to-run spread of
  the earlier values. The run before the noise fixes
  measured 2.81 ms and 1.27 ms; the per-pass times of the two runs agree within 0.06 ms, so most of that difference is
  outside the listed passes and varies between runs. The larger of the two stays within both budgets.
- **SC-204**: 249,128,668 bytes (237.6 MiB) for the view including the shared mesh data; the surface cache holds
  135,266,304 bytes (budget 256 MiB). The light-only volumes of T034 add 32 MiB; before them the view held 215,574,236
  bytes (205.6 MiB). Before the convergence tasks it was 193.7 MiB; the half-resolution visibility of
  the additional directional lights (T031) adds 24 bytes per half-resolution pixel, 11.9 MiB at 1920x1080. The first run reported 269 MB because the albedo and emission volumes were counted
  twice; `viewMemoryCountsEachVolumeOnce` covers the fix.
- **SC-206**: with 401 near and 100,000 far sources, the whole CPU path of the dynamic lighting nodes (collection with
  hysteresis, the shared fields and the composition schedule) takes 0.457 ms median on the final code, collection
  alone 0.389 ms (budget 0.5 ms, `.build-tools/gi009-perf-conv9b.log`, on a quiet machine; 0.458 ms after T034 before
  the third review fixes, `.build-tools/gi009-perf-conv7b.log`). The run with the walkable demo open measured 0.548 ms
  and failed (`.build-tools/gi009-perf-conv9.log`). The run right after the full GPU
  validation measured 0.583 ms and failed the budget (`.build-tools/gi009-perf-conv7.log`); the quiet run of the same
  code passed. The margin of 0.04 ms is small, so a loaded machine can fail this check. Before T034: 0.433 ms (`.build-tools/gi009-perf-conv5-cpu.md`), 0.462 ms after the first review fixes,
  0.443 ms before them. Before T033 only the collection was timed, at 0.318 ms.
  The first hysteresis looked up every far source among the kept placements and cost 1.12 ms; far sources now fail
  one bounds test before any lookup. 60 of 60 unchanged frames reused the previous resolution.
- **Many unique meshes (plan Decision 5)**: 256 distinct meshes near the camera: every field built after 8.7 s in the
  background (9.1 s in the last run); while they streamed in, the CPU path took 0.306 ms median (0.341 ms in the run
  before), then 0.127 ms, and every unchanged frame is reused (`manyUniqueMeshes`, `.build-tools/gi009-perf-conv5-cpu.md`).
  After T034, in the run right after the full GPU validation, every field was built after 13.3 s, with 0.368 ms while
  they streamed in and 0.119 ms after (`.build-tools/gi009-perf-conv7.log`); on the final code, on a quiet machine,
  11.2 s, 0.430 ms and 0.126 ms (`.build-tools/gi009-perf-conv9b.log`).

## Platform and documentation checks (T029)

- **Windows (Vulkan, RTX 4070)**: `script/validate_gpu.sh` on the final state: 472 tests in 85 suites passed, including
  the golden frame backend agreement suite (`.build-tools/gi009-gpu-final2.log`, before the review fixes and the noise
  fixes). The run before the sun trace moved passed with the same count (`.build-tools/gi009-gpu-full.log`). On the final
  code, after both, 473 tests in 85 suites passed (`.build-tools/gi009-gpu-final4.log`); after the sun history and
  ball-rim fixes, 474 tests in 85 suites pass, including the backend agreement suite (`.build-tools/gi009-gpu-final5.log`). After the convergence tasks T031 to T039, 477 tests in 85 suites pass
  (`.build-tools/gi009-gpu-final6.log`), and again after both rounds of review fixes (`.build-tools/gi009-gpu-final7.log`,
  `.build-tools/gi009-gpu-final8.log`). After T034, 479 tests in 85 suites pass, including the backend agreement suite
  (`.build-tools/gi009-gpu-final10.log`); after the third review fixes, 481 (`.build-tools/gi009-gpu-final12.log`).
- **macOS (Metal) and Linux (Vulkan)**: blocked; no such hardware is available locally. The article marks both as
  enabled and not yet verified.
- **Studio agent contract**: regenerated with `Editor/scripts/export-web-agent-contract.py` after the debug views were
  added and again after the surface cache gained `pipelinesReady`; `--check` reports the contract current.
- **Offline documentation**: `Editor/scripts/update-offline-documentation.py --check` verifies 55 guides.
- **DocC**: `docc convert --analyze` of the article catalogue reports no warnings or errors. Generating the whole
  combined documentation on Windows is blocked: the plugin run stops with Windows file-system errors ("The file name
  is invalid", then a failed move of the archive) that do not concern this article (`.build-tools/gi009-docc.log`).
