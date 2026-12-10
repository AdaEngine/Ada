# Tasks: Dynamic Global Illumination, Milestone 1

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/public-api.md](contracts/public-api.md),
[quickstart.md](quickstart.md)

Tests are mandatory. For each behavior record Red, then Green, then Refactor with
`python script/check_contribution.py tdd --task 009-dynamic-global-illumination`. A compile error or a
missing GPU is not Red. Register new files with `scope` before editing them. No commits without
authorization.

## Phase 1: Setup

- [x] T001 Register the paths listed in `specs/009-dynamic-global-illumination/plan.md` and confirm the baseline of `Tests/AdaEngineTests/GoldenFrames/saga` with `script/validate_gpu.sh` before any source change

## Phase 2: Foundational (blocks all stories)

- [x] T002 Write the failing volume write and readback test in `Tests/AdaRenderTests/SAGAVolumeTextureTests.swift`
- [x] T003 Add `depth` to `Sources/AdaRender/Misc/TextureDescriptor.swift` and pass it through `Sources/AdaRender/Backends/SAGA/SAGAGPUTexture.swift`. **Gate**: if the test cannot pass on Vulkan, stop and return to the specification
- [x] T004 Write failing tests for format limits, accuracy, open meshes, non-uniform and mirrored scale, reuse across runs, rebuild after a geometry change and damaged files in `Tests/AdaAssetsTests/MeshDistanceFieldTests.swift`, citing data-model.md `MeshDistanceField.version`, `MeshDistanceField.resolution`, `MeshDistanceField.voxelSize`, `MeshDistanceField.bounds`, `MeshDistanceField.range`, `MeshDistanceField.samples`, `MeshDistanceField.key`, `MeshDistanceField.fileSize`, `MeshDistanceField.sourceTriangles`
- [x] T005 [P] Implement the format and validation in `Sources/AdaAssets/DistanceFields/MeshDistanceField.swift` per data-model.md `MeshDistanceField.version`, `MeshDistanceField.resolution`, `MeshDistanceField.voxelSize`, `MeshDistanceField.bounds`, `MeshDistanceField.range`, `MeshDistanceField.samples`
- [x] T006 Implement the builder in `Sources/AdaAssets/DistanceFields/MeshDistanceFieldBuilder.swift` per data-model.md `MeshDistanceField.sourceTriangles`
- [x] T007 Implement the bounded disk cache in `Sources/AdaAssets/DistanceFields/MeshDistanceFieldCache.swift` per data-model.md `MeshDistanceField.key`, `MeshDistanceField.fileSize`

## Phase 3: User Story 2, existing projects look as before (P1)

**Independent test**: old scenes decode, resolve to off, allocate nothing and match references.

