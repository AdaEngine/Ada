# Data model

Names are working names; limits are the contract. The rows marked "implementation change" were approved by the human
on 2026-12-08.

## SurfaceCache (per view)

| Field | Value |
| --- | --- |
| `SurfaceCache.levels` | The four levels and ranges of the scene field, same windows and voxel sizes |
| `SurfaceCache.radiance` | One `rgba_16f` 128^3 volume per level; a refresh writes its results to a 1 MiB buffer and a second pass stores them, so no voxel reads what another writes (implementation change from two alternating volumes, see quickstart.md) |
| `SurfaceCache.albedo` | One `rgba8` 128^3 volume per level, written when a brick is composed; alpha 0 for no surface, 1 for a surface that blocks light, 0.75 for one that only lights its neighbours (T034) |
| `SurfaceCache.emission` | One `rgba8` 128^3 volume per level, shared exponent in alpha |
| `SurfaceCache.brickBudget` | At most 128 bricks of 8^3 voxels refreshed per frame, dirty and nearest first |
| `SurfaceCache.history` | New radiance is blended with the old with weight 0.15 per refresh, 0.6 during the first 16 refreshes of a view; the result never falls below the direct light and emission of the refresh (implementation change: 0.6 used to apply for 16 frames after any light change, which kept the cache noisy for as long as a light moved) |
| `SurfaceCache.memoryBytes` | 128 MiB for the volumes and 1 MiB for the refresh results (192 MiB was the limit with two radiance volumes); with the scene field, the sky and indirect targets and the shared mesh data a view stays within 256 MiB |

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
| `Lights.geometry` | A second `r32f` scene field volume per level (32 MiB per view) holds the distance to geometry that lights its neighbours without blocking light. Shadows and visibility read only the first; the cache's surfaces and gathers read both while the field holds such geometry, and a gather passes through the first light-only surface after taking its light. A light-only surface stores only its direct light and emission, no bounced light (convergence task T034, research.md R9) |

## Indirect light

| Field | Value |
| --- | --- |
| `Indirect.target` | One `rgba_16f` half-resolution target with history and the 4x4 filter; alpha holds the sun visibility of the scene field, traced from a start that moves within a voxel, blended with its history at 0.5 per frame so that shadows follow moving occluders, and filtered with the rest (plan step 5 gate; implementation change for the voxel steps at shadow edges) |
| `Indirect.lights` | One more `rgba_16f` half-resolution target with history and the same filter: the field visibility of the up to three additional directional lights of the image, one per channel, blended at 0.5 like the sun's (convergence task T031) |
| `Indirect.clamp` | Radiance is clamped per sample to bound fireflies |
| `Indirect.suppresses` | Screen-space GI and dynamic irradiance probes on the same camera |

## Status additions (`Render3DGlobalIlluminationStatistics.Snapshot`)

| Field | Meaning |
| --- | --- |
| `cachedVoxels` | Voxels of the bricks refreshed in the frame, 512 per brick (implementation change: the CPU does not know how many of them hold surfaces) |
| `contributingLights`, `leftOutLights` | With reasons |
| `bounces` | Refreshes accumulated for the nearest brick, capped at the display value 8 |
| `suppressed` | Which other indirect methods were skipped |
| `cacheMemoryBytes` | Cache volumes in bytes |
| `sunShadowed` | Directional lights that received field visibility |
| `surfacelessMeshes` | Meshes that block light without colour data, because it failed to build or exceeded its budget; they neither reflect nor emit (convergence task T035) |
