# Implementation Plan: Dynamic Global Illumination, Milestone 1

**Branch**: `009-dynamic-global-illumination` | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

**Input**: the approved specification, revision
`072804a91553f215d149314eaad8877efe58cb8eb9fa1dc7e7e75709ef40951b`.

## Summary

Build a camera-following distance field from per-mesh fields, and use it to attenuate sky and
environment diffuse light. Everything is behind a method that resolves to off by default. Decisions and
their reasons are in [research.md](research.md), entities and limits in [data-model.md](data-model.md),
the public surface in [contracts/public-api.md](contracts/public-api.md).

## Technical Context

- **Language**: Swift (tools 6.2; Windows native toolchain 6.3.1), WESL shaders.
- **Dependencies**: SAGA at the pinned revision. It already accepts volume texture depth on Vulkan and
  Metal; AdaRender does not pass it through.
- **Storage**: derived mesh fields in a bounded disk cache, optional.
- **Testing**: Swift Testing; GPU suites nested under `Render3DGPUTests`.
- **Targets**: Windows and Linux (Vulkan), macOS (Metal). Every other platform reports a fallback.
- **Budgets**: 2.0 ms median GPU and 128 MiB per view on an RTX 4070 at 1920x1080 (SC-003, SC-004).
- **Scale**: up to 16,384 represented instances and 64 MiB of mesh fields per process.

## Constitution Check

| Rule | Status |
| --- | --- |
| Approved behavior before implementation | Passed: approval recorded for the revision above |
| Scoped changes, unrelated work preserved | Passed: three untracked root files stay untouched |
| Red, Green, Refactor | Planned per task in [tasks.md](tasks.md) |
| User documentation with a verified example | Planned: article, navigation, complete example in the article |
| Studio visual rules | No Studio visual change: debug views are a separate property, so the existing inspector list does not gain entries |
| Independent review | Planned as the last task |

## Phases and gates

1. **Volume texture proof.** Add `TextureDescriptor.depth`, then write a volume in compute and read it
   back on Vulkan. **Gate**: if a first platform cannot do this, stop and return to the specification.
2. **Off path baseline.** Settings, resolution and serialization; golden scenes unchanged.
3. **Mesh fields.** Format, validation, builder, cache. CPU only.
4. **Scene field.** Mesh field registry, camera ranges, bounded brick updates.
5. **Sky visibility.** Prepass, trace, history, main pass variant.
6. **Status and debug views.**
7. **Documentation, example, benchmark, GPU validation, independent review.**

The 2.0 ms budget is the largest risk. Trace resolution, cone count and step count are internal
constants, tuned in phase 5 against the room acceptance scenes. If the budget cannot be met with the
acceptance scenarios passing, report the measurements and return to the specification.

## Platform evidence

- Windows: local GPU runs and `script/validate_gpu.sh`.
- macOS: needs macOS hardware or CI with a real GPU. **Not available in this checkout.**
- Linux: needs a Linux Vulkan GPU. **Not available in this checkout.**

A platform without pixel evidence is not claimed. The specification names all three as first platforms,
so Done stays blocked for the missing ones until their evidence arrives or the human changes the scope.

## Project Structure

New:

```text
Editor/Tests/AdaEditorTests/EditorGlobalIlluminationSceneTests.swift
Sources/AdaAssets/DistanceFields/MeshDistanceField.swift
Sources/AdaAssets/DistanceFields/MeshDistanceFieldBVH.swift
Sources/AdaAssets/DistanceFields/MeshDistanceFieldBuilder.swift
Sources/AdaAssets/DistanceFields/MeshDistanceFieldCache.swift
Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/scene_distance_field_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_filter_3d.wesl
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/MeshDistanceFieldRegistry3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceField3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SceneDistanceFieldResources3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIlluminationDebug3DRenderNode.swift
Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md
Sources/AdaScene/3D/Model3DInheritedValues.swift
Tests/AdaAssetsTests/MeshDistanceFieldTests.swift
Tests/AdaEngineTests/GlobalIllumination3DSettingsTests.swift
Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift
Tests/AdaEngineTests/SceneDistanceField3DTests.swift
Tests/AdaRenderTests/SAGAVolumeTextureTests.swift
```

Changed:

```text
CHANGELOG.md
Editor/Sources/AdaEditor/EditorComponentRegistry.swift
Package.swift
Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl
Sources/AdaCorePipelines/CorePipelines/Core3DPlugin.swift
Sources/AdaCorePipelines/CorePipelines/Environment3D.swift
Sources/AdaCorePipelines/CorePipelines/MeshVisibility3D.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/DebugView3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderPipelines3D/Flat3DPipeline.swift
Sources/AdaEngine/AdaEngine.docc/AdaEngine.md
Sources/AdaRender/Backends/SAGA/SAGAGPUTexture.swift
Sources/AdaRender/Materials/PBRMaterial.swift
Sources/AdaRender/Misc/TextureDescriptor.swift
Sources/AdaScene/3D/Model3DExtractionCache.swift
Sources/AdaScene/3D/Model3DPlugin.swift
Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift
script/gpu_validation_package.py
```

The scope grows through `spec-kit`/`scope` commands as files are added.

## AdaEngine Validation

- **Runner**: `python script/check_contribution.py run --task 009-dynamic-global-illumination --stage review`.
- **Focused commands**: `swift test --filter` with `SAGAVolumeTextureTests`, `MeshDistanceFieldTests`,
  `GlobalIllumination3DSettingsTests`, `SceneDistanceField3DTests`; GPU suites with
  `ADAENGINE_GOLDEN_SAGA=1` through `script/validate_gpu.sh`; the Editor test with
  `swift test --package-path Editor --filter EditorGlobalIlluminationSceneTests`.
- **Performance**: the release benchmark from `AGENTS.md` with a global illumination case.
- **Documentation**: article and navigation declared with the runner; DocC generation; offline
  documentation check; the example of the article built and run.
- **Contract snapshots**: run `Editor/scripts/export-web-agent-contract.py` in check mode, since engine
  source changes can make the Studio agent contract stale.
- **Review**: a separate reviewer receives the spec, plan, tasks, diff and reports.
