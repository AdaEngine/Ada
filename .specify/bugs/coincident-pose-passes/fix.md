# Independent poses and skins

- **Slug** — `coincident-pose-passes`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Join independent players and skins after verifying a one-to-one ordered match. Avoid intermediate snapshots when no node or morph consumer needs them. Wait for disjoint work before publishing journal changes. Keep the general path for unequal owners, paused players or additional consumers. Reuse computed posed bounds within the same revision.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaECS/Query/BatchedQueryResult.swift` | Modified |
| `Sources/AdaScene/3D/SkeletalAnimation3D.swift` | Modified |
| `Sources/AdaTransform/TransformSystem.swift` | Modified |
| `Sources/AdaCorePipelines/CorePipelines/AnimatedBounds3D.swift` | Modified |
| `Sources/AdaScene/3D/Model3DExtractionCache.swift` | Modified |
| `Tests/AdaEngineTests/Model3DRenderItemsExtractionTests.swift` | Regression test |

## Tests and local verification

`independentSkinRowsMatchOwners` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

The direct debug executable was used for this regression because concurrent unrelated changes prevented the shared task runner from recording this test cycle. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
