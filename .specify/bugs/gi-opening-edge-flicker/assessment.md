# Screen-probe flicker on opening edges

- **Created**: 2026-12-10
- **Source**: GIWalk screenshots and an exact camera-pose reproduction
- **Severity**: medium
- **Result**: in-contract

At a still Hall A camera, the entrance lintel develops a small dark patch and the roof opening shimmers. The screenshot silhouettes agree after translation. The exact live camera reproduces a 65-level change with CORTAO off. An offscreen fixture with the same pose isolates bounced light at the lintel and sky visibility at the roof. The surface normals stay fixed.

The probe placement repeats on a four-frame cycle. When a thin receiver has no compatible surrounding probes, the resolve selects a fallback probe. The history clamp treats the single fallback as the complete valid range and pulls matching receiver history toward whichever probe was selected that frame. Reuse reprojected history when the receiver matches and blend in fallback lighting more slowly. Keep the existing response for surface-weighted probes and the existing depth and normal rejection.

Verify both crops after the lighting settles at 1280 by 720 with ambient occlusion off. Also verify roof changes, a moving occluder, a camera turn and the prior sky stability regression.
