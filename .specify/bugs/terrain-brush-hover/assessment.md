# Bug Assessment: Terrain brush hover

- **Slug**: terrain-brush-hover
- **Created**: 2026-12-24
- **Source**: Recording 2026-12-23 235509.mp4 supplied by the user
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Symptom and reproduction
In the Windows Storm Pass scene, select Valley, Meshes and ShoreMoss0. Move the pointer across visible ground and pause. At 8.4–9.2 s the ring lags and flickers. At 23.6–24.6 s it disappears over the ground. The active brush should follow the current hit as described in Editor/Documentation/AgentGuides/scenes.md.

## Suspected code paths and remediation
EditorSceneViewportSourceTerrain and EditorSceneViewportMeshTerrainSculpt cancel and reschedule world access per hover event even though input is processed during the viewport world update. A hover cannot be available in that frame. A stationary pointer never retries after a miss or camera motion. Verify these paths against the viewport fixture. Resolve the latest pointer inside the world update, keep real misses clear and preserve stroke transactions. No change to tool appearance, scene assets, rendering or water.
