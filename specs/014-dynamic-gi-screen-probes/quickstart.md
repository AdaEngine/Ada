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

## Evidence

- **T002, proof (Windows, Vulkan, RTX 4070)**: `SAGAComputeAtomicsTests.atomicClaimsAreUniqueAndStorageTexturesRoundTrip`
  passed: 128 invocations counted once, 40 distinct claims under the budget, `rgba16f` and `r32f` storage textures
  read back exactly, no validation errors (`.build-tools/gi009-room-atomics.log`). The gate of plan Phase 1 is
  passed. It is a capability check, not behaviour: it has no Red.
- **T003 to T005, rasterised normals (Windows, Vulkan, RTX 4070)**: Red: the coarse sphere's traced normals were up to
  18.1 degrees off the analytic normal (rebuilt from depth, flat per facet; `.build-tools/gi009-room-normals-red.log`).
  Green with the prepass normals; the skinned cube's normals follow its 35-degree pose within 2 degrees. After the
  split into `directional_visibility_3d.wesl`, `global_illumination_trace_3d.wgsl` and the filter's resolve, the
  Milestone 1 and 2 suites and the normal tests pass: 39 tests in 4 suites (`.build-tools/gi009-room-t005b.log`).
  A first run bound every module binding in every pass; SAGA requires exactly the bindings the linked shader keeps,
  so each pass now binds its own set.

- **T008, Red (GPU)**: `Render3DScreenProbeTests` recorded failing as expected: US3.2 correlation 0.08 and FR-303
  without counters; the other five passed already (guards for Phase 3).
- **T009-T012, Phase 3 (Windows, Vulkan, RTX 4070)**: probes placed, traced (64 cosine-distributed rays per probe,
  one per texel above the plane at least), filtered (R6), projected and evaluated in `flat3d.wesl`; the four-cone
  gather, its textures and `sky_visibility_3d.wesl` are removed. `.build-tools/gi009-room-p4.log`: 40 of 44 GI tests
  passed. Two fixes followed (`.build-tools/gi009-room-p5.log`): the temporal clamp takes its range from the traced
  light of the neighbourhood instead of the filtered light, because a sky opening that few rays find was clamped
  away in every frame that missed it (the skylight test read 0.44 to 0.50 of the geometric shares); the probe cone
  is Milestone 2's 0.05 instead of one texel. After them `skyVisibilityView`, `skylight` and FR-303 pass.
  - **Open, gate of Phase 3**: `ballOnThinFloor` reads 0.85 against at most 0.2. The ball's underside is dark
    (0 to 9 of 255); the bright pixels are the two rows of ground just below its silhouette, within a few
    centimetres of the contact, which take the light of ground probes a tile away. Returned to the human, who
    decided on 2026-12-08 to narrow the test's window to the ball's own pixels (rows 306 to 312, columns 314 to
    326) and to document the smeared contact occlusion in the article's limitations.
  - **Open**: US3.2 correlation 0.27 against 0.5. Without per-frame noise the stripes show where direct sun reaches
    the wall; at the sampled column the bounced light's L1 term changes the stripes by 1 to 2 of 255, near the
    remaining frame-to-frame noise. Phases 4 and 5 lower that noise.
- **T013, T014, guided rays (Windows, Vulkan, RTX 4070)**: `guidedRaysFlickerLess` in
  `Render3DScreenProbeTemporalTests.swift`, with `ScreenProbeTuning3D` switching the guiding off in the render world.
  Order deviation: R5 was written before the test, so Red was recorded with the trace ignoring the history. Two
  unguided runs flickered 0.00950 and 0.00948; guided 0.00892 against 0.00950, so the check is guided below 0.97 of
  unguided over 16 consecutive frames. Red: guided 0.00906 against 0.00881; Green recorded. The history lookup
  moved to `screen_probe_previous.wgsl`, shared by the trace and the temporal pass.
