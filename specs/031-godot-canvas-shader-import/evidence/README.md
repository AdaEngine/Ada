# Sprite readback comparison on Windows

Godot 4.7 stable (5b4e0cb0f), OpenGL compatibility and AdaEngine SAGA Vulkan both used the NVIDIA RTX 4070. The comparison uses the unmodified CC0 Sprite Outline from https://godotlearning.com/library/sprite-outline/sprite-outline.zip and the independent tint fixture under Examples/CanvasShaders. Both examples use nearest filtering and time zero.

For the reference, copy project.godot and render.gd together with the two .gdshader files to an empty scratch directory. Run Godot 4.7 there with --script render.gd --rendering-method gl_compatibility. For Ada, follow the developer guide's import and importedCanvasPixels instructions. Interpret the raw readback as 512 by 256 BGRA8, top row first. The rest of the Ada image is the unmodified sprite, picking and tilemap smoke scene and is outside this comparison.

| Half-open crop (x, y, width, height) | Case | Max RGB error (8-bit) |
|---|---|---|
| 376, 112, 32, 32 | Red outside, width 2, diamond, opaque neighbour | 0 |
| 416, 112, 32, 32 | Blue inside, width 1, square, both flips | 0 |
| 456, 112, 32, 32 | Time tint, half alpha, half green modulation | 0 |

All 3072 RGB pixels matched exactly, within the 2/255 tolerance. Automatic instancing and expanded batches had identical full-frame BGRA bytes. Alpha was observed through blending onto black. This evidence does not establish Metal or browser behavior.

## Additional validation

- Windows Swift 6.3.1 built CanvasDemo. The native Vulkan demo showed an orange outside stroke, blue inside stroke and a third tinted sprite. The automated comparison above is the quantitative Vulkan check.
- WSL Swift 6.3.2 exported CanvasDemo. After fixing resource lookup, the updated WASI executable was linked into the same local export. Both packaged materials matched the CLI output. The browser WebGPU canvas at 1280 × 720 displayed all three sprites and the changing tint with no errors in the browser log. This was a visual check.
- The six importer tests passed with the host baker. Eight material, sprite and layout tests passed on Windows. A separate filtered run of the GPU validation package passed 52 tests across 14 suites. These runs overlap.
- DocC conversion and article navigation were verified under Linux. Apple Metal remains unverified on this Windows host.
- The full Windows script/validate_gpu.sh run reported two failures in 512 tests across 86 suites. In guidedRaysFlickerLess the measured value 0.007814539 exceeded the expected upper bound 0.006034272. In indirectLightView the green value 0.007499038 fell below 0.01. Both passed on a separate rerun of the same validation binary with the two test names selected. The cause remains unresolved. No thresholds or reference images were changed. Local logs are .build-tools/gpu/windows-gpu-tests.log and .build-tools/gpu-light-recheck.log.
- The quick contributor profile passed. Full contributor sign-off and Spec Kit closure remain pending T008.
