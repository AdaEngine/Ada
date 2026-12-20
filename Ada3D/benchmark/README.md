# Static prop evaluation, revision 1

[100 English briefs](cases.csv) span ten categories. Each row has an ID, a visible criterion, desired height in metres and a maximum number of triangles after processing. These limits are experimental choices. A text brief is not an image.

![A001 Blender reference](A001.png)

A001 is an original Blender 5.3 render created for this evaluation. It shows a closed chest at three-quarter view. The reference SHA-256 is `9d68add5db674469b06912ce2adee7f75f7e124418b445f501d528d5baf75fa0`. Keep it out of training. This is the only frozen reference supplied. A002–A100 still require approved images.

## Comparison

1. Freeze one square PNG per case. Centre the entire object, include margins and retain alpha. Record its origin and rights. Keep the same bytes across providers.
2. Store one attempt per case per run under `local/provider/run/case/report.json`. Use a separate run folder for retries. Include failed attempts. Do not select the best of multiple seeds.
3. Run `python Ada3D/ada3d.py compare Ada3D/local/first Ada3D/local/second`. Each argument names a run directory. Missing runs are unavailable. Duplicate case IDs are rejected. Only identical image digests on two successful exports are paired.
4. Report the completion fraction out of 100 and matched coverage. Timings use successful attempts per provider, device and start type. p95 uses the nearest rank. Cold runs include checkpoint verification, loading and file publication. Compare timings on the same device.

## Visual review

For each matched pair, hide the provider names. Review Play frames from the front and back at identical framing, floor height and lighting. Score each item 0 (missing or broken), 1 (recognizable with defects), or 2 (usable as delivered).

| Item | Look for |
| --- | --- |
| Shape | Silhouette and proportions relative to the reference |
| Detail | The case-specific check, including thin structures and openings |
| Hidden surfaces | Plausible rear and underside without floating fragments |
| Appearance | Stable colors, believable materials and no double tint |
| Placement | Correct height, upright axis, visible base touching the floor |

Record scores with frame paths, case, reviewer and artifact digest. Unknowns stay unknown. Keep artist scores separate from GLB validity, native import and speed. A001 is a public smoke case and cannot serve as a blind final exam.