- **T015 to T018, filters (Windows, Vulkan, RTX 4070)**: T017 and T018 were implemented in Phase 3, so Red was
  recorded against disabled filters (order deviation). T015 Red, spatial filter and temporal blend off: the still
  camera's wall changed by 0.013 more than 2% between frames (the row check passes without the filters; the
  probes' interpolation keeps it smooth). T016 Red, clamp off and camera cuts not detected: the roof's sky light
  made 0.85 of its change in six frames, and no frame after a 20 m jump dropped every history. Green recorded for
  both. The first camera-cut test, between two rooms 60 m apart, passed without cut detection because the plane
  test already rejects those probes; it was replaced by a jump over a flat ground, which only the cut rejects. The
  first frame after a 60 m jump is not compared for light: the field around the new position is still building.
  - **Phase 5 gate**: the indirect light of the roof change made 0.45 and 0.77 of its change in six frames; the
    surface cache it reads made 0.11 and 0.32. The human decided on 2026-12-09 that SC-306 measures the probes' own
    delay against the cache for indirect light (spec.md amended and approved again,
    sha256 af3c35df5930da0669596b6f1f87a1f653691489c46b4bff4db946b2fd237d83).
- **T025, T026 (unit)**: Red and Green recorded for `screenProbeViewAndSnapshotFields`; the first Red's
  `!= nil` on an optional of an enum with a `none` case was a defect of the test, replaced by a raw-value check and
  recorded Red again against the code without the case and fields.

