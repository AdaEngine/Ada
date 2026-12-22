# Storm Pass

Follow a survey rover from a coastal overlook into a shallow river. Storm Pass is a standalone native example for scene authors who want to compare a high aerial view and a fast ground-level shot of the same terrain.

## Run the scene

Use a checkout of AdaEngine with its Swift toolchain and native graphics driver. On Windows, open an x64 Developer PowerShell with MSVC 14.44 and Swift 6.3.1. The native backend is SAGA Vulkan on Windows. The package also targets macOS 15 or later through SAGA Metal. Verify Metal on a Mac before relying on its output or performance. The showcase does not target browsers.

From the repository root, run the following command.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --play full
```

The Highlands edit opens above the river, cuts to the grassy ledge at 6 seconds and shows the wet bank at 15. Follow the rover from behind at 18, beside the left middle wheel at 24 and across the ford from 30. The rain begins at 42. The film restarts at 60 seconds. Replace `full` with `aerial` or `chase` to repeat one segment. Close the window to stop. Building for the first time requires access to the package dependencies. The executable uses local resources and generates its scenery without a network connection.

## Change the shot

Open `Showcases/StormPass/Sources/StormPass`. Start in `Timeline.swift` to adjust the camera and wheel samples. Heights in `Valley.swift` are in metres relative to the water. A negative value represents a submerged surface. The terrain mesh stores bed height separately from its visible surface so the shore follows the same elevations the tyres sample. Check both the crest reveal and the crossing after changing the drainage field.

The local render node draws indexed geometry into the native HDR scene before tone mapping. A compute pass builds a repeating noise field. The surface shader combines it with an overcast panorama and four pairs of colour and normal maps. Scans.swift loads these maps and builds mip levels for the terrain. The package README lists the CC0 sources and changes to the meshes. Preserve the SwiftPM resource bundles when moving the executable. The rover travel and spray phase come from film time. For a 3840 x 2160 frame, the reflection pass projects the rover, selected rocks and reduced terrain across water level into a 1920 x 1080 target. Ripples displace its sample coordinates. The sky fills uncovered pixels. The 1280 x 720 fog pass takes six samples for the valley mist and up to twelve for low cloud. Near cloud elevations two of those samples cover the first 152 metres at most, including when you look up from inside the mist. It stores inverse range for depth comparisons across the skyline. The main shader rejects fog that crosses a steep depth edge. Adjust those passes in Weather.swift and their resolution divisors in StormRender.swift. The reduced meshes trade fine reflected detail for a lower geometry cost. The wake is specific to this route. These effects do not simulate free driving or general fluid dynamics.

## Explore the valley

Open the project from the engine root with `adastudio Showcases/StormPass`. If Studio restores a code tab, open **Assets → Scenes → Main.ascn** and choose **3D**. Hold the right mouse button over the viewport and move the mouse to look around. Use WASD to fly, E to rise, Q to descend and Shift to travel faster. The hierarchy contains the six separate models plus the sun and camera.

The viewport is an editable snapshot. The rover is near the origin on its approach to the ford. The distant ship is included for scale. Terrain and river use the same height field as the film, with fewer samples, simplified surface colours and a flat water surface. The live player rebuilds the scene from Swift. Moving a model in the editor affects only the snapshot.

For the full lighting, rain, reflections and moving rover, launch the release player from the repository root.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --fly 1440x810
```

| Live control | Action |
| --- | --- |
| Right mouse and drag | Look around |
| W/S and A/D | Fly along the view and strafe |
| E/Q | Rise and descend |
| Shift | Accelerate from 14 to 180 metres per second |
| 1, 2, 3 | Jump to the ridge, crossing or Contact reveal |
| 4 | Look down at the mossy bank at 16 seconds |
| 5 | Inspect the left wheels at 26 seconds |
| Space | Pause the action while keeping the camera free |
| R | Restore the last selected view and its time |

Press 5 and Space together to freeze the rover on the rock steps. Move along the left side and look away from the beacon. Its orange halo should disappear. Press R to restore the wheel view. This is a fixed starting position at a safe flying height. Resume time to let the vehicle drive away. The film cuts never move the free camera.

### Inspect the rover finish

Pause at preset 5. Strafe away from the wheel and turn towards its centre. Trace the dark moulded rings on the rubber, the brighter machined lip and the recessed bolt seats. Rise to the fender and move sideways. The broad sky reflection should shift across the orange paint while chips and small rusty spots stay on the edges. Resume playback to see the rubber turn and the mud rinse away at the ford. Use the 26-second still below for a repeatable view.

