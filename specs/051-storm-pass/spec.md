# Storm Pass

**Feature** `051-storm-pass` · **Created** 2026-12-21 · **Status** Draft for human review

An orange survey rover crosses a black glacial plain as a break in the weather lights the river all the way to the sea. The viewer should recognise the crossing from a ridge hundreds of metres up, then see the same light break into small ripples under the wheels.

## Revision 3 · Flight over the ford

Keep the existing minute, camera cuts, rain and Contact reveal. Restore the grassy lip, sunlight and drifting low cloud in the approved aerial study. The user also requested much denser grass, less repetitive mountains, birds and dynamic mud on the rover.

- **FR-011** Grass should form connected patches of mixed heights on the ridge, river terraces and muddy verges. Keep water, the two track paths and exposed basalt readable. Break the repeated vertical ribs on the mountain faces with irregular spurs, erosion and strata of varying heights. Retain the silhouette and river corridor.
- **FR-012** A small flock crosses the valley in the opening. Birds glide, bank and flap at different times in three dimensions. Keep them distant enough to give scale and clear of the final ship reveal.
- **FR-013** Wheels throw clods over damp ground. Mud spatters accumulate on the lower body and wheel arches, move with the vehicle, wash back in the ford and build again on the far bank. Rain darkens fresh mud and thins older stains. Keep the beacon and lamps visible. Avoid sliding texture noise or painted screen overlays.

**Validation.** At 4 and 8 seconds inspect moving birds, grass density, varied cliffs, shafts and low cloud. Compare 16, 24 and 29 seconds for fresh body marks, 36 for wash-off and 46 and 58 for new dirt and the rain response. Compare direct captures with continuous playback and check the loop reset. Repeat the two native timing runs against Contact with every effect enabled.

**Scope.** Keep authored motion, bounded geometry and time-based surface marks in the local StormPass scene. A seek must reconstruct the same image without prior frames. This does not introduce general flock simulation, a physics-driven dirt system or new engine APIs. Keep existing hardware, offline and CLI requirements. Update the linked Storm Pass DocC article and package README with examples and limitations, then verify navigation, sample captures and offline documentation.

## Revision 2 · The vessel

![Proposed final composition with the rover, rain, tracks and a distant vessel](ship-concept.png)

The rover leaves the ford and drives into a passing squall. When the cloud lifts, a line of cold lights appears where the sea should be. A sliver of daylight opens beneath a vast dark hull. The rover keeps moving. The film ends before anyone can explain what it is.

Keep the one-minute running time, the 15-second aerial reveal and the 45-second chase. The new rain scene takes place during the climb out of the ford. The image above is a generated composition study based on the existing 54-second frame. Only live rendering counts as evidence.

## Clarifications

### Session 2026-12-21

- **Q. What gives the landscape scale?** The user chose the orange rover and valley shown in the ford concept.
- The user also requested a high flyover and supplied a photograph of a braided river, dark ridges and backlit coast. Keep the full moving rover comparison alongside the new aerial view.

- The user requested tyre marks in mud, a rain scene and a huge ship on the horizon whose human or alien origin remains uncertain. The proposed reveal uses the weather and a continuous camera move, with no explanation on screen.

## User Scenarios & Testing

### 1. See the valley open up (P1)

![Aerial concept showing the coastal plain and the braided river](aerial-concept.png)

A viewer launches the showcase and immediately sees a moving landscape, free of controls or counters. The first 15 seconds establish where the rover is going. A lateral arc clears a grassy lip about 400 m above the plain. The near ridge sweeps past quickly while the sea barely moves. Light slips across several channels between black bars. The camera banks gently toward the ford and picks up the amber beacon. Cut on the glint to the same bend at river level.

**Independent test.** Play the opening alone. At 8 s, identify the foreground ridge, successive cliff faces on the right, at least three channels splitting and rejoining, and a bright strip of sea. Follow one channel to the crossing before the cut.

### 2. Follow the rover through the ford (P1)

![Ford concept showing the rover against layered basalt cliffs](ford-concept.png)

The next 45 seconds show the size and surface of the world at speed. All three images are generated art-direction references. All playback and performance evidence must come from the live scene.

