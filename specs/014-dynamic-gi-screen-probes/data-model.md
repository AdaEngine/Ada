# Data Model: Dynamic Global Illumination, Milestone 3

Sizes are given for one view at a render resolution of 1920x1080 (half resolution 960x540). Constants are
internal and may be tuned during implementation within the budgets of SC-303 and SC-304; the values here are
the starting point. Decisions are in [research.md](research.md).

## Half-resolution surfaces (per view)

| Texture | Format | Content | Bytes |
| --- | --- | --- | --- |
| Depth (kept) | `r32f` + depth attachment | Prepass depth | 12 per pixel |
| Normal (new) | `rgba_16f` | xy: octahedral world normal, z: view depth, w: 0 | 8 per pixel, 4.0 MiB |
| Directional visibility (kept, from Milestone 2) | 2 x `rgba_16f` + filtered | Sun and three additional lights | 24 per pixel |
| Sky visibility and bounced light (removed) | 6 x `rgba_16f` | Milestone 2's four-cone results | -48 per pixel, -23.7 MiB |

The sun's visibility moves from the alpha of Milestone 2's bounced-light texture to the directional visibility
pass, whose four channels hold the sun and the three additional lights.

## Probe grid

- **Tiles**: `ceil(width / 16) x ceil(height / 16)` render pixels; 120 x 68 = 8,160 at 1920x1080.
- **Regular probes**: one per tile, index `tile`. Invalid when the tile has no valid pixel.
- **Extra probes**: budget `tiles / 2` = 4,080, indices after the regular ones. Up to four per tile. The budget is
  also clamped to 65,536 (the 16-bit slots of a tile record) and to the probes a 16,384-texel light atlas holds
  (262,144), which only views above about 8K render width reach.
- **Probe record** (storage buffer, 32 bytes): world position (xyz) and view depth (w); octahedral normal (xy),
  pixel in half resolution (packed), flags (regular, extra, valid, history rejected).
- **Tile record** (storage buffer, 16 bytes): number of extra probes and their indices (four 16-bit values packed in
  two words), plus the regular probe's validity.
- **Counters** (storage buffer, 16 bytes per view): extra probes claimed, probes whose history was rejected.
  Reset at the start of placement; read only on request (R11).

## Probe light

| Texture | Layout | Format | Per probe | 12,240 probes |
| --- | --- | --- | --- | --- |
| Traced radiance | 8x8 texels per probe | `rgba_16f` | 512 B | 6.0 MiB |
| Hit distance | 8x8 texels per probe | `r32f` | 256 B | 3.0 MiB |
| Spatially filtered | 8x8 texels per probe | `rgba_16f` | 512 B | 6.0 MiB |
| History (two, alternating) | 8x8 texels per probe | `rgba_16f` | 1,024 B | 12.0 MiB |
| Spherical harmonics | 4 texels per probe | `rgba_16f` | 32 B | 0.4 MiB |

Texel rgb: bounced light from the surface cache; alpha: share of the texel's rays that reach the sky. Probes are laid
out in atlases of 128 probes per row. The previous frame's probe and tile records are kept for the reprojection
(about 0.6 MiB).

**Total added by this milestone** (R12): probe light 27.4 MiB, records 0.6 MiB, normal 4.0 MiB, minus the removed
Milestone 2 textures 23.7 MiB: about +8 MiB over the 013 commit (budget: +64 MiB).

## Spherical harmonics record

Four `rgba_16f` texels per probe: texel 0 to 2 hold the L1 coefficients of red, green and blue
(L0, L1x, L1y, L1z); texel 3 holds those of the visible sky. Evaluated in the main pass with the cosine lobe
around the shading normal (diffuse) or the reflection direction (R10).

## Statistics (`Render3DGlobalIlluminationStatistics.Snapshot`)

| Field | Source | Meaning |
| --- | --- | --- |
| `regularProbes` | CPU | Tiles of the view, the upper bound of regular probes |
| `extraProbeBudget` | CPU | Extra probes the view may place per frame |
| `probeMemoryBytes` | CPU | GPU bytes of the probe resources of the view, included in `memoryBytes` |

`ScreenProbeCounters` (downloaded on request): `validProbes`, `extraProbes`, `rejectedHistory`, and
`rejectedHistoryShare` (`rejectedHistory / validProbes`, 0 without probes).

## State transitions

- **Probe history**: none (first frame, resize, camera cut, method switched on) -> accumulating; per probe and frame,
  rejected (no previous probe passes the plane and normal tests) -> starts from the current frame with weight 1.
- **View resources**: allocated when the method becomes active for a view; released with Milestone 1 and 2's
  resources when it stops (FR-311).

## Limits and validation

- Tile size 16 and the 8x8 directions per probe are fixed for this milestone; the extra budget is clamped to
  `[0, tiles]`, to 65,536 and to the atlas limit above.
- A view whose render size is zero or whose half size has no tile allocates nothing.
- Debug view `screenProbes` (`GlobalIlluminationDebugView3D`) decodes from scenes; unknown values still decode to
  `.none` (Milestone 1 behaviour).