In Rover.swift, the fourth normal component selects the surface finish. The fourth material component identifies the axle. StormShader.swift undoes the wheel rotation or chassis tilt before sampling wear, so the marks follow each part. Wetness and mud follow the shot clock. The close relief and shaded recesses are part of the live rendering and do not change tyre contact or introduce new controls.

Press 4 and Space to examine the bank while the rover stands still. Press R to return after looking around. The flight camera stays at least 1.25 metres above the ground here, so the view is higher than the close shot in the film. The detailed plant geometry belongs to the live scene.

The camera stays within the landscape and above the sampled ground. It can pass through rocks and the ship. Use Space after selecting 3 to stay near the end of the sequence. Closing the window exits. With no arguments the player keeps the directed movie.

Keep this Swift package in the engine checkout. The named dependency points two folders up so Studio can recognize the local engine on every open. To regenerate the six GLBs after a landscape change, run the following command. It overwrites the generated models and preserves Main.ascn.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --studio-models Showcases/StormPass/Assets/Models
```

## Frame the moss at the water's edge

Start the chase to see the bank at ground level. For a repeatable comparison, capture a still with a fresh output filename.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --still 16 moss.bgra 1920x1080
```

Look at the outline of the moss against the track. Each cushion in Moss.swift has an uneven surface. Fine shoots grow from points on its triangles, so they follow the folds as you move around it. The seed belongs to this patch. Changing the density here leaves the stones and plants farther down the valley in place.

Keep individual leaves and shoots local to the close view. StormRender.swift skips this group when the film camera has passed it and checks distance in free flight. For the rest of the valley, Highlands.swift samples the actual ground triangles. A signed material channel separates sheltered moss beds from exposed stone steps. Check either side of the gorge in flight. Approaching a slope brings out short grass and cushions from the same cover field. Look across the edge of a cushion to see the fine shoots catch light from the sky. Shoots grow across the crown and down its rounded shoulders. Watch the grass beside it in the eight-second view. Narrow blades curve at different heights and turn edge-on as the camera passes.

The optional Nordic scans add wild grass, sedge, weeds, fern fronds and beach rocks to these patches. To compare the close views, capture the ridge at 8 seconds, then select camera 4 and move sideways over the puddle. The fern leaflets have gaps between them. The roots stay on the slope as the wind moves the stems. Camera 5 looks down the open tyre path.

If you have the matching archive set, run `python Tools/prepare_nordic.py /path/to/archives` in Showcases/StormPass with Pillow installed. Rebuild the player after preparing the scans. Keep the generated Nordic folder private. For a comparison with the bundled materials, move that folder outside Scans and rebuild. See the package README for the archive identifiers.

The renderer keeps up to 25 patches in a five-by-five grid around the camera. Each patch spans nine metres on a side and has a stable world seed. The plants gradually sink into the turf between about 7 and 17 metres from the eye. Varying that distance across the slope softens the transition. Beyond those patches the slope uses the field with surface colour and normal maps. The small reflective patch in the gravel samples the cloudy sky. Only the river uses the separate planar reflection pass.

