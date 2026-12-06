# Public API of Milestone 2

Additive; a scene saved by Milestone 1 decodes unchanged.

- `GlobalIlluminationOccluder3D` gains `contributesLight: Bool` (default true), so an object can occlude without
  lighting its neighbours and the reverse (FR-208). Missing in older JSON means true.
- `Render3DGlobalIlluminationStatistics.Snapshot` gains the fields of data-model.md "Status additions".
- `GlobalIlluminationDebugView3D` gains `.surfaceColor`, `.surfaceLight` and `.indirectLight`.
- No new settings on `Environment3D`: the method stays `.dynamic`. Sun shadows, the cache and indirect light are
  part of it.
- Texture images keep a CPU thumbnail internally; no public property.
