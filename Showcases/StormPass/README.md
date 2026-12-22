# Storm Pass

A one-minute native AdaEngine landscape showcase with a 15-second aerial reveal and a 45-second rover crossing. Start with the [scene author guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md) for the rendering model and limitations.

Use the engine toolchain in the repository guide. Windows requires Swift 6.3.1, x64 MSVC 14.44 and a Vulkan driver. Metal requires macOS 15 or later and separate hardware verification. Run from the engine root.

```sh
swift build -c release --package-path Showcases/StormPass
swift test -c release --package-path Showcases/StormPass
swift run -c release --package-path Showcases/StormPass StormPass --play full
```

The remaining commands use the built executable on your path. Find its folder with `swift build --show-bin-path -c release --package-path Showcases/StormPass`. Keep the adjacent resource bundles with the executable.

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

To inspect wear, turn towards the wheel and rise from the rubber sidewall to the rim and fender. The tyre has moulded rings, the steel has a brushed finish and the orange paint has small chips along its edges. Move the paused camera to check the sheen. Resume to watch mud wash off at the ford while the underlying chips remain in place.

Press 4 and Space to examine the bank while the rover stands still. Press R to return after looking around. The flight camera stays at least 1.25 metres above the ground here, so the view is higher than the close shot in the film. The detailed plant geometry belongs to the live scene.

The camera stays within the landscape and above the sampled ground. It can pass through rocks and the ship. Use Space after selecting 3 to stay near the end of the sequence. Closing the window exits. With no arguments the player keeps the directed movie.

Keep this Swift package in the engine checkout. The named dependency points two folders up so Studio can recognize the local engine on every open. To regenerate the six GLBs after a landscape change, run the following command. It overwrites the generated models and preserves Main.ascn.

```sh
swift run -c release --package-path Showcases/StormPass StormPass --studio-models Showcases/StormPass/Assets/Models
```

## Ridge and weather

The Highlands edit opens over the braided river. At six seconds it cuts to a slow move along the grassy ledge. Compare the bands of light on the river with the thin cloud along the cliff faces. In the chase, the plants grow in clumps beyond the wheel paths. Wet gravel stays exposed at the crossing. Fly close to either wall to see the moss cushions and grass over the shaded ledges. Nearby patches follow the terrain triangles. Look across the slope to see the fine shoots along the cushion edges. Light from the sky brings out their shape in the shade. As you pull back, the shoots blend into the mottled turf. The mist pass integrates clouds along the view ray and uses the slope to move them downhill.

## Follow the river

At four seconds, look past the loose basalt on the lip. Follow the main stream around the gravel islands toward the sea. At eight seconds, compare the rock faces on the right with the grass on the left. The crossing at 36 seconds uses the same terrain as the opening shot. For a closer look, capture both views at native resolution.

```sh
StormPass --still 8 branches.bgra 3840x2160
StormPass --still 36 rocks.bgra 3840x2160
```

## Birds and mud

Look for the flock above the river at 4 and 8 seconds. Compare the lower panels of the rover on the approach at 16, 24 and 29 seconds. The river washes most of the deposits away at 36 seconds. Fresh mud hits the arches on the far bank. Compare the body at 46 and 58 seconds to follow the rain. Use the still commands below to repeat these events without playing the full minute.

## Contact

Watch the tread at 24 seconds, the ford at 36 and the squall at 46. Look for navigation lights after 49 seconds. The retreating shower reveals a ship beyond the ridge. At 58 seconds the camera looks along the two wet ruts. The marks follow a fixed straight route. The rain uses a moving volume around the camera and a distant veil. Neither effect needs a previous frame. The ship is original geometry generated in Contact.swift.

## Controls and capture

Close the preview window to stop. Use an unused output path in an existing directory. Sizes use lowercase x, each dimension from 64 through 4096. Use 16:9 to match the intended framing.

```sh
StormPass --play aerial 1280x720
StormPass --play chase 1280x720
StormPass --still 4 flock.bgra 1920x1080
StormPass --still 8 ridge.bgra 1920x1080
StormPass --still 16 moss.bgra 1920x1080
StormPass --still 26 wheel.bgra 1920x1080
StormPass --still 29 mud.bgra 1920x1080
StormPass --still 46 rain.bgra 1920x1080
StormPass --still 58 contact.bgra 1920x1080
StormPass --take full 1920x1080 film.bgra
ffmpeg -f rawvideo -pixel_format bgra -video_size 1920x1080 -framerate 30 -i film.bgra -c:v libx264 -crf 16 -pix_fmt yuv420p film.mp4
```

At 15 seconds the camera skims moss and a shallow puddle. The film cuts to the chase at 18 and rides beside the left wheels from 24 to 30. Watch the front tyre climb a rock step before the body rebounds. The ford shot starts at 30. Shallow water reveals the bed, deeper water reflects the mountains and a wake spreads behind the wheels. For a moving close view run `StormPass --play chase`.

