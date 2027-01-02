# Release stale moving shadow passes

- **Slug** — retained-moving-shadows
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

When no moving caster can intersect a cached shadow tile, discard that tile’s moving draw list and its buffers before returning the static digest. The static pass and other views retain their cached values. The shared preparation path applies to both directional and local lights.

## Validation

Warm four cached cascades with static geometry and a skinned caster. Check that the moving lists contain draws, remove that caster and render one frame. Each of the four moving passes must have no draw items and zero visible meshes immediately after that frame.

See [test results](test.md) for reproduction. This fix does not change authoring, public API, scene formats or configuration.
