# Implementation Plan: Dynamic Global Illumination, Milestone 3

**Branch**: `013-dynamic-gi-surface-cache`, after commit `b9a6c4ed` (human decision, 2026-12-08: all dynamic GI work on one branch) |
**Date**: 2026-12-08 | **Spec**: [spec.md](spec.md)

**Input**: the approved specification, revision
`f5f6da5ce74b265192d537f82364317206c4d58395659b8c5f6090bd61587907`.

## Summary

Replace Milestone 2's per-pixel four-cone gather of sky light and bounced light with screen probes: one per tile of
16x16 render pixels plus extra probes where depth or normals break, each tracing 64 rays guided by its earlier
light through the scene field and a filtered surface cache. Filter the probe light between neighbouring probes,
then over time with a neighbourhood clamp, project it to L1 spherical harmonics and integrate it in the main pass
with each pixel's shading normal. Give the half-resolution prepass rasterised normals, keep a per-pixel pass for
the directional lights, apply the sun's field shadow only where shadow maps cannot answer, and dim environment
reflections by the probes' visible sky. Decisions and reasons are in [research.md](research.md), entities and
sizes in [data-model.md](data-model.md), the public surface in [contracts/public-api.md](contracts/public-api.md),
validation in [quickstart.md](quickstart.md).

## Technical Context

- **Language**: Swift (tools 6.2; Windows native toolchain 6.3.1), WESL shaders.
- **Dependencies**: SAGA at the pinned revision. Formats `rgba_16f` and `r32f` and storage buffers are already used
  in compute; storage-buffer atomics are used by the path tracer (research.md R3) and are proven again in Phase 1.
- **Storage**: none on disk; all probe data is per view on the GPU.
- **Testing**: Swift Testing; GPU suites nested under `Render3DGPUTests`; the release benchmark.
- **Targets**: Windows and Linux (Vulkan), macOS (Metal). Only Windows can be validated here.
- **Budgets**: at most 4.5 ms median GPU in total for the method and at most 64 MiB added per view at 1920x1080 on
  an RTX 4070 (SC-303, SC-304; see Budgets below).
- **Scale**: 8,160 regular and up to 4,080 extra probes at 1920x1080, 64 directions each.

## Constitution Check

| Rule | Status |
| --- | --- |
| Approved behavior before implementation | Passed: approval recorded for the revision above |
| Scoped changes, unrelated work preserved | Milestone 2 is committed (`b9a6c4ed`); Milestone 3 continues on the same branch |
| Red, Green, Refactor | Planned per task in tasks.md (next stage) |
| User documentation with a verified example | Planned: article update, the room example, demo captures |
| Studio visual rules | No Studio visual change; the debug view list grows through the existing enum |
| Independent review | Planned as the last task |

## Phases and gates

1. **Proof.** A GPU test writes a storage-buffer counter with `atomicAdd` and `rgba_16f` and `r32f` storage textures
   from one compute pass on Vulkan, and reads them back. **Gate**: a failure returns to the specification.
2. **Rasterised normals.** The depth-normal prepass variant (R2); the directional lights move to their own per-pixel
   pass that uses these normals, and the upsample of their visibility weighs normals as well as distance. The
   Milestone 2 four-cone gather keeps running until Phase 3 replaces it. **Gate**: Milestones 1 and 2 GPU suites
   pass.
3. **Probes without history.** Placement with extra probes (R3), trace with the shared cone code (R4), projection to
   spherical harmonics, integration in `flat3d.wesl` with the fallback of R7; the four-cone gather and its six
   textures are removed. **Gate**: FR-313 suites, sphere and thin-column scenarios (SC-307, SC-308).
4. **Guided rays** (R5). **Gate**: noise of a sun patch measured against uniform rays in the same frame count.
5. **Spatial and temporal filters** (R6). **Gate**: SC-305 and SC-306. If they cannot both be met, report the
   measured trade-off and return to the human before tuning beyond the research values.
6. **Filtered cache lookups** (R8). **Gate**: US1.3; if it fails, return to the human about the cache resolution
   (spec Decision 3).
7. **Sun shadow rule and dimmed reflections** (R9, R10). **Gate**: Decision 5 rows and US4.
8. **Status, counters and the probe view** (R11).
9. **Documentation, example and demo captures, benchmark, GPU validation, independent review.**

Each phase ends with the Milestone 1 and 2 GPU suites green, so that the image never regresses between phases.

## Budgets

The spec's baselines for Milestone 2 (194 MiB, 2.3 to 2.8 ms) predate its convergence tasks; the committed Milestone
2 holds 237.6 MiB per view and costs 2.86 to 3.53 ms in total in the benchmark scene (research.md R12). This plan
applies **SC-303 as an absolute 4.5 ms** and **SC-304 as at most 64 MiB added over the 013 commit** (human decision, 2026-12-08). The estimate is
about 8 MiB added (data-model.md). The cost estimate rests on tracing about a third of Milestone 2's cones; if the
total exceeds 4.5 ms, the fallbacks in order are 32 rays per probe with the same guiding, then a smaller extra-probe
budget, then reporting the measurement and returning to the specification.

