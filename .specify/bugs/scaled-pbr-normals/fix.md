# Normals on small rotated meshes

- **Slug** — `scaled-pbr-normals`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Use the cofactor transform and determinant sign to preserve direction through small positive and reflected scales. Normalize the resulting direction and handle singular inputs separately. The old absolute determinant threshold discarded rotation around a scale of 0.01.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` | Modified |
| `Tests/AdaEngineTests/Render3DSkinningBatchTests.swift` | Regression test |

## Tests and local verification

`smallModelNormalsMatchWorldSpaceGeometry` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

The scope is the built-in PBR material. No texture data was changed. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
