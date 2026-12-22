# Tasks: Dynamic Global Illumination, Milestone 3

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/public-api.md](contracts/public-api.md),
[quickstart.md](quickstart.md)

Tests are mandatory. For each behavior record Red, then Green, then Refactor with
`python script/check_contribution.py tdd --task 014-dynamic-gi-screen-probes`. A compile error or a
missing GPU is not Red. Register new files with `scope` before editing them. No commits without
authorization. After every phase the Milestone 1 and 2 GPU suites must pass (FR-313).

## Phase 0: Base

- [x] T001 Register the paths of plan.md "Project Structure" on `013-dynamic-gi-surface-cache` (human decisions of plan.md: one GI branch, budgets read literally)

## Phase 1: Foundational, proof (spec assumption)

- [x] T002 Write the GPU proof in `Tests/AdaRenderTests/SAGAComputeAtomicsTests.swift`: one compute pass claims slots with `atomicAdd` on a storage buffer and writes `rgba_16f` and `r32f` storage textures; read back and compare. **Gate**: if it cannot pass on Vulkan, stop and return to the specification

## Phase 2: Rasterised normals (FR-302, Decision 2)

**Independent test**: a sphere's half-resolution normals and the Milestone 1 and 2 suites.

- [x] T003 [US3] Write failing tests in `Tests/AdaEngineTests/Render3DScreenProbeTests.swift` (a suite nested under `Render3DGPUTests`): the prepass normal of a sphere matches its analytic normal within 2 degrees away from the silhouette; a skinned mesh's normals follow its pose
- [x] T004 [US3] Add `ADA_DEPTH_NORMAL` to `Sources/AdaCorePipelines/Assets/Shaders/directional_shadow_3d.wesl` and `Sources/AdaCorePipelines/CorePipelines/RenderPipelines3D/GlobalIlluminationDepthNormal3DPipeline.swift`, select it in `Sources/AdaScene/3D/Model3DPlugin.swift` and allocate the normal target in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift`, per data-model.md "Half-resolution surfaces"
- [x] T005 [US3] Move the directional lights to `Sources/AdaCorePipelines/Assets/Shaders/directional_visibility_3d.wesl` (sun in the alpha of the lights texture) using the prepass normals, and weigh the upsample in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` by normal and distance; move `cone`, `levelAt` and the field reads to `Sources/AdaCorePipelines/Assets/Shaders/global_illumination_trace_3d.wesl`

## Phase 3: User Story 3, indirect light follows surface detail (P1), probes without history

**Independent test**: sphere, normal-mapped wall, thin column, ball on a thin floor.

