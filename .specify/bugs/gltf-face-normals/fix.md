# Missing glTF triangle normals

- **Slug** — `gltf-face-normals`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Generate a face normal from the winding of each non-indexed triangle when the file omits normals. Keep other attributes and authored normals intact. Degenerate triangles get a finite fallback.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaScene/3D/ModelAsset3D.swift` | Modified |
| `Tests/AdaEngineTests/SkeletalModel3DTests.swift` | Regression test |

## Tests and local verification

`triangleNormalsForMissingGLTFAttribute` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Indexed and non-triangle primitives retain their existing handling. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
