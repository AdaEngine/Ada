# Pose-only extraction

- **Slug** — `pose-only-extraction`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Use component journals to reuse invariant geometry on a complete, tracked scene. Refresh posed bounds, previous transforms and palette bindings each frame. Reject changes to structural data, material revisions or untracked state before reusing the cached records.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaScene/3D/Model3DExtractionCache.swift` | Modified |
| `Sources/AdaECS/Query/BatchedQueryResult.swift` | Modified |
| `Tests/AdaEngineTests/Model3DIncrementalExtractionTests.swift` | Regression test |

## Tests and local verification

`skinnedPoseReusesGeometry` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Unsupported combinations continue to use full extraction. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
