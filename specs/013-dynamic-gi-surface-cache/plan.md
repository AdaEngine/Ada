# Implementation Plan: Dynamic Global Illumination, Milestone 2

**Branch**: `013-dynamic-gi-surface-cache` | **Date**: 2026-12-06 | **Spec**: [spec.md](spec.md)

**Input**: the approved specification, revision
`5d603d991e044fb969a2760b0a949e8fcaf2300cd50954eeebd9d27ea39e78ab`.

## Summary

Extend the Milestone 1 scene field with a camera-following surface cache (colour, emission, light), light it
with sun, local lights and emission traced through the field, let its previous light feed back so that bounces
accumulate, gather it in the existing half-resolution trace for the main pass, and shadow directional lights
with the field. First bound the Milestone 1 CPU path that the cache would otherwise multiply. Decisions and
reasons are in [research.md](research.md), entities and limits in [data-model.md](data-model.md), the public
surface in [contracts/public-api.md](contracts/public-api.md).

## Technical Context

- **Language**: Swift (tools 6.2; Windows native toolchain 6.3.1), WESL shaders.
- **Dependencies**: SAGA at the pinned revision. Existing pixel formats `rgba8`, `rgba_16f` and `r32f` are
  enough; there are no packed 11/10-bit formats. Convergence task T034 adds a second `r32f` volume per level of the
  scene field (research.md R9).
- **Storage**: derived mesh surface data next to the mesh fields in the existing bounded disk cache.
- **Testing**: Swift Testing; GPU suites nested under `Render3DGPUTests`.
- **Targets**: Windows and Linux (Vulkan), macOS (Metal). Only Windows can be validated here.
- **Budgets**: Milestone 1 plus at most 2.0 ms median GPU and 256 MiB per view in total, and 0.5 ms CPU with
  100,000 far instances on an RTX 4070 at 1920x1080 (SC-203, SC-204, SC-206).
- **Scale**: up to 16,384 represented instances, 64 MiB of mesh fields and 16 MiB of mesh surface data per
  process, up to 8 local lights and 4 directional lights in the cache.

## Constitution Check

| Rule | Status |
| --- | --- |
| Approved behavior before implementation | Passed: approval recorded for the revision above |
| Scoped changes, unrelated work preserved | The 009 working tree is uncommitted; implementation starts only after it is committed on its branch (Phase 0) |
| Red, Green, Refactor | Planned per task in [tasks.md](tasks.md) |
| User documentation with a verified example | Planned: article update and the room example |
| Studio visual rules | No Studio visual change |
| Independent review | Planned as the last task |

## Phases and gates

0. **Base.** Milestone 1 is committed on `009-dynamic-global-illumination` and this branch starts from it.
   **Gate**: without the commit, stop; a stacked branch cannot start from a dirty tree.
1. **Bound the CPU path.** Cull instances to the field range with hysteresis, skip unchanged placement sets,
   upload mesh data incrementally; many-instances and many-unique-meshes benchmarks. **Gate**: SC-206.
2. **Format proof.** Write and read `rgba16f` and `rgba8` volumes in compute on Vulkan, with linear sampling
   of `rgba16f`. **Gate**: if a first platform cannot do this, return to the specification.
3. **Mesh surface data.** Colour and emission per mesh voxel from materials. CPU only.
4. **Cache and direct light.** Colour and emission volumes, light injection of directional, local lights and
   emission, field visibility.
5. **Sun shadows in the main pass.** **Gate**: if the cost breaks the budget at full resolution, move the
   sun trace to half resolution with a bilateral upsample.
6. **Bounce accumulation and gather.** Feedback into the cache, indirect light in the trace, main pass.
7. **Suppression, status and debug views.**
8. **Documentation, example, benchmark, GPU validation, independent review.**

The 2.0 ms and 256 MiB budgets are the largest risks. Per-frame brick budget, ray count and the number of
cached levels are internal constants tuned in phases 4 to 6. The fallback for memory is to drop the cache of
the coarsest level. If the budgets cannot be met with the scenarios passing, report the measurements and
return to the specification.

## Platform evidence

- Windows: local GPU runs and `script/validate_gpu.sh`.
- macOS and Linux: not available in this checkout. A platform without pixel evidence is not claimed; Done
  stays blocked for the missing ones until their evidence arrives or the human changes the scope.

## Project Structure

New (the scope grows through the runner `scope` command as files are added):

```text
Sources/AdaAssets/DistanceFields/MeshSurfaceData.swift
Sources/AdaAssets/DistanceFields/MeshSurfaceDataBuilder.swift
Sources/AdaCorePipelines/Assets/Shaders/surface_cache_light_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/surface_cache_material_3d.wesl
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCache3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCacheLights3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SurfaceCacheResources3D.swift
Tests/AdaAssetsTests/MeshSurfaceDataTests.swift
Tests/AdaEngineTests/SurfaceCache3DTests.swift
Tests/AdaEngineTests/Render3DSurfaceCacheTests.swift
Tests/AdaRenderTests/SAGAVolumeFormatTests.swift
```

Changed:

```text
CHANGELOG.md
Sources/AdaAssets/DistanceFields/MeshDistanceFieldCache.swift
Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/scene_distance_field_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_filter_3d.wesl
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/MeshDistanceFieldRegistry3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceField3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceFieldResources3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift
Sources/AdaCorePipelines/CorePipelines/MeshVisibility3D.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/ScreenSpaceGI3D.swift
Sources/AdaCorePipelines/CorePipelines/DynamicIrradiance3D.swift
Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md
Sources/AdaRender/Texture/Texture2D.swift
Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift
Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift
Tests/AdaEngineTests/SceneDistanceField3DTests.swift
```

## AdaEngine Validation

- **Runner**: `python script/check_contribution.py run --task 013-dynamic-gi-surface-cache --stage review`.
- **Focused commands**: `swift test --filter` with `MeshSurfaceDataTests`, `SurfaceCache3DTests`,
  `SceneDistanceField3DTests`; GPU suites with `ADAENGINE_GOLDEN_SAGA=1` through `script/validate_gpu.sh`.
- **Performance**: the release benchmark from `AGENTS.md`, with many-instances and many-unique-meshes cases.
- **Documentation**: article updated and declared with the runner; DocC generation; offline documentation
  check; the example built and run.
- **Contract snapshots**: `Editor/scripts/export-web-agent-contract.py` in check mode.
- **Review**: a separate reviewer receives the spec, plan, tasks, diff and reports.