[ambientCG Moss 003](https://ambientcg.com/view?id=Moss003) supplies fine plant detail. [Poly Haven Lichen Rock](https://polyhaven.com/a/lichen_rock) adds pale colonies and traces of iron brown to the basalt. Both supply offline CC0 colour and OpenGL normal maps. Preserve the differences between the red and green channels when adjusting the stone.

## Shape the river and banks

In Valley.swift, the floodplain function combines nine stream beds with a shared valley bend. The width and lateral motion of each branch control where streams join and divide. Negative heights put a channel under the water plane. Preserve the shallow ford near the centre line when moving the banks. The braidedFloodplain test samples eight transverse sections and counts spans at least ten metres wide. Inspect the eight-second view too. The test only measures the bed, so it cannot detect glare or a shoreline that vanishes between mesh samples.

For the cliffs, StormShader.swift blends colour and normal samples from separate projections on horizontal and steep surfaces. Inspect the shadowed wall behind the rover at 36 seconds before changing the mip bias. Excessive detail can flicker as the camera moves. To place loose rocks, supply their centres and radii to the terrain builder. It darkens nearby ground vertices once at load time. Keep that approximation for stationary rocks and use the moving rover shadow for vehicle contact.

## Light the ridge

At eight seconds the camera is just above a grassy shelf. Change the shelf in Valley.height and adjust the matching camera arc in Timeline.swift together. Check the lowest point of the flight before increasing grass or boulder height. The terrain grid has extra samples near the ridge. Seeded tufts of tapered blades occupy the shelf and the sheltered river banks. Leave the wheel paths and the waterline clear.

StormShader.swift favours moss on upward-facing ledges and varies the cover with rock texture and moisture. The opening in the cloud deck and the light shafts share an angular position. Check the light on the river after moving the sun. Weather.swift integrates low cloud along the view ray up to terrain or a 5.2 km limit. A height texture also stores the local downhill vector. Noise drifts along that vector and sinks across elevation bands. Move sideways across the wall to see the fog pass behind nearby spurs. The third channel of the fog view carries extinction. Reduced terrain can miss individual rock edges. The overhead cloud layer is sampled separately.

## Follow the running gear

Capture the exact tracking angle with the release executable.

```sh
StormPass --still 26 wheel.bgra 1920x1080
```

Look at the gap between each tyre and its wheel arch. The roadRise function in Valley.swift shapes the same shelves for the mesh and the six contact points. Timeline.swift samples the recent track behind each axle to model lag and a damped rebound. The body pitches and rolls while the lens follows a smoother path. Check clearance with the fenderClearance test after editing the body, suspension response or tread blocks. It rotates the six tyre meshes under the moving fenders at 60 samples per second. This approximation assumes the recorded forward speed and straight route. The lamp follows the body pose.

At 36 seconds, compare the gravel at the waterline with the deeper reflection under the rover. StormShader.swift uses bed depth and viewing angle to blend transmitted light with the displaced reflection. The ripples follow the flow. Tyre contact disturbs the surface and rain adds rings. The shallow roadside puddle has its own still sky reflection.

## Animate the flock and wheel spray

At 4 seconds, follow the birds above the river. Each bird in Contact.swift has a single seed shared by its body, tail and wing sections. StormShader.swift uses that seed to vary gliding, flapping and banking. The flock follows a short authored route.

At 16, 24 and 29 seconds compare the wheel arches and lower panels. Rover.swift supplies emission seeds for all six wheels. The vertex shader places each clod relative to its tyre contact and the river height. The surface shader recovers the local coordinates of the body and rotating wheels, then applies seeded mud spots in those coordinates. FilmFrame.dirt controls deposition, rinsing, wetness and runoff. The water rinses most of the first layer away by 36 seconds. Rain darkens fresh deposits and elongates streaks. The shader reconstructs these events from the shot clock. Individual airborne clods do not drive a collision simulation.

## Stage the reveal

Follow the two wheel paths at 22 seconds. The shader measures distance behind each axle in world space. The front axle presses the mud and the next two deepen the same tread. At the waterline the material switches to the wake. When changing the path, move the extra terrain samples under the tyres and update the tread coordinates in StormShader.swift. The impressions assume a straight route with no reversing.

At 42 seconds the shower begins. The four values in FilmFrame.contact drive rainfall, accumulated wetness, hull visibility and navigation lights. Weather.swift moves seeded drops through a bounded volume around the camera. The streaks test scene depth. Distant rain uses fog and sky shading. Surface rings share the rain clock and are independent of individual drops. These choices keep a direct seek repeatable.

Watch the lights as the rain clears from 49 to 54 seconds. Contact.swift builds the ship from solid plates. Leave the space between the upper and lower sections open so the sky shows through. Scrub the last six seconds to check the silhouette against the left ridge and the rover against the mud.

## Capture and compare

For a single 1920 × 1080 frame at 36 seconds, choose an unused filename.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --still 36 ford.bgra 1920x1080
swift run -c release --package-path Showcases/StormPass StormPass --still 46 rain.bgra 1920x1080
swift run -c release --package-path Showcases/StormPass StormPass --still 58 contact.bgra 1920x1080
ffmpeg -f rawvideo -pixel_format bgra -video_size 1920x1080 -i ford.bgra -frames:v 1 ford.png
```

Check the ripples, spray and the silhouette of the rover against the far bank. Compare times 8, 24 and 54 seconds to see the ridge, approach and exit. Capture reads back the image and includes file I/O. Use a separate run for throughput.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --benchmark chase 2560x1440
```

The offscreen benchmark plays a full warmup and three timed passes. It reports the median of three frame rates. Each rate includes the final queue drain and image readback. The interval distribution measures host updates. Use `--profile` for separate GPU pass timings and `--present` for window presentation queue timing. Record the GPU, OS, driver, source revision, output size and presentation mode beside the results. Avoid other GPU workloads and discard interrupted runs. See the package README for scaling and capture options.