## Platform evidence

- Windows: local GPU runs and `script/validate_gpu.sh`.
- macOS and Linux: not available in this checkout. A platform without pixel evidence is not claimed; Done stays
  blocked for the missing ones until their evidence arrives or the human changes the scope.

## Project Structure

New (the scope grows through the runner `scope` command as files are added):

```text
Sources/AdaCorePipelines/Assets/Shaders/directional_visibility_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/global_illumination_trace_3d.wgsl
Sources/AdaCorePipelines/Assets/Shaders/screen_probe_common.wgsl
Sources/AdaCorePipelines/Assets/Shaders/screen_probe_place_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/screen_probe_trace_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/screen_probe_filter_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/screen_probe_history_3d.wesl
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/ScreenProbes3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/ScreenProbeResources3D.swift
Sources/AdaCorePipelines/CorePipelines/RenderPipelines3D/GlobalIlluminationDepthNormal3DPipeline.swift
Tests/AdaEngineTests/ScreenProbes3DTests.swift
Tests/AdaEngineTests/Render3DScreenProbeTests.swift
Tests/AdaRenderTests/SAGAComputeAtomicsTests.swift
```

Changed:

```text
CHANGELOG.md
Sources/AdaCorePipelines/Assets/Shaders/directional_shadow_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/global_illumination_debug_3d.wesl
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_3d.wesl (removed once Phase 3 replaces it)
Sources/AdaCorePipelines/Assets/Shaders/sky_visibility_filter_3d.wesl (removed or reduced to the directional lights)
Sources/AdaCorePipelines/CorePipelines/Core3DPlugin.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift
Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/SkyVisibility3D.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIllumination3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/GlobalIlluminationDebug3DRenderNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes3D/Main3DRenderNode.swift
Sources/AdaRender/Materials/PBRMaterial.swift (a package-level `depthNormal` variant flag for shader graph materials)
Sources/AdaScene/3D/Model3DPlugin.swift
Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md
Editor/WebUI/assets/agent-contract.json (if the export lists the debug views or statistics)
Tests/AdaEngineTests/Render3DGlobalIlluminationTests.swift
Tests/AdaEngineTests/Render3DSurfaceCacheTests.swift
Tests/AdaEngineTests/Render3DPerformanceBenchmarkTests.swift
Tests/AdaEngineTests/GlobalIllumination3DSettingsTests.swift
script/gpu_validation_package.py (lists the new GPU test files)
```

Deviation recorded during Phase 2: shader graph materials select their shadow variant through `PBRMaterial` feature
flags, so the depth-normal variant needs one more package-level flag in AdaRender. The public API of AdaRender does
not change.

Deviation recorded during Phase 2 (T005): the shared trace module is `global_illumination_trace_3d.wgsl`, not
`.wesl`, following the repository's other imported modules (`mesh_morph.wgsl`, `clouds_common.wgsl`). The
directional visibility history is validated by clamping it to the range of the current 4x4 block (as R6 does for
probes) instead of Milestone 2's camera-distance test, because the data model gives the directional visibility no
distance channel; the resolve runs in `sky_visibility_filter_3d.wesl`, which the plan already reduces to the
directional lights.

Deviation recorded during Phase 3 (T009-T012): the probe records, the octahedral helpers and the R7 evaluation live
in one more shared module, `screen_probe_common.wgsl`, which the probe passes, the main pass and the debug views
import, so that the weights cannot drift between them. The sky visibility and indirect light debug views read the
probes evaluated at every half-resolution pixel by an `ADA_PROBE_EVALUATE` variant of the trace shader, which runs
only while one of those views is shown.

## AdaEngine Validation

- **Runner**: `python script/check_contribution.py run --task 014-dynamic-gi-screen-probes --stage review`.
- **Focused commands**: `swift test --filter` with `ScreenProbes3DTests` and the Milestone 1 and 2 unit suites; GPU
  suites with `ADAENGINE_GOLDEN_SAGA=1` through `script/validate_gpu.sh`.
- **Performance**: the release benchmark from `AGENTS.md` in the Milestone 2 benchmark scene, on a quiet machine.
- **Documentation**: article updated and declared with the runner; DocC analysis; offline documentation check;
  the example rerun; demo captures before and after.
- **Contract snapshots**: `Editor/scripts/export-web-agent-contract.py` in check mode.
- **Review**: a separate reviewer receives the spec, plan, tasks, diff, reports and captures.

## Human decisions (2026-12-08)

1. **Budgets**: read literally. SC-303 is an absolute 4.5 ms in total; SC-304 is at most 64 MiB added over the 013
   commit.
2. **Branch**: all dynamic GI work stays on `013-dynamic-gi-surface-cache`; Milestone 3 is committed there after
   Milestone 2. The Spec Kit item keeps its id `014-dynamic-gi-screen-probes`.
