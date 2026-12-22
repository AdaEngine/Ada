# Storm Pass · Moss at the water's edge

**Improvement** `053-storm-pass-moss` · **Status** Draft for human review

This adds a close view to [Storm Pass](../051-storm-pass/spec.md) and a fourth viewpoint to [free flight](../052-storm-pass-flight/spec.md). Keep the minute, the cut at 15 seconds, the rover route and the weather. The three supplied stills guide the shape of the vegetation, the wet ground and the stone.

## User scenarios and testing

### 1. See individual plants on the bank (P1)

At the end of the aerial descent, cut to the right verge about 40 cm above the gravel. For the first few seconds, slide past dark green cushions of moss spilling over a chipped boulder. Fine shoots catch the light along the edges. A few wet leaves and bent sedges rise above a shallow patch of water. The orange rover recedes through the open side of the frame. Lift into the existing chase in one move.

### 2. Recognise the same landscape at a distance (P1)

From the ridge, connected patches of moss follow ledges and settle in damp hollows. Broken stone faces remain exposed. Pale lichen forms irregular colonies over charcoal rock with occasional muted brown seams. The vertical faces, wet tops and soft plant cover catch the light differently.

### 3. Inspect the patch (P2)

In `--fly`, press **4** to look down at the same patch from safe flying height at 16 seconds. Pause, turn and move around it. Reset restores this viewpoint. The three existing presets keep their keys.

## Requirements

- **FR-001** Hold the moving close view at 15–18 s, returning smoothly to the original chase by 22 s. Keep the beacon visible through the opening. The ford, squall, ship reveal and loop keep their timing.
- **FR-002** Give nearby moss a rounded, uneven silhouette, fine edges, shaded roots and restrained olive tips. Vary blade height and direction in small groups. Preserve visible wet gravel, a reflective puddle, tyre paths and open water. Plants stay rooted as the camera moves.
- **FR-003** Preserve local colour in the rock, vary lichen scale and coverage, and concentrate moss on sheltered surfaces. Keep dark fractures and bare rock between patches. Avoid equally bright speckles everywhere and repeating bands.
- **FR-004** Both playback modes share the live scene. The fourth viewpoint respects the existing flight floor and focus, pause and reset rules. A seek or loop must reproduce the same scene without previous frames.

## AdaEngine design

StormPass owns the camera, bounded vegetation, surfaces, assets and tests. Concentrate extra geometry at the near bank and use surface detail farther away. A flat green tint cannot break a silhouette. Giving every plant in the valley the same density would spend geometry on invisible detail. Keep the existing cloud cover and light shafts so the new surfaces can be compared under the same sky.

Use offline CC0 materials with recorded provenance. Selected candidates are [Moss 003](https://ambientcg.com/view?id=Moss003) ([ambientCG licence](https://docs.ambientcg.com/license/)) and [Lichen Rock](https://polyhaven.com/a/lichen_rock) ([Poly Haven licence](https://polyhaven.com/license)). Retain the current native rendering, separate reflection and mist passes and desktop platform scope. No additional full-screen pass, engine API or Studio scene change.

## Success criteria

- **SC-001** At 15, 16 and 18 s, inspect live frames and motion for distinct moss, sedge, lichen and wet gravel, a legible rover, correct depth and a steady transition. Reject clipping, floating roots, texture swimming and sudden changes of scale. Check the original framing at 22, 24, 36, 46 and 58 s and the ridge at 4 and 8 s.
- **SC-002** Test camera clearance, continuity, deterministic placement, preset 4 and reset. Compare direct capture to playback and inspect the bank from a second angle in flight.
- **SC-003** Repeat the original native RTX 4070 measurements with all effects enabled. Report segment rates, frame times and changes from the previous full-minute medians of 211.36 FPS at 1440p and 139.54 FPS at 4K. Keep the segment targets of 120 and 60 FPS respectively. Report any regression and unavailable platforms.

## Documentation

Update `Showcases/StormPass/README.md` and `Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md` with the 16-second capture, flight shortcut, assets and limitations. Run both examples, build DocC, check the 3D topic in `AdaEngine.md` and verify the offline guide.
