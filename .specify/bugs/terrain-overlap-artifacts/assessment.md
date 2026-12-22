# Bug Assessment: Dark ridges and overlapping terrain surfaces

- **Slug**: terrain-overlap-artifacts
- **Created**: 2026-12-12
- **Source**: Annotated Studio viewport screenshot attached to the chat
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract

## Report

Several hills in the generated terrain have jagged dark bands at their ridgelines. Other areas show olive streaks and a flat surface that intersects the hills.

## Reproduction and evidence

The original Windows standalone build was `88f2b8f9`. The scene starts with an inline `Terrain3D` plane and gains a separate Mesh Terrain when the Height Generator creates the new source. The original source is serialized as `enabled: false`, with its authored Visibility still set to visible. Use the same camera and compare 1280 × 720 offscreen Play captures after the source has loaded. Evidence is under `.build-tools/terrain-overlap-artifacts/`.

| Variant | Observation |
| --- | --- |
| Baseline | The flat plane still appears in Play. Dark ridge bands and some olive streaks are visible. |
| Remove the inactive inline terrain from a copy | The flat plane disappears. The narrow dark bands and some olive streaks remain. |
| Single terrain, sun shadow maps disabled | The ridge bands remain. The raster change is limited to shadowed areas. |
| Single terrain and sun shadow maps disabled, also set `maximumLOD: 0` | Pixel-identical to the corresponding capture with LOD enabled. |
| Single terrain with sun shadow maps and screen-space reflections disabled | The olive reflection streaks disappear. The narrow dark bands remain. |
| Albedo debug view | The marked ridge regions are covered by the same uniform albedo as the rest of the terrain. |
| Normals debug view | The marked regions have populated, smoothly varying normals. |
| Same settings as reflections off, sun intensity set to zero | All 622 dark pixels selected on the terrain in the lit capture exactly match their RGB values with the sun's intensity at zero. The median maximum-channel difference for the other terrain pixels is 96. |

The saved compiled mesh has one patch, 4,225 vertices, and 8,192 triangles. Its indices and positions match the source mesh. All 256 open edges are on the outside boundary, all other edges have two incident faces, and all triangles have the same upward winding in the XZ plane. This rules out interior holes and reversed faces in the saved mesh for this repro.

## Root cause and code paths

- **Inactive plane in Play, high confidence.** `EditorSceneFileLoader.swift` sets `Entity.isActive` from the scene's enabled flag. `Terrain3DSystem.swift` can still build that owner's generated children. The 3D hierarchy exclusion in `Model3DExtractionCache.swift` uses explicit `Visibility.hidden`. In this repro a disabled terrain can still contribute its flat surface. Removing the owner from a test copy removed it.
- **Olive streaks, high confidence.** Disabling screen-space reflections removed this part of the artifact.
- **Dark bands at grazing angles, high confidence for the rendering stage, medium confidence for the exact shader predicate.** In `flat3d.wesl`, `evaluateDirect` gates the entire base direct-light contribution on both `N·L > 0` and `N·V > 0`. At a terrain silhouette the interpolated normal can cross the viewing horizon while the geometric triangle still covers the pixel. Reconstructing the sign approximately from the view-space normals capture agrees with this explanation. The captured dark pixels already receive precisely zero direct sun contribution; removing sun lighting changes neighboring terrain. The guard is present in both the tested build's source and `2c8b930e`. A shader A/B is still needed to verify that this specific predicate causes the visible bands.

## Proposed remediation

Cover disabled generated terrain in the 3D render and scene-play tests, including re-enabling it. Investigate whether generation should be skipped for an inactive owner and how the renderer should honor inherited activity for already-generated children.

For the ridge bands, build a grazing-angle fixture with reflections and shadow maps disabled. Compare direct diffuse output with a shading-normal horizon treatment that preserves the specular hemisphere constraints. Validate any change on the supported renderer backends. Investigate the screen-space edge sampling separately from the grazing-angle lighting.

## Risks and open questions

Changing visibility can affect unrelated generated meshes and physics ownership. Changing PBR horizon handling can alter ordinary silhouettes and reference images. Additional GPU backends and the current release binary were outside this reproduction.