Still timestamps are absolute seconds from 0 inclusive to 60 exclusive. Takes contain packed BGRA8 rows at 30 frames per second with no audio. A full 1080p take uses 14,929,920,000 bytes. A failed take can leave a partial file. Movie Maker also accepts `--write-movie` as the first flag with its normal recording options.

## Performance

```sh
StormPass --benchmark aerial 2560x1440
StormPass --benchmark chase 3840x2160
StormPass --benchmark full 1920x1080
StormPass --profile chase 2560x1440
StormPass --present aerial 1920x1080 1.5
```

Use a release build on an idle machine. Record the revision, GPU and driver with the console log. Main colour and depth run at the requested size. Selective planar reflections use half the width and height. Terrain fog uses one third in each dimension. Odd dimensions round up. At 4K the secondary views are 1920 x 1080 and 1280 x 720. The generated 1024² texture stores noise. There is no frame generation or whole-frame upscaling. FXAA runs after the scene.

The full presentation also reports the aerial and chase intervals for each pass, split at the first frame across the cut. The optional last argument of `--present` is the desktop scale, from 1 to 4. Set it to 1.5 for 150% scaling. The requested size is physical pixels. Preview sizes are logical units. Keep the window visible and unchanged. Check that the Windows log reports immediate presentation. A mismatched drawable, FIFO fallback, timeout, interruption, or GPU error invalidates a comparison. The meter counts queue completions after presentation requests. It cannot verify display scanout. Offscreen numbers exclude window presentation and must be labelled separately.

## Asset provenance

The package contains the following [CC0 assets from Poly Haven](https://polyhaven.com/en/license).

- [Overcast Soil Pure Sky](https://polyhaven.com/a/overcast_soil_puresky) supplies the upper hemisphere, cropped from the tone-mapped panorama to 4096 x 1024. The shader adds moving clouds and controls the light.
- [Rocky Gravel](https://polyhaven.com/a/rocky_gravel), [Dry River Pebbles](https://polyhaven.com/a/dry_river_pebbles), and [Lichen Rock](https://polyhaven.com/a/lichen_rock) by Rico Cilliers supply 1K diffuse and OpenGL normal maps. The shader preserves brown seams and light flecks in the wet basalt. The earlier Dark Rock 02 and Mossy Rock files remain available for comparison.
- [Rock Moss Set 01](https://polyhaven.com/a/rock_moss_set_01) provides six shapes at two triangle budgets. [Coastal Cliff 02](https://polyhaven.com/a/coastal_cliff_02) provides a reduced coastal face. Blender decimation keeps each cliff near 1,650 triangles and the rocks near 85 or 490 triangles.

[Moss 003](https://ambientcg.com/view?id=Moss003) from [ambientCG](https://docs.ambientcg.com/license/) supplies CC0 1K colour and OpenGL normal maps for the ground cover. The player builds the cushion silhouettes, shoots and folded leaves at load time.

The instrument assembly uses the mast, camera, arm and antenna from [tevy Six-Wheel Planetary Rover v1](https://tevy.dev/models/planetary-rover), CC0 1.0. The package uses the transformed geometry with new surface colours. The vehicle chassis, wheels, sedges, river, terrain and animation are original. Scans.swift describes the packed mesh format. The supplied photograph, reference video and design concepts never enter the runtime package.

SwiftPM copies the Scans folder into the scene bundle. No manual download or network connection is needed at runtime.

### Local Nordic scans

The optional dressing uses the owner's local Megascans archives. With Python 3.10+ and Pillow installed, run `python Tools/prepare_nordic.py /path/to/archives` from this package and rebuild. Use a directory with one matching ZIP per identifier. The tool reads archive members without extracting or running their contents. It creates a private, ignored `Sources/StormPass/Scans/Nordic` folder. Omit it when distributing the CC0 version. The default checkout uses the bundled meshes and maps.

- Wild grass vlkhcbxia, dune sword sedge ueyoebmia and weeds uldlfcwja supply clump geometry, cutouts, normal and roughness maps. The qjctz2 fern supplies two frond masks and leaf textures.
- Nordic beach uktjfiu and ulznddxva supply formations and rocks. ukohbbi and ve3qdhmqx supply shallow pebble patches. These use the source UVs with colour, occlusion, normal and roughness.
- Forest rock zcoobd1, zcgnbgy, zcgmefc, xiembdz and zcoobgh provide tiled cliff and mossy stone surfaces. Nordic Moss sfdjeaga uses both 4K downloads, the plain archive for normal and occlusion and the UE high archive for base colour and height.

Run the package tests with `STORM_NORDIC=1` after rebuilding with the local files to include the bank geometry check. Compare the ridge at 8 s, the water at 16 s and the wheel at 26 s in a still or use flight presets 4 and 5.
