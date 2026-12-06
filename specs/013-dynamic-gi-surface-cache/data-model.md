# Data model

Names are working names; limits are the contract.

## SurfaceCache (per view)

| Field | Value |
| --- | --- |
| `SurfaceCache.levels` | The four levels and ranges of the scene field, same windows and voxel sizes |
| `SurfaceCache.radiance` | Two `rgba_16f` 128^3 volumes per level, read and write alternating each refresh |
| `SurfaceCache.albedo` | One `rgba8` 128^3 volume per level, written when a brick is composed |
| `SurfaceCache.emission` | One `rgba8` 128^3 volume per level, shared exponent in alpha |
| `SurfaceCache.brickBudget` | At most 128 bricks of 8^3 voxels refreshed per frame, dirty and nearest first |
| `SurfaceCache.history` | New radiance is blended with the old with weight 0.15 per refresh |
| `SurfaceCache.memoryBytes` | 192 MiB for the volumes; about 255 MiB per view with the scene field, the sky targets and the indirect target, against the 256 MiB limit |

## MeshSurfaceData (per distinct geometry)

| Field | Value |
| --- | --- |
| `MeshSurfaceData.version` | Format version; unknown versions are rejected with a reason |
| `MeshSurfaceData.resolution` | At most 32 voxels along the longest side, same bounds as the mesh field |
| `MeshSurfaceData.colour` | `rgba8` per voxel, from the nearest triangle and its material |
| `MeshSurfaceData.emission` | `rgba8` per voxel |
| `MeshSurfaceData.key` | Hash of the geometry, the material colours and the thumbnail digests |
| `MeshSurfaceData.fileSize` | At most 1 MiB; a larger or damaged file is rejected and rebuilt |
| `MeshSurfaceData.sharedBytes` | At most 16 MiB per process |

## Light participation

| Field | Value |
| --- | --- |
| `Lights.directional` | At most 4 per view, primary first; others reported as left out |
| `Lights.local` | At most 8 per view, chosen by influence on the cached ranges; others reported as left out |
| `Lights.reason` | `overBudget`, `outOfRange`, `disabled` |
| `Lights.emission` | Emissive materials enter through the emission volume, not the light list |

## Indirect light

| Field | Value |
| --- | --- |
| `Indirect.target` | One `rgba_16f` half-resolution target with history and the 4x4 filter |
| `Indirect.clamp` | Radiance is clamped per sample to bound fireflies |
| `Indirect.suppresses` | Screen-space GI and dynamic irradiance probes on the same camera |

## Status additions (`Render3DGlobalIlluminationStatistics.Snapshot`)

| Field | Meaning |
| --- | --- |
| `cachedVoxels` | Surface voxels written in the frame |
| `contributingLights`, `leftOutLights` | With reasons |
| `bounces` | Refreshes accumulated for the nearest brick, capped at the display value 8 |
| `suppressed` | Which other indirect methods were skipped |
| `cacheMemoryBytes` | Cache volumes in bytes |
| `sunShadowed` | Directional lights that received field visibility |