| Film time | Camera and observable action |
| --- | --- |
| 15–28 s | Skim wet gravel behind the rover. Close angular basalt passes across the lens. Wheels articulate over stones and the body settles slightly later. Two broken tread impressions grow behind the tyres in soft mud. |
| 28–42 s | Swing alongside at the shallow crossing. Tyres push a bow wave, fine spray and trailing foam. A broken amber reflection follows the beacon. At 36 s the rover occupies roughly a tenth of the frame width against the distant notch. |
| 42–49 s | The rover climbs the black bank. Fine slanting rain builds into a squall. Rings break up the reflection on the river as the wake spreads. Rain darkens the mud and lights glint in the fresh tracks. The far headland disappears. |
| 49–54 s | Pull back behind the rover and tilt toward the horizon. Rain eases. A band of light catches the wet slope. Pinpricks of light show through the retreating rain curtain, then the bow and a narrow gap beneath it. |
| 54–60 s | Hold the rover low on the right, with two ruts leading toward it and the ship beyond the valley. The left ridge hides part of the hull. The rover keeps moving until the cut back to the ridge. |

**Independent test.** Start directly at 15 s. At 24, 36 and 54 s compare wheel contact, reflected light and the receding wake with continuous playback. The same turn, cliff notch and sandbar must survive the change of viewpoint.

### 3. Read the weather and the distant ship (P1)

At 24 seconds, the viewer can follow the compressed tread from the back wheels toward the foreground. In the ford the tracks give way to the existing wake. On emergence the first axle marks the bank, then the others deepen the same two lines. At 46 seconds, watch drops cross the headland and hit the water. As the shower passes, the same horizon changes scale. The broadside could be a vessel built by people, but it hangs above the sea and daylight passes through a rectangular gap in its hull. No markings, dialogue, exhaust, weapons or familiar spacecraft insignia resolve its origin.

**Independent test.** Seek directly to 24, 36, 46, 54 and 58 seconds. Compare the tracks, rainfall, outline, lights and mountain occlusion to continuous playback. At 8 seconds the distant rain curtain conceals the ship. Its shape emerges gradually without a spawn or a cut.

### 4. Check how fast it actually runs (P1)

A developer can replay each shot, capture a clean image at a given time and measure the complete moving route. This lets viewers judge visual quality alongside speed.

**Independent test.** Run each segment on its own and then watch the minute in sequence. Check that the lighting, vehicle position and river agree at the same timestamps. Compare reports for the two segments separately.

### Edge cases

- At a cut, seek or loop, reset camera history and restore weather, wheel motion and wake for the requested time. No trail crosses a cut.
- A missing required asset or unsupported rendering feature stops the run with an actionable diagnostic. A reduced-quality fallback cannot produce a qualifying result.
- Reject invalid dimensions and out-of-range timestamps. Preserve existing captures. Flag interrupted, capped, resized or incomplete runs and exclude them from comparisons.

## Requirements

- **FR-001** Provide a looping 60-second presentation, with separately selectable aerial and chase segments, a repeatable still capture and a non-looping measurement mode. Playback needs no account or network.
- **FR-002** Both cameras must travel through the same three-dimensional valley. Use consistent cliffs, river courses, sandbars and wet shorelines across scales. Keep silhouettes, exposed rock strata, patchy moss, dark wet gravel and wind-blown sedges legible at their appropriate distances.
- **FR-003** Hold detail in the bright clouds and dark foreground together. Pockets of wind-driven mist follow low ground. The opening in the cloud deck, light on land, distant sea and river glints move coherently. Keep the orange six-wheel rover the only saturated warm subject.
- **FR-004** Animate wheel rotation, suspension, body response, water contact and wake from the same route and clock. The wake begins at tyre entry and persists downstream after exit. Preserve parallax and water movement during every timed frame.
- **FR-005** Render the main scene at the stated output size. Report secondary effect resolutions. Exclude frame generation, dynamic resolution, whole-frame upscaling, pre-rendered footage and camera-facing landscape images from the comparison. Baked surface data and authored motion are allowed.
- **FR-006** Preserve the public presentation's scene content, lighting and effects in all qualifying measurements. Record build revision, hardware, driver or OS, resolution, quality settings, frame counts, elapsed time and timing method with each result.
- **FR-007** Ship reproducible launch, capture and measurement examples with asset provenance and known platform limitations.

