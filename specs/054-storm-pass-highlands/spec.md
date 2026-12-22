# Storm Pass · Highlands

This improvement revises the live terrain and edit of [Storm Pass](../051-storm-pass/spec.md), [Free Flight](../052-storm-pass-flight/spec.md) and [Moss at the Water's Edge](../053-storm-pass-moss/spec.md). It replaces the long dive and the continuous rise after the bank. The beacon projection defect has a separate repair.

## User scenarios and testing

1. **Explore the whole valley (P1).** Fly from the puddle across either wall and up onto a ledge. Moss softens the ridge line and covers moist clefts, rock tops and sheltered slopes throughout the valley. Short grass fills the gaps in uneven groups. Wet fractures, pale lichen, isolated brown seams, gravel and water remain visible. Fly into a wisp to see it spill down the ravine, move in front of one outcrop and behind another.
2. **Watch the ride (P1).** Give each camera move one subject and cut directly to the next. Keep the 60-second loop and the existing 15-second aerial and 45-second chase selections. Leave the six wheels, rain and distant ship on a continuous clock. Free flight never cuts or takes control from the user.
3. **See the ford (P1).** Follow visible stones under the tyres into the shallows. Small ripples follow the flow, shallow edges show gravel, deeper water reflects the sky and mountains. Wheel wakes spread downstream and fade. Rain adds small impact rings. Preserve the bright braided channels in the wide shots.

## Edit

| Seconds | Camera and action |
|---|---|
| 0–6 | Establish the valley, braided river and scale of the mountains from above. |
| 6–15 | Cut to a slow pass close to a grass-covered ledge with drifting clouds below. Keep the camera on that ledge. |
| 15–18 | Cut to the existing low moss shot by the puddle. |
| 18–24 | Cut to a moving rear three-quarter view of the rover approaching broken ground. |
| 24–30 | Ride outside the left middle wheel looking forward along the first wheel, with the tyre, suspension travel and oncoming rocks visible. |
| 30–42 | Cut to the ford. Show the wheels entering, kicking up water and climbing out. Keep the crossing at 36 seconds. |
| 42–60 | Keep the squall and reveal the ship through the rain. Preserve the loop cut. |

## Requirements and ownership

- **FR-001.** Use a common world-space cover field on both walls, the ridge, ledges and valley floor. Favour moisture, slope and shelter. Add rounded moss silhouettes, shaded shoots and denser grass near the camera including in flight. Blend to lower-detail geometry and surface shading at range. Bound the visible set, preserve the bank close-up and leave the tyre path and streams open. A uniformly green texture or a second isolated garden would miss the request.
- **FR-002.** Replace the painted mountain bands with local volumetric fog. Integrate density along world rays from the eye to terrain or sky in the existing reduced-resolution mist pass. Use the terrain height and downhill gradients to shape and move irregular banks. Preserve light shafts, valley mist and clear gaps. Respect foreground depth, including when flying inside a cloud. The stock Fog3D node depends on the standard position buffer and camera. This showcase owns its depth and projection, so use the same volume principle inside its native SAGA pass without another full-resolution pass.
- **FR-003.** Use the edit above, with deterministic direct cuts, stable framing and no interpolated flights between ledges. Keep presets 1–4 and add 5 for inspecting the wheel view from safe flying height. Preserve pause, reset, still capture and loop semantics.
- **FR-004.** Mix gravel, embedded stones, shallow ruts and uneven rock steps into the approach. Derive six tyre contacts from the visible route. Let the body pitch, roll, rebound and settle with damping. Keep the lamp, instruments, spray, dirt and reflection tied to the same pose. Use deterministic terrain sampling so seeking matches playback. Keep a safe offset for the wheel camera and show relative wheel travel without copying the entire vibration into the lens.
- **FR-005.** Retain the separate reflection pass. Vary absorption and reflection with depth and view angle, break up uniform specular bands with flow-aligned ripples and keep the bank transition soft. Drive disturbed water from contact, flow and weather. Keep the puddle still in calm air. No opaque mirror sheet, repeating foam stripes or screen-fixed ripples.

The live Swift package owns these changes. Keep the editable Studio snapshot and engine APIs unchanged. Reuse offline material scans. Record provenance for any additions. Support the same native desktop backends. Do not rely on new temporal history, frame generation or whole-frame upscaling.

## Success criteria

- **SC-001.** Inspect the ridge, two opposite slopes, a ravine and the ford from near and far, in playback and flight. Compare identical poses to the previous build. Check density, silhouette, visible rock, cloud parallax and depth, including below and inside a bank. Reject floating vegetation, obvious popping, stripes and cloud leakage over the rover.
- **SC-002.** Verify every cut immediately before and after the boundary. Compare direct captures with the corresponding uncompressed take frames. Test flight preset 5, reset, pause and continuity across cuts in free flight. Validate all six wheel contacts, suspension response and camera clearance through the rocky stretch, then inspect the ford, rain and ship.
- **SC-003.** Repeat native RTX 4070 presentation measurements after warmup with three full passes per resolution. Compare with Moss at 209.88 FPS in 1440p and 138.52 FPS in 4K. Aim for at most a 5% median loss. Preserve the 120 and 60 FPS segment targets respectively. Report frame times, regressions, missing platforms and test failures. Adjust distant detail before sacrificing nearby silhouettes.

## Documentation

Update Showcases/StormPass/README.md and Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md. Verify the AdaEngine.md topic, build DocC and refresh the offline guide. Exercise the flight controls and still, take and presentation examples. Deliver the film, a wheel excerpt, comparison frames and timing report.
