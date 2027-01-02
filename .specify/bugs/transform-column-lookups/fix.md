# Dense animated hierarchies

- **Slug** — `transform-column-lookups`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Traverse bound columns and stage local transforms before publishing a complete dense forest. Validate parent and child links, then write the resulting globals and journal the affected rows in batches. Sparse or inconsistent hierarchies use normal propagation. Independent clip players may evaluate disjoint rows in parallel within the system update.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaECS/Query/BatchedQueryResult.swift` | Modified |
| `Sources/AdaECS/World/ComponentChangeJournal.swift` | Modified |
| `Sources/AdaScene/3D/ModelAnimationPlayback3DComponent.swift` | Modified |
| `Sources/AdaScene/3D/SkeletalAnimation3D.swift` | Modified |
| `Sources/AdaTransform/TransformSystem.swift` | Modified |
| `Tests/AdaTransformTests/AdaTransformTests.swift` | Regression test |
| `Tests/AdaEngineTests/AnimationLOD3DTests.swift` | Serial and batch comparison |

## Tests and local verification

`animatedForestBatchesGlobalWrites` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Query helpers are package-scoped. The system keeps the existing behavior for small and partially bound hierarchies. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
