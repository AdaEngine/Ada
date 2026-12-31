# Repeated skinned part resolution

- **Slug** — `shared-skin-batches`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Reuse a prepared part template only for adjacent skins with the same backing mesh, material objects, compatible skin buffer and flags. Keep the transform, palette offset, history and visibility of each source. Copy contiguous joint matrix ranges together.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaCorePipelines/CorePipelines/VisibleMesh3DLists.swift` | Modified |
| `Sources/AdaCorePipelines/CorePipelines/Skinning3DUniforms.swift` | Modified |
| `Tests/AdaEngineTests/MeshVisibilityLOD3DTests.swift` | Regression test |

## Tests and local verification

`adjacentSkinsResolvePartsOnce` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Dynamic casters skip the static reuse digest. Sharing ends at a change in the relevant mesh or material inputs. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
