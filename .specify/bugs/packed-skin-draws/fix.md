# Packed palette draw splits

- **Slug** — `packed-skin-draws`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Separate the joint limit on an individual rig from the capacity of a shared page. Use larger read-only storage pages after sustained demand, including both motion palettes and matching bindings in the color and depth passes. Preserve the small layout and repack history when the layout changes.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaCorePipelines/CorePipelines/Skinning3DUniforms.swift` | Modified |
| `Sources/AdaCorePipelines/CorePipelines/ShadowBatchEncoder3D.swift` | Modified |
| `Sources/AdaCorePipelines/CorePipelines/ShadowCasterRegistry3D.swift` | Modified |
| `Sources/AdaCorePipelines/CorePipelines/GPUVisibility3D.swift` | Modified |
| `Sources/AdaScene/3D/Model3DPlugin.swift` | Modified |
| `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` | Modified |
| `Sources/AdaCorePipelines/Assets/Shaders/directional_shadow_3d.wesl` | Modified |
| `Sources/AdaCorePipelines/Assets/Shaders/motion_3d.wesl` | Modified |
| `Tests/AdaEngineTests/Temporal3DTests.swift` | Regression test |

## Tests and local verification

`crowdPaletteGrowthPreservesHistory` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Storage bindings and page capacity are renderer details. Custom shader layouts need to follow the built-in binding declarations if they consume these internal buffers. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