- [x] T008 [US2] Write failing tests for decoding, resolution order and path tracing precedence in `Tests/AdaEngineTests/GlobalIllumination3DSettingsTests.swift`
- [x] T009 [US2] Add the types of `contracts/public-api.md` in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift` and the properties in `Sources/AdaCorePipelines/CorePipelines/Environment3D.swift`, per data-model.md `LightingMethod.camera`, `LightingMethod.project`, `LightingMethod.debugView`, `Occluder.isOccluder`
- [x] T010 [US2] Register and extract the project default and occluder component in `Sources/AdaCorePipelines/CorePipelines/Core3DPlugin.swift`
- [x] T011 [P] [US2] Add the scene load and save test in `Editor/Tests/AdaEditorTests/EditorGlobalIlluminationSceneTests.swift`
- [x] T012 [US2] Add the off path assertion (no allocations, no new pass, unchanged pixels) in `Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift`

## Phase 4: User Story 1, hidden sky stops lighting interiors (P1)

**Independent test**: the room scenarios in `quickstart.md`.

- [x] T013 [US1] Write failing tests for geometry selection, opt-out, instancing, pending builds, budgets, level scrolling, dirty bricks and release on disable, resize and view removal in `Tests/AdaEngineTests/SceneDistanceField3DTests.swift`
- [x] T014 [US1] Carry the occluder choice and part eligibility through `Sources/AdaCorePipelines/CorePipelines/MeshVisibility3D.swift` and `Sources/AdaScene/3D/Model3DExtractionCache.swift`, per data-model.md `Occluder.isOccluder`
- [x] T015 [US1] Implement background building, sharing and the mesh data buffer in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/MeshDistanceFieldRegistry3D.swift`, per data-model.md `SceneDistanceField.meshDataBytes`
- [x] T016 [US1] Implement camera levels, brick updates and release in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceField3D.swift` and `Sources/AdaCorePipelines/Assets/Shaders/scene_distance_field_3d.wesl`, per data-model.md `SceneDistanceField.levels`, `SceneDistanceField.resolution`, `SceneDistanceField.voxelSize`, `SceneDistanceField.brickUpdates`, `SceneDistanceField.instances`
- [x] T017 [US1] Write failing GPU tests for the closed room, wall removal, camera travel, runtime edits, thin walls and baked light, plus the assertion that a blended surface keeps unattenuated sky light, in `Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift`
- [x] T018 [US1] Implement tracing and history in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift` and `Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_3d.wesl`
- [x] T019 [US1] Add the graph node in `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift` and order it before the main pass in `Sources/AdaCorePipelines/CorePipelines/Core3DPlugin.swift`
- [x] T020 [US1] Add the visibility shader variant in `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl`, `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift`, `Sources/AdaCorePipelines/CorePipelines/RenderPipelines3D/PBR3DPipeline.swift` and `Sources/AdaCorePipelines/CorePipelines/RenderPipelines3D/ShaderGraph3DPipeline.swift`

## Phase 5: User Story 3, status and debug views (P2)

**Independent test**: supported and unsupported configurations report what ran.

- [x] T021 [US3] Write failing tests for status, fallback reasons and pending counts in `Tests/AdaEngineTests/SceneDistanceField3DTests.swift`
- [x] T022 [US3] Report status, platform gating and GPU time in `Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift` and `Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift`, per data-model.md `LightingStatus.requested`, `LightingStatus.active`, `LightingStatus.fallbackReason`, `LightingStatus.meshCounts`, `LightingStatus.droppedInstances`, `LightingStatus.memoryBytes`, `LightingStatus.updatedBricks`
- [x] T023 [US3] Add both debug views in `Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl` with pixel assertions in `Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift`

## Final Phase: delivery

- [x] T024 [P] Write `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md` and link it from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, including thin wall, alpha test, blended surface, memory, performance and platform limits
- [x] T025 Add the complete example to the article in `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md`; build and run it (`/Demos/` is ignored by this repository)
- [x] T026 [P] Add the CHANGELOG entry in `CHANGELOG.md`
- [x] T027 Add the benchmark case to `Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift` and record SC-003, SC-004 and the camera travel frame time ratio of US1 scenario 3 in `specs/009-dynamic-global-illumination/quickstart.md`
- [ ] T028 Run GPU validation on Windows; collect macOS and Linux evidence or report them blocked; check the Studio agent contract with `Editor/scripts/export-web-agent-contract.py`; generate DocC and check offline documentation
- [ ] T029 Run `$speckit-converge`, then the full review profile and an independent review of the final state

## Dependencies

T001 → T002 → T003. T004 → T005 → T006 → T007. T008 → T009 → T010 → T012. T003, T007 and T010 block
T013 → T014 → T015 → T016 → T017 → T018 → T019 → T020. US3 follows T019. Delivery follows the stories.

## Parallel work

- The mesh field format (T004 to T007) is independent of the volume proof (T002, T003).
- T011 can run beside T012; T024 and T026 can be written beside T027.

## Delivery order

First: T001 to T012, which is safe on its own because nothing changes while the method is off. Then US1,
the first visible result, then US3. Milestone 1 is complete only when all three stories pass.
