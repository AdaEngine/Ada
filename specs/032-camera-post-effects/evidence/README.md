# Camera post-effects verification

## Reproduce the camera readbacks

From the engine checkout, create an empty writable directory for the two baked programs and the raw captures. These commands use PowerShell.

```powershell
$dir = New-Item -ItemType Directory -Force .build-tools/camera-readbacks
$env:ADA_CAMERA_FIXTURES = $dir.FullName
$env:ADAENGINE_SAGA_WINDOWLESS = '1'
$env:ADAENGINE_GOLDEN_SAGA = '1'
$env:ADAENGINE_SHADER_SOURCE_ROOT = (Get-Location).Path
$env:ADA_CAMERA_PROFILE = '1'
python ada_tool.py camera-effect Examples/CanvasShaders/grayscale.wesl "$dir/grayscale.cameraeffect"
python ada_tool.py camera-effect Examples/CanvasShaders/pixelate.gdshader "$dir/pixelate.cameraeffect"
swift test --filter 'CameraPostEffectTests|PostCameraEffects'
$evidence = "specs/032-camera-post-effects/evidence"
$ref = New-Item -ItemType Directory -Force "$dir/reference"
Copy-Item "$evidence/reference.gd","$evidence/project.godot",Examples/CanvasShaders/pixelate.gdshader,"$dir/source.rgba" $ref
godot --path $ref --script reference.gd --rendering-method forward_plus --rendering-driver vulkan --audio-driver Dummy --quit-after 150
python "$evidence/compare.py" $dir $ref
```

Use a Godot console executable and Pillow for the independent comparison. Only the comparison needs Godot. For a headless bake, build AdaShaderGraphBaker with ADAENGINE_HEADLESS=1 in a separate scratch directory and pass its path to each camera-effect command with --baker.

## Results on Windows

Swift 6.3.1, SAGA Vulkan, GeForce RTX 4070. Both headless artifacts matched their native counterparts byte for byte. The standalone WESL CLI test uses a temporary folder with no Godot files. Swift Testing exercised invalid artifacts, parameter validation, identity, grayscale, translucent input, two adjacent views at widths 24 and 37, and 32 Pixelate configurations. The two view layouts are separate graph executions. They do not measure in-flight resize behavior.

The opaque 67 × 35 gradient includes incomplete blocks. For each combination of block size 1, 3, 4 or 32, palette steps 0, 1, 4 or 16 and dithering off or on, the Vulkan readback passed the CPU check. Godot 4.7 stable Forward+ Vulkan and Ada matched exactly at all 75,040 RGBA pixels. The input shader is the unchanged [CC0 Pixelate](https://godotlearning.com/shaders/pixelate) pinned in the [specification](../spec.md).

| Identity | Native WESL | Ada Pixelate | Godot Pixelate |
| --- | --- | --- | --- |
| ![Identity](identity.png) | ![Grayscale](grayscale.png) | ![Ada](ada-pixelate.png) | ![Godot](godot-pixelate.png) |

An extra Godot OpenGL Compatibility run matched 74,998 pixels exactly. [42 pixels](opengl-differences.txt) exceeded 2/255, affecting 43 channels at 16 levels with dithering. All differences had input byte 127 and Bayer value 8. The CPU expression floor(127/255 × 15 + 8.5/16) gives floor(8.001838…) = 8, or byte 136. Both Vulkan implementations returned 136. OpenGL returned 119, one palette step lower. The cause inside the OpenGL renderer is unverified. This comparison fails the stated tolerance.

## Interactive checks

Run `swift run CanvasDemo --grayscale` or `swift run CanvasDemo --pixelate`. With no flags the existing sprite demo runs. The native grayscale control restored a coloured chart while the blue HUD remained sharp. WebGPU displayed both charts with distinct coloured HUDs in a local export built with Swift 6.3.2 under WSL. The temporary launch page forwarded a mode argument and included both baked files in its resource manifest. No exporter change was made. Browser clicks did not produce a verified visual change. No Metal device was available.

The DocC conversion succeeded and the article and navigation were checked. Full platform approval remains open.

## Presentation cost

The opt-in cameraPixels profile ran against a flat green source with a 1:1 display copy. Timings are GPU command-buffer durations in milliseconds on the RTX 4070, upper middle of 10 samples after three warm-ups. Each enabled sample sums the effect and presentation command buffers. The standalone pass uses a separate run. Scene generation, CPU work, UI and swapchain latency are outside these numbers.

| Physical pixels | Display only | Pixelate and display | Isolated Pixelate | Extra BGRA8 storage |
| --- | ---: | ---: | ---: | ---: |
| 1280 × 720 | 0.017408 | 0.034912 | 0.017280 | 3,686,400 bytes |
| 1920 × 1080 | 0.032320 | 0.059232 | 0.034464 | 8,294,400 bytes |

The harness reuses its textures. It encodes one display draw and either zero or one effect draw. The extra bytes are the active intermediate payload calculated as four bytes per pixel, excluding allocator alignment. The normal disabled path needs no intermediate. The fixture preallocates both paths. At each resolution both raw screen captures were byte-identical as expected for a solid source (SHA-256 prefixes 5D9D754BB973 and 1DBED2608940 respectively). The chart test separately confirms spatial sampling. These measurements do not establish whole-game frame time or allocator churn during window resize.

The camera suite passed three tests. A serial run of 32 regression tests covered sprites, shader graphs, overlay capture, shadow math and Pixel Perfect layout. The initial incremental builds had retained an old AdaTilemap object across the Camera layout change. The tile visibility and image tests passed after recompiling the unchanged tile module and removing temporary logging. The stale full validation process was stopped and replaced with a fresh scratch build. The Python run completed 64 tests with two skips.

The clean Windows run of `script/validate_gpu.sh` reported success with 513 tests in 87 suites and 29 skip notices. Both cameraPixels and importedCanvasPixels executed. Comparing the new readbacks against the Vulkan reference again gave 75,040 identical pixels. This build used the repository Windows Swift 6.3.1 toolchain. The last optional timing-only test revision was checked separately in the native package. It counts only complete timing pairs and returned ten samples in each case. Independent review confirmed the parameter and timing fixes. The two Python skips require macOS ditto and Linux /proc. Quick contributor checks succeeded. Full contributor closure and Metal validation are still pending.
