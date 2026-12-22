# Tasks: Dynamic Global Illumination, Milestone 2

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/public-api.md](contracts/public-api.md)

Tests are mandatory. For each behavior record Red, then Green, then Refactor with
`python script/check_contribution.py tdd --task 013-dynamic-gi-surface-cache`. A compile error or a
missing GPU is not Red. Register new files with `scope` before editing them. No commits without
authorization.

## Phase 0: Base

- [x] T001 Commit Milestone 1 on `009-dynamic-global-illumination` (needs the human's request), create `013-dynamic-gi-surface-cache` from it and register the paths listed in `specs/013-dynamic-gi-surface-cache/plan.md`. **Gate**: do not continue on a dirty tree

## Phase 1: Foundational, bound the CPU path (FR-211, Decision 5)

- [x] T002 Write failing tests in `Tests/AdaEngineTests/SceneDistanceField3DTests.swift` for range culling with hysteresis, delayed release, unchanged placement sets, range uploads of mesh data and the union over several views
- [x] T003 Cull and hold placements in `Sources/AdaCorePipelines/CorePipelines/MeshVisibility3D.swift` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/MeshDistanceFieldRegistry3D.swift`
- [x] T004 Append completed fields without repacking loaded data (the cull of T003 already bounds the work that skipping unchanged sets would save; measured in T005) in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceField3D.swift` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceFieldResources3D.swift`
- [x] T005 Add the many-instances and many-unique-meshes cases to `Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift` and record SC-206 in `specs/013-dynamic-gi-surface-cache/quickstart.md`
- [x] T006 Write the failing format proof (write and read back `rgba_16f` and `rgba8` volumes, linear sampling of `rgba_16f`) in `Tests/AdaRenderTests/SAGAVolumeFormatTests.swift`. **Gate**: if it cannot pass on Vulkan, stop and return to the specification

## Phase 2: User Story 4, existing projects look as before (P1)

**Independent test**: golden scenes and the Milestone 1 off path.

- [x] T007 [US4] Extend the off path assertion (no cache resources, no new pass, unchanged pixels) in `Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift`
- [x] T008 [US4] Add `contributesLight` and decoding tests in `Tests/AdaEngineTests/GlobalIllumination3DSettingsTests.swift` and implement it in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift`, per data-model.md `Lights.emission`

## Phase 3: User Story 1, a closed room stays dark under the sun (P1)

**Independent test**: the closed room under the default sun.

- [x] T009 [US1] Write failing GPU tests for the closed room under the default sun, wall removal, a light that also casts shadow maps and an opted-out occluder in `Tests/AdaEngineTests/Render3DSurfaceCacheTests.swift`
- [x] T010 [US1] Add the directional visibility trace to `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` and bind the level volumes in `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift`, per data-model.md `Lights.directional`. Take the smaller of shadow map and field. Apply the Phase 5 gate of the plan

## Phase 4: User Story 2, light bounces (P1) and User Story 3, emitters (P2)

**Independent test**: the room fixtures of the specification.

- [x] T011 [US2] Write failing tests for surface data shape, bounds, damaged files, thumbnails and cache reuse in `Tests/AdaAssetsTests/MeshSurfaceDataTests.swift`, citing data-model.md `MeshSurfaceData.version`, `MeshSurfaceData.resolution`, `MeshSurfaceData.colour`, `MeshSurfaceData.emission`, `MeshSurfaceData.key`, `MeshSurfaceData.fileSize`
- [x] T012 [P] [US2] Capture the colour thumbnail in `Sources/AdaRender/Texture/Texture2D.swift` per research.md R2
- [x] T013 [US2] Implement the format and builder in `Sources/AdaAssets/DistanceFields/MeshSurfaceData.swift`, `Sources/AdaAssets/DistanceFields/MeshSurfaceDataBuilder.swift` and `Sources/AdaAssets/DistanceFields/MeshDistanceFieldCache.swift`, per data-model.md `MeshSurfaceData.sharedBytes`
- [x] T014 [US2] Write failing tests for light selection, budgets, reasons, brick scheduling and release in `Tests/AdaEngineTests/SurfaceCache3DTests.swift`, citing data-model.md `SurfaceCache.brickBudget`, `SurfaceCache.memoryBytes`, `Lights.directional`, `Lights.local`, `Lights.reason`
- [x] T015 [US2] Carry material colour and surface data through the registry in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/MeshDistanceFieldRegistry3D.swift` and compose albedo and emission volumes in `Sources/AdaCorePipelines/Assets/Shaders/surface_cache_material_3d.wesl`, per data-model.md `SurfaceCache.albedo`, `SurfaceCache.emission`
- [x] T016 [US2] Implement the cache volumes and resources in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCacheResources3D.swift` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCache3D.swift`, per data-model.md `SurfaceCache.levels`, `SurfaceCache.radiance`, `SurfaceCache.history`
- [x] T017 [US2] Write failing GPU tests for the sun patch, ceiling brightening, red wall bleeding, convergence, moving sun, a moving point light, an emissive panel and an emissive mesh that leaves the range in `Tests/AdaEngineTests/Render3DSurfaceCacheTests.swift`
- [x] T018 [US2] Implement light injection, visibility, feedback and blending in `Sources/AdaCorePipelines/Assets/Shaders/surface_cache_light_3d.wesl` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCacheLights3D.swift`
- [x] T019 [US2] Extend the trace, history and filter for radiance in `Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_3d.wesl`, `Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_filter_3d.wesl` and `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift`, per data-model.md `Indirect.target`, `Indirect.clamp`
- [x] T020 [US2] Add the indirect light to diffuse in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` and `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift`
- [x] T021 [US2] Suppress screen-space GI and dynamic irradiance probes per camera in `Sources/AdaCorePipelines/CorePipelines/ScreenSpaceGI3D.swift` and `Sources/AdaCorePipelines/CorePipelines/DynamicIrradiance3D.swift`, with a test, per data-model.md `Indirect.suppresses`

## Phase 5: User Story 5, status and debug views (P2)

**Independent test**: select each view and read status.

- [x] T022 [US5] Write failing tests for the new status fields, reasons, suppression and the fallback reason of a device that cannot run the cache (FR-212) in `Tests/AdaEngineTests/SceneDistanceField3DTests.swift`
- [x] T023 [US5] Report the fields of data-model.md `Status additions` and the new fallback reasons in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift` and `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift`
- [x] T024 [US5] Add the three debug views in `Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl` with pixel assertions in `Tests/AdaEngineTests/Render3DSurfaceCacheTests.swift`

## Final Phase: delivery

- [x] T025 [P] Update `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md` for sun shadows, bounced light, emitters, debug views and limits, replacing the note about the default sun
- [x] T026 Extend the room example of the article with a coloured wall and a sun patch; build and run it
- [x] T027 [P] Add the CHANGELOG entry in `CHANGELOG.md`
- [x] T028 Add the cache benchmark case to `Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift` and record SC-203 and SC-204 in `specs/013-dynamic-gi-surface-cache/quickstart.md`
- [x] T029 Run GPU validation on Windows; collect macOS and Linux evidence or report them blocked; check the Studio agent contract with `Editor/scripts/export-web-agent-contract.py`; generate DocC and check offline documentation
- [ ] T030 Run `$speckit-converge`, then the full review profile and an independent review of the final state

## Dependencies

T001 → everything. T002 → T003 → T004 → T005. T006 blocks T014 → T016 → T018. T007 and T008 precede
T009 → T010. T011 → T012 → T013 → T015 → T016. T017 follows T010 and T016, then T018 → T019 → T020 → T021.
US5 follows T020. Delivery follows the stories.

## Parallel work

- Phase 1 (T002 to T005) is independent of the format proof (T006).
- T012 can run beside T011 and T013; T025 and T027 can be written beside T028.

## Delivery order

Phase 0 and 1 first, because they bound the path that everything else extends. Then US1, because the cache must
not store light that never arrived. Then US2 with the first visible bounce, then US3 emitters, then US5.

## Phase 6: Convergence

Each task below needed the human's decision: implement it, or accept the gap and amend the specification. Under the
standing instruction to finish every task, T031 to T033, T035 and T037 to T039 are implemented; T034 and T036 need a
change of architecture or of the data model and wait for the human. On 2026-12-08 the human decided: implement T034 now,
with `contributesLight` defaulting to `isOccluder` when it is not given, so that existing non-occluders stay out of the
cache; approve the amended data-model.md (T036); and accept the checks that cannot run on this machine (swift-lint at
its 133 existing violations, editor-analysis on Windows, web-analysis-build without the adawebsite panels, the runner's
900 s gpu timeout with `script/validate_gpu.sh` run separately, and the macOS and Linux platform matrix) as blocked.

- [x] T031 Block every directional light of the cache with the scene field in the image, not only the primary one, or correct `sunShadowed` and the contract per FR-201 and plan: Decision 3 (partial)
- [x] T032 Update the regions that a changed light affects first, so that light leaving a region fades within the US2.3 and US3.2 frame counts beyond about 270 occupied bricks, and check the darkening in `movingPointLight` per FR-207, US2/AC3 and US3/AC2 (missing)
- [x] T033 Add placement hysteresis, unchanged-set detection and partial mesh-data upload, and the many-unique-meshes benchmark, per FR-211 and plan: Decision 5 (partial)
- [x] T034 Let an object light its neighbours without blocking light, or remove that claim from `contracts/public-api.md`, per FR-208 (contradicts). Implemented per research.md R9: a second distance volume in the scene field, with `contributesLight` following `isOccluder` until it is set; a light-only surface stores no bounced light, and runtime changes compose the bricks again (third review fixes, quickstart.md).
- [x] T035 Keep meshes whose surface data failed or exceeded its budget out of the cache and report them, per FR-203 (contradicts)
- [x] T036 Count only surface voxels in `cachedVoxels` as data-model.md defines, or amend data-model.md, per data-model: Status additions (contradicts). The human approved the amended data-model.md on 2026-12-08 in chat: `cachedVoxels` counts 512 voxels per refreshed brick, and every row marked "implementation change" is accepted.
- [x] T037 Stop gathers from reading the previous place's light until a reassigned brick is first refreshed, per FR-205 (partial)
- [x] T038 Use a sun patch and a monotonic rise in `floorPatchLightsTheCeiling`, and the 128 MiB limit of data-model.md in the memory test, per US2/AC2 and SC-204 (partial)
- [x] T039 Cache the per-placement material values and reuse the light and brick buffers between frames, per SC-203 and plan: performance (partial)