- **T019, T020, filtered cache lookups (Windows, Vulkan, RTX 4070)**: the US1.3 test (a wall lit only by a green
  floor's bounce; rows 140, 200, 260: largest step between neighbours at most 0.02) passed before R8 was applied,
  so no Red could be recorded: the probes' 64 rays and the spatial filter already hide the cache voxels in this
  scene. R8 was implemented as planned; the Phase 6 gate (US1.3) passes, and the full GI suites passed with it
  except US3.2 (below). Recorded as a TDD exception for review.
- **T021, T022, sun shadow rule**: Red with R9 off: the lit ground within eight pixels of the shadow map's shadow
  kept 1.019 of its light against 1.044 on the far ground (2.4% darker; the check allows 1.5%). The field-only
  cases (beyond the last cascade, a light without shadow maps) passed before and after, because the field already
  decides there. Green recorded: the fringe is 0.8% darker than the far ground.
- **T023, T024, dimmed reflections**: Red with R10 off: the closed room's glossy floor reflected 1.0, the limit is
  0.1 of the open case. The first open case removed only the roof and reflected 0.005, because a floor seen at a
  glance reflects the far wall; the open case keeps only the floor. Green recorded; US4.2 (method off unchanged)
  passes before and after.
- **T027, off path and temporal upscaling**: the off-path test now also checks that no probes exist before and
  after the method runs (passes; the first version read a stale copy of the views value). At render scale 0.75 with
  portable temporal upscaling, US1.1, US1.2 row, US1.3, US2.1, US2.2, US3.1 and US3.3 pass; SC-305 (still camera)
  fails by one pixel: at (232, 272) the wall changed from 0.0897 to 0.0947, 0.00055 beyond the allowed 2% plus one
  output step, on one of about 3,700 wall pixels in three frame pairs. Open for the human.
- **US3.2 (normal-mapped wall)**: correlation 0.24 with R8; the human chose to try to improve it. Forcing the probe
  evaluation's normal up, down or into world-space stripes changed the wall's light strongly, so the probes follow a
  tilted normal; the `.normals` debug view showed the normal map tilting the normal by about 1.6 degrees instead of
  40, with the method on or off. Cause: `cotangentFrame` in `flat3d.wesl` normalised the frame with a floor of 1e-6
  on the squared lengths, while the products of screen derivatives on a wall a few metres away are about 1e-10, so
  the frame was shortened about forty times for every mesh without authored tangents. With the floor at 1e-30 the
  map tilts by about 33 degrees. Red (floor 1e-6, correlation 0.217) and Green recorded with
  `.build-tools/gi009-tdd/us32.json`. No golden frame changed (full run below). Recorded in CHANGELOG as a fix.
- **FR-304 after R8 and the frame fix**: the guided rays' benefit fell from 6% to 2.6 to 3%, so the 3% margin of
  T013 failed in two of three runs. The human decided on 2026-12-09 to measure over 48 frames with a 1.5% margin
  (five times the 0.3% run-to-run spread); three repeated runs passed (`.build-tools/gi009-room-gd1.log` to `-gd3`).
- **T031, full GPU validation (2026-12-09, Windows, Vulkan, RTX 4070, `.build-tools/gi014-validate-gpu.log`)**:
  `script/validate_gpu.sh` ran 503 tests in 86 suites; 502 passed, including every golden frame, the Milestone 1 and
  2 suites, US4, Decision 5 and US5.2 at render scale 0.75; FR-304 failed by 0.05% of its old margin, which the
  decision above resolved. macOS (Metal) and Linux (Vulkan) are blocked: no such machine is available here.

## Budgets

## Budgets

- **SC-303**: total dynamic GPU time in the Milestone 2 benchmark scene at 1920x1080, release, at most 4.5 ms
  median; record the probe passes separately.
- **SC-304**: memory added over the 013 commit at most 64 MiB per view (plan, Budgets); record the snapshot's
  `memoryBytes` and `probeMemoryBytes`.
- **Result (T030, 2026-12-09, RTX 4070, Windows, release, 1920x1080, 180 frames, `.build-tools/gi009-perf-m3.md`
  and `-m3b.md`)**: off 1.651 and 1.666 ms median GPU, dynamic 5.805 and 5.654 ms: **4.15 and 3.99 ms added
  (SC-303 met)**. The `globalIllumination` sample (surface cache, probes, sun trace) 2.56 and 2.51 ms; the main
  geometry pass, which evaluates the probes and dims reflections, 2.26 and 2.23 ms against 0.98 and 0.99 off.
  Memory 258,141,932 bytes against 249,128,668 for the 013 commit: **8.6 MiB added (SC-304 met)**; the probes hold
  29,749,264 bytes (28.4 MiB) of it at 1920x1080, and the removed four-cone textures freed the rest.

## Example and documentation

- The article's room example is rerun on the final code and its output recorded.
- The walk-through demo (`.build-tools/gi-walk`) is captured at the same poses before and after: still room, sphere,
  thin column, glossy floor; captures go to `.build-tools/shots/gi014/`.
- DocC analysis of the article and `Editor/scripts/update-offline-documentation.py --check`.

### Results (T028, T029, 2026-12-09, Windows, Vulkan, RTX 4070)

- The article's complete example was built from the article's text as a temporary executable target of the demo
  package and run for 45 seconds on the final code (`.build-tools/gi014-example-run.log`): `active dynamic`, pending
  meshes falling from 7 to 0 while 4 meshes become represented, 65536 cached voxels, 1 light, 219 MiB at its window
  size. The temporary target was removed.
- Demo captures, Milestone 2 build of 2026-12-08 (`before-*`) and the final code (`after-*`), same poses, lights
  still, in `.build-tools/shots/gi014/`; side by side in `compare-hallA.png`, `compare-hallB.png` (thin column),
  `compare-ball.png` (sphere outdoors) and `compare-hallA-indirect.png`; the probe view in `after-hallB-probes.png`.
  The sun shadow of the ball loses its soft field fringe, the faceted sphere in hall A is lit smoothly and its grey
  contact disc is gone; the column's light on the ceiling of hall B stays. The demo has no glossy floor; the glossy
  floor is shown by the GPU test captures `gi014-glossy-closed.png` and `gi014-glossy-open.png`, copied there.
- The new demo build crashed in `swiftCore.dll` in three of five runs while the Ada Studio installation came first on
  `PATH` and supplied its own Swift runtime; with the toolchain's 6.3.1 runtime first, every run passed. This is an
  environment mismatch of the demo, not of the engine.
- `Editor/scripts/update-offline-documentation.py` regenerated the catalogue; `--check` verified 55 offline guides.
  `agent-contract.json` names no debug views or article text, so it is unaffected.

## Validation and review (T031, T032), 2026-12-09

- **Runner review profile** (`check_contribution.py run --stage review`, report in
  `.build-tools/contribution/tasks/014-dynamic-gi-screen-probes/`, Windows 11, Swift 6.3.1, RTX 4070):
  - Passed: git-diff, content, secrets, python-lint, python-analysis, python-tests, swift-build, swift-analysis,
    editor-build, web-tests, web-localization, offline-docs.
  - Native agent contract: `Core3DPlugin.swift` and other engine sources it fingerprints changed, so it was
    re-exported from a Studio built from this tree (`export-web-agent-contract.py --studio`, then `--check` passes).
  - swift-lint blocked: 84 violations, none on a line this task changed; the two it introduced (a type name over
    40 characters, a force unwrap) were fixed (`ActiveGIDepthNormal3DPass`, guarded counter buffer).
  - swift-tests failed: 3612 of 3613 passed; `AdaScriptNativeImportTests` failed because clang could not find its
    temporary C file. Unrelated to this task.
  - editor-tests failed: Studio UI tests (`AdaEngineStyleUITests`, `EditorAgent*`, `EditorAchievementTests`); this
    task changes no Editor Swift source; the same suites fail on `main`.
  - web-analysis-build blocked: needs the adawebsite cloud panels, which are not built on this machine.
  - gpu: the runner's check timed out; `script/validate_gpu.sh` run on its own passed 502 of 503 (see T031 above),
    and FR-304, the one failure, passed three times after the human's decision.
  - runtime-smoke and platform-matrix blocked: macOS (Metal) and Linux (Vulkan) machines are not available.
- **Independent review** (`adaengine-review`, separate subagent): no blocking defects. Fixed: the public
  `screenProbeCounters(for:)` and the snapshot probe fields are now asserted in `offPath` (passed,
  `.build-tools/gi009-room-off2.log`); the article's memory figure is 50 MiB (not 53); `ScreenProbeSet3D` states
  why it is `@unchecked Sendable`; T021's file name corrected. Left for the human: a pointer from 013 spec.md to
  Decision 5 (a spec change), and three nits: clamp the 16-bit extra-probe slots above about 8K render width,
  reuse the probe weights for reflection visibility instead of a second evaluation, remove the unused
  `encodeNormal` in `global_illumination_trace_3d.wgsl`.
- **Human decision (2026-12-09)**: the human accepted the environment-blocked and unrelated failing checks above
  (runner gpu timeout, web-analysis-build, runtime-smoke, platform-matrix, editor-tests, the AdaScript native-import
  test, pre-existing SwiftLint violations) as blocked for T031. They remain open for CI or other machines to
  confirm; none is recorded as passed.

## Review nits fixed (2026-12-09)

- **Extra-probe slots**: `ScreenProbeGrid3D` clamps the extra budget to 65,536 and to the probes a 16,384-texel
  atlas holds (data-model.md). Red (budget 101,400 at 9600x5400, atlas 19,016 texels high) and Green recorded with
  `.build-tools/gi009-tdd/slots.json` (`ScreenProbes3DTests.largeViewsStayAddressable`).
- **One probe evaluation per fragment**: `screen_probe_common.wgsl` splits `screenProbeLight` into
  `screenProbeWeights` and `screenProbeIrradiance`; the main pass keeps the weights and the reflection reads only the
  sky channel through `screenProbeSky`. A refactor with the same arithmetic; covered by US4.1/US4.2 and the goldens.
  The struct's fields avoid the name `probes`, which the WESL linker confused with the place pass's binding.
- **Removed** the unused `encodeNormal` from `global_illumination_trace_3d.wgsl`.
- `script/validate_gpu.sh` after the three changes: 503 tests in 86 suites passed
  (`.build-tools/gi014-validate-gpu2.log`, Windows, Vulkan, RTX 4070).

## Follow-up validation for resolved light and CORTAO

Windows, SAGA Vulkan, RTX 4070, Swift 6.3.1. The filtered 71-test run had one failure at temporal render scale 0.75.
When all half-resolution surface comparisons rejected the taps, the new full-sky fallback brightened a crease in a
closed room. The nearest resolved sample now provides the fallback. The follow-up GPU run passed all three tests:
`storiesHoldWithTemporalUpscaling`, `columnAgainstSkyDoesNotTakeBackgroundLight`, and
`cortaoHoldsHistoryWhileTurning`. The final log is `.build-tools/gi009-codex-final.log`.

In the two halls, the share of occluded pixels more than 12 of 255 steps from the settled frame fell from 23.55% to
5.32% at the same camera pose immediately after a turn. In the front-facing column fixture, the two silhouette
pixels that read 196 of 255 in the indirect lighting debug image now read zero, matching the shaded centre.

The 180-frame release run at 1920x1080 recorded median GPU times of 1.667 ms off and 4.921 ms dynamic. That is
3.254 ms added, using the same delta as the earlier SC-303 report. Memory was 299,613,932 bytes, 48.15 MiB above
the 013 baseline and within SC-304's 64 MiB increase. `dynamicGlobalIlluminationBudgets` still fails its existing
256 MiB total-memory assertion. The timing report is `.build-tools/gi009-codex-perf-final.md` and the assertion
is in `.build-tools/gi009-codex-perf-final.log`.
