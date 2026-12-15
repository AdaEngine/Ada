# Write a 2D camera post-effect

Apply a fragment to the completed scene while keeping the HUD sharp.

In desktop Studio, select **Shader Editor** below the scene. Choose 2D Camera for either WESL or Godot. After import assign the result to Post-effect. Live changes preview in the scene. Save the shader and scene before export. For sprite materials see <doc:WESLShaders>.

## Start with WESL

A camera effect takes normalized viewport coordinates and returns a straight-alpha RGBA colour. Ada supplies the full-screen triangle, a nearest clamped sampler and the scene at level zero. This module is the entire grayscale effect in `Examples/CanvasShaders/grayscale.wesl`.

```wgsl
// @param amount float 1
fn effect(uv: vec2f) -> vec4f {
    let color = scene(uv);
    let gray = dot(color.rgb, vec3f(0.299, 0.587, 0.114));
    return vec4f(mix(color.rgb, vec3f(gray), clamp(amount(), 0.0, 1.0)), color.a);
}
```

Build the module from the repository root and run the sample. This path needs only the native WESL source and the resulting camera asset.

```sh
python ada_tool.py camera-effect Examples/CanvasShaders/grayscale.wesl Examples/CanvasShaders/GameAssets/grayscale.cameraeffect
swift run CanvasDemo --grayscale
```

Press **Toggle grayscale** to switch between the original and gray chart. The blue button is drawn afterward. The sample reads its packaged bytes from the GameAssets directory under Bundle.module. For your own game, pass those bytes into the effect before spawning the camera.

```swift
let effect = try CameraPostEffect(data: data)
var camera = Camera()
try camera.setPostEffect(effect)
world.spawn(bundle: Camera2D(camera: camera))
try effect.setValue([0.5], for: "amount")
```

Keep the effect reference to change values on later frames. To create independent controls for another camera, use `try CameraPostEffect(artifact: effect.artifact)`. Call `try camera.setPostEffect(nil)` on the live camera component to clear it. A rejected parameter leaves the previous value intact.

## Use the scene and parameters

The effect sees the lit scene after scaling, in normalized SDR display values. UV starts at the top left. Use `screen_size()` for physical dimensions, `pixel_size_uv()` for the UV step of one pixel, and `floor(uv * screen_size()) + vec2f(0.5)` for local pixel centres. `elapsed()` returns world seconds modulo 3600. Use `camera.windowViewport` to select a physical window rectangle. Empty intersections skip the view.

Declare up to 32 parameters, one per line, using `// @param name type defaults`. Types are `float`, `int`, `bool`, `vec2`, `vec3` and `vec4`. Supply one number per component, separated by spaces. Use 0 or 1 for booleans. A declaration generates a typed zero-argument getter with the parameter name. Place local helper modules beside the source and import them with `package::` as described in <doc:WESLShaders>. Ada owns all bindings and stage entry points. Package the linked .cameraeffect file with your app, including browser builds.

## Import Pixelate instead

The optional Godot route uses the same camera API. The included [CC0 Pixelate](https://godotlearning.com/shaders/pixelate) reads the screen and therefore needs the camera target.

```sh
python ada_tool.py camera-effect Examples/CanvasShaders/pixelate.gdshader Examples/CanvasShaders/GameAssets/pixelate.cameraeffect
swift run CanvasDemo --pixelate
```

Change `pixel_size` from 1 to 32, `palette_steps` from 0 to 16 and `dither` between 0 and 1. Zero palette steps retains sampled colours. The default block size is 4. The importer supports one nearest, non-repeating screen input, explicit level-zero sampling and bounded constant array indexing. See <doc:GodotCanvasShaders> for sprite-only effects.

## Recover from errors

Use one effect per window-backed SDR 2D camera. Pixel Perfect, texture output, temporal reconstruction, rate maps, HDR, depth and effect chains are outside this contract. For a build failure, fix the reported input and rerun the command. The CLI replaces the output only on success. A camera cannot load a sprite material. A failed runtime pipeline leaves the scene available for presentation.
