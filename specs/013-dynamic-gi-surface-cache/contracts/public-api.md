# Public API of Milestone 2

Additive; a scene saved by Milestone 1 decodes unchanged.

- `GlobalIlluminationOccluder3D` gains `contributesLight: Bool`, so an object can occlude without lighting its
  neighbours and the reverse (FR-208). Until it is set, in `init(isOccluder:contributesLight:)`, in JSON or by
  assignment, it follows `isOccluder`, so that an earlier non-occluder stays out of the cache, also when `isOccluder`
  is turned off after creation (human decisions, 2026-12-08; it was "default true"). A component saves
  `contributesLight` only once it is set. `isOccluder: false, contributesLight: true` lights the neighbours without
  blocking light.
- `Render3DGlobalIlluminationStatistics.Snapshot` gains the fields of data-model.md "Status additions".
- `GlobalIlluminationDebugView3D` gains `.surfaceColor`, `.surfaceLight` and `.indirectLight`.
- No new settings on `Environment3D`: the method stays `.dynamic`. Sun shadows, the cache and indirect light are
  part of it.
- Texture images keep a CPU thumbnail internally; no public property.