- **FR-008** Anchor two tread paths to the actual tyre contacts. Preserve ground-relative spacing, damp highlights in the depressions, irregular soft edges and small raised lips. Exclude submerged ground, exposed stone, vegetation and untouched mud ahead of the rover. Rain softens older impressions without erasing new ones.
- **FR-009** Couple wind-driven rain, distant visibility, water impacts and wet ground to the same repeatable weather timeline. Preserve depth and avoid streaks inside the rover or a screen-fixed pattern. Keep the 36-second reflection shot legible before the squall.
- **FR-010** Give the original ship a fixed three-dimensional position beyond the valley, a long tilted hull, a through-opening, an offset keel and a few cool lights. Keep its silhouette partially behind terrain and rain. Only the rover and beacon carry strong warm colour. The final composition should convey size and leave the origin ambiguous.

### Key entities

One versioned valley defines elevations, drainage, shore material, vegetation and rock placement. One timeline defines weather, rover pose, camera and the two shot intervals. Each result identifies the valley revision, shot, timing interval and rendering settings. Capture files belong to the caller.

## Success Criteria

- **SC-001** Review live output at 8, 24, 36 and 54 s and one full-speed take against the three concepts and shot descriptions. Both shots must pass. Reject visible terrain seams, repeating rock grids, disappearing river branches, water climbing the banks, floating wheels, fog halos, exposure jumps, ghost trails and abrupt detail changes. Supply original frames alongside any compressed preview.
- **SC-002** Three runs at the same settings reproduce the same route and event times to within one rendered frame. Direct capture and playback agree on the location of the rover, visible channels and direction of light.
- **SC-003** Aim for the [author's reported rates](https://x.com/theLazyLuigi/status/2134437374218195169) on the [45-second chase](https://x.com/theLazyLuigi/status/2134437376487522761). This proposal defines comparable as at least 90% of the stated rate on matching hardware, with the visual criteria still met.

| Hardware | Native output | Aim | Mean frame budget at aim | Comparable from |
| --- | --- | ---: | ---: | ---: |
| RTX 5080 | 3840 × 2160 | 238 FPS | 4.20 ms | 214.2 FPS |
| M1 Max | 1920 × 1080 | 110 FPS | 9.09 ms | 99 FPS |

- **SC-004** On the available RTX 4070 12 GB, use 120 FPS at 2560 × 1440 and 60 FPS at 3840 × 2160 as provisional local targets for each segment. Report both at both resolutions. Never extrapolate to another GPU. Missing hardware leaves its comparison unverified.
- **SC-005** For each segment, warm up once, then time three complete real-time runs on an idle machine with uncapped presentation. Use the median of the three rates, each computed as completed frames divided by elapsed wall time including final queue drain. Publish all runs, median and 99th-percentile frame intervals and worst hitch with its timestamp. Report the full minute separately. Keep recording, profiling and diagnostic overlays out of timed runs. Separate offscreen throughput from presented results. No parity claim from offscreen timing alone.

- **SC-006** At 24 and 54 seconds identify two separate tread paths, stable under camera motion. At 36 seconds there are no stamped tracks on the river surface. At 46 seconds the rain is stronger than at 36 or 58 seconds and the falling drops, surface rings and distant veil agree. No stale tracks, lights or rain persist across replay.
- **SC-007** At 54–58 seconds the visible ship spans roughly one third to one half of the image width. The opening, keel, foreground occlusion and light below the hull remain legible for at least three seconds. Compare the new performance against the measured RTX 4070 medians of 213.93 FPS at 1440p and 137.02 FPS at 4K. Report any cost alongside the unchanged SC-004 targets.

## Assumptions

The requested deliverable is a directed visual showcase. Driving controls, open-world traversal, a character, Studio UI, mobile and browser targets are outside this scope. The 15-second opening, cut, local targets and 90% tolerance are proposals. The reference does not establish an identical timing protocol or identical workload. Comparison concerns visual density and reported speed, without claiming a controlled engine comparison.

## AdaEngine Design

### Scope and ownership

Use a standalone SwiftPM executable under `Showcases/StormPass`, following [Perihelion](../../Showcases/Perihelion/README.md) for native preview, Movie Maker capture and separate GPU profiling. Target SAGA Vulkan on Windows and SAGA Metal on macOS. Keep scene data, shot timing, specialised passes and Swift Testing coverage in the showcase package. Preserve existing renderer defaults and other showcases. A required shared API or backend contract change returns for design review.

### Rendering constraints and alternatives

- Use AdaEngine's native 3D graph and raster lighting. A fixed corridor allows authored erosion, baked shelter and distant shadowing, with near contact shadows and grouped, culled rock detail. Preserve depth and silhouettes across detail changes. A full real-time path tracer would spend the frame budget on lighting that changes slowly.
- Derive the distant filtered river coverage, near banks, flow and wetness from the same drainage field. Keep the main depth and colour full size. Budget half-width and half-height for selective dynamic reflections, and one third per axis for terrain-relative fog with depth-aware reconstruction. At 4K that means 1080p and 720p, following the [reference breakdown](https://x.com/theLazyLuigi/status/2134437379163201818). Avoid redrawing the entire valley in a mirror camera.
- [Stock sky clouds](../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/Atmosphere.md) do not cast terrain shadows. Use a shared moving cloud field for the sky, low-frequency light on terrain and water, and mist illumination. Amortise slow sky updates without periodic frame spikes. Verify the silhouettes during the ridge reveal and the rover crossing on both backends.
- Use original content and redistributable assets with recorded sources and terms. The supplied photo and linked film inform composition only. The concept images stay in this design directory and never enter the runtime package.

### Revision 3 · Flight over the ford

Keep the existing minute, camera cuts, rain and Contact reveal. Restore the grassy lip, sunlight and drifting low cloud in the approved aerial study. The user also requested much denser grass, less repetitive mountains, birds and dynamic mud on the rover.

- **FR-011** Grass should form connected patches of mixed heights on the ridge, river terraces and muddy verges. Keep water, the two track paths and exposed basalt readable. Break the repeated vertical ribs on the mountain faces with irregular spurs, erosion and strata of varying heights. Retain the silhouette and river corridor.
- **FR-012** A small flock crosses the valley in the opening. Birds glide, bank and flap at different times in three dimensions. Keep them distant enough to give scale and clear of the final ship reveal.
- **FR-013** Wheels throw clods over damp ground. Mud spatters accumulate on the lower body and wheel arches, move with the vehicle, wash back in the ford and build again on the far bank. Rain darkens fresh mud and thins older stains. Keep the beacon and lamps visible. Avoid sliding texture noise or painted screen overlays.

**Validation.** At 4 and 8 seconds inspect moving birds, grass density, varied cliffs, shafts and low cloud. Compare 16, 24 and 29 seconds for fresh body marks, 36 for wash-off and 46 and 58 for new dirt and the rain response. Compare direct captures with continuous playback and check the loop reset. Repeat the two native timing runs against Contact with every effect enabled.

**Scope.** Keep authored motion, bounded geometry and time-based surface marks in the local StormPass scene. A seek must reconstruct the same image without prior frames. This does not introduce general flock simulation, a physics-driven dirt system or new engine APIs. Keep existing hardware, offline and CLI requirements. Update the linked Storm Pass DocC article and package README with examples and limitations, then verify navigation, sample captures and offline documentation.

## Revision 2 constraints

Keep all work inside the showcase and its documentation. Derive tyre impressions from the known route and wheel spacing so a seek needs no earlier frames. Wet shading and surface relief should be visible under changing light. Use bounded, depth-tested rain around the camera, with a distant rain curtain in the existing mist and sky shading. Use original indexed geometry for the vessel with actual negative space and correct depth. Preserve the half-size reflection and third-size fog targets, established command line, offline operation and platform scope. Keep all effects enabled in performance runs.

### Delivery and checks

Publish `Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md` for scene authors, link it from the 3D topics in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, and list the showcase beside Perihelion in the root README. Include a local README with supported devices, asset preparation, launch, timed replay, single-frame capture and interpretation of results. Build DocC, check navigation and run each documented example from a clean checkout.

Verify deterministic shot boundaries, water contact, camera clearance and timing calculations with Swift Testing. Inspect both native runs, collect pass timings separately, and run the repository GPU validation and release 3D benchmark for renderer changes. Report missing platforms, failed targets and any baseline regression before independent review.

Extend the existing Storm Pass article and package README with the new events, still examples at 46 and 58 seconds and limitations of authored tracks and rain. Verify the existing topic and offline catalog. Include shot continuity, weather boundaries, wheel contact and reveal timing in the showcase tests.

### Concept revisions

- Aerial SHA-256 `6216d13509c55195107b82d8e0c84c671f57b452706a4373e2d3028a07b85048`
- Ford SHA-256 `1c13467c6b4d4d619cccbe0695fdfcbb337fac68d29dd184d857993bd387d312`

- Ship SHA-256 `d1176f411fd0bd4cd656fb005ee493fb122705d179dc43f927fc752d58a7e37a`