- [x] T006 [US3] Write failing unit tests in `Tests/AdaEngineTests/ScreenProbes3DTests.swift` for tile counts, extra budget, probe memory, resize and release, citing data-model.md "Probe grid" and "Probe light"
- [x] T007 [US3] Implement the grid and resources in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/ScreenProbes3D.swift` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/ScreenProbeResources3D.swift`
- [x] T008 [US3] Write failing GPU tests in `Tests/AdaEngineTests/Render3DScreenProbeTests.swift` for the sphere (SC-308), the thin column (SC-307), the normal-mapped wall (US3.2), probes at a depth break (FR-303) and a pixel beyond the field's range that keeps the Milestone 1 behaviour (edge case)
- [x] T009 [US3] Implement placement with extra probes in `Sources/AdaCorePipelines/Assets/Shaders/screen_probe_place_3d.wesl` per research.md R3
- [x] T010 [US3] Implement the probe trace in `Sources/AdaCorePipelines/Assets/Shaders/screen_probe_trace_3d.wesl` per research.md R4, with cosine-distributed rays
- [x] T011 [US3] Project to spherical harmonics and integrate in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` with the weights and fallback of research.md R7; bind the probe textures in `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift`
- [x] T012 [US3] Remove the four-cone gather (`sky_visibility_3d.wesl`, the sky and bounce textures, `sky_visibility_filter_3d.wesl` where unused) and encode the probe passes from `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift`; keep `ballOnThinFloor` and every Milestone 2 test passing

## Phase 4: Guided rays (FR-304)

- [x] T013 [US1] Write a failing GPU test in `Tests/AdaEngineTests/Render3DScreenProbeTests.swift`: in a room lit by a small sun patch, the frame-to-frame variation of the probe light after 16 frames is below that of uniform rays at the same ray count
- [x] T014 [US1] Implement the refinement of research.md R5 in `Sources/AdaCorePipelines/Assets/Shaders/screen_probe_trace_3d.wesl`

## Phase 5: User Story 1, clean on a still view, and User Story 2, prompt response (P1)

**Independent test**: still room metrics and the roof and occluder changes.

- [x] T015 [US1] Write failing GPU tests for SC-305 (frame to frame, along a row) in `Tests/AdaEngineTests/Render3DScreenProbeTests.swift`
- [x] T016 [US2] Write failing GPU tests for SC-306 (roof removed and returned, moving occluder, fast camera turn, sun field within four frames) and a camera cut that drops the history without wrong light (edge case, research.md R13)
- [x] T017 [US1] Implement the spatial filter in `Sources/AdaCorePipelines/Assets/Shaders/screen_probe_filter_3d.wesl` per research.md R6
- [x] T018 [US2] Implement reprojection, validation, clamp and rejection counting in `Sources/AdaCorePipelines/Assets/Shaders/screen_probe_history_3d.wesl` per research.md R6 and R13; apply the Phase 5 gate of the plan

## Phase 6: Filtered cache lookups (FR-308)

- [x] T019 [US1] Write a failing GPU test for a wall lit only by bounce from a coloured surface (US1.3) in `Tests/AdaEngineTests/Render3DScreenProbeTests.swift`
- [x] T020 [US1] Filter `cachedRadiance` in `Sources/AdaCorePipelines/Assets/Shaders/global_illumination_trace_3d.wesl` per research.md R8; apply the Phase 6 gate of the plan

## Phase 7: Decision 5 and User Story 4, reflections (P2)

- [x] T021 Write failing GPU tests in `Tests/AdaEngineTests/Render3DScreenProbeLightingTests.swift`: no field fringe around a shadow-map shadow, field shadow beyond the last cascade and for a light without shadow maps
- [x] T022 Apply the sun shadow rule of research.md R9 in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl`
- [x] T023 [US4] Write failing GPU tests for the glossy floor in the closed and open room and the method off (US4.1, US4.2)
- [x] T024 [US4] Dim the environment reflection per research.md R10 in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl`

## Phase 8: User Story 6, the developer can see the probes (P2), and User Story 5 (P1)

- [x] T025 [US6] Write failing tests for `.screenProbes` decoding, the snapshot fields and `screenProbeCounters(for:)` in `Tests/AdaEngineTests/GlobalIllumination3DSettingsTests.swift` and `Tests/AdaEngineTests/Render3DScreenProbeTests.swift`, citing data-model.md "Statistics"
- [x] T026 [US6] Implement the statistics and counters in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift` and `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift`, and the probe view in `Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl` per contracts/public-api.md
- [x] T027 [US5] Extend the off-path test (no probe resources, unchanged pixels) in `Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift` and add the temporal upscaling 0.75 case for the US1 to US3 checks (US5.2)

## Phase 9: Polish and validation

- [x] T028 Update `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md` (gather, probe view and status, sun rule, dimmed reflections, changed limits), `CHANGELOG.md`, and regenerate the offline catalogue and, if affected, `Editor/WebUI/assets/agent-contract.json`
- [x] T029 Rerun the article's room example; capture the walk-through demo before and after into `.build-tools/shots/gi014/`; record in `specs/014-dynamic-gi-screen-probes/quickstart.md`
- [x] T030 Run the release benchmark on a quiet machine and record SC-303 and SC-304 in `specs/014-dynamic-gi-screen-probes/quickstart.md`, per plan.md "Budgets"
- [x] T031 Run `script/validate_gpu.sh`, DocC analysis, the offline documentation check and the runner review profile; record platform evidence and blocked platforms
- [x] T032 Independent review with `.agents/skills/adaengine-review/SKILL.md` in a separate context; fix findings and repeat affected checks

## Dependencies

Phase 0 and 1 gate everything. Phase 2 precedes Phase 3 (the probes need the normals). Phases 4 to 7 depend on
Phase 3 and may proceed in that order; Phase 8 needs the counters of Phase 5. Phase 9 is last.
