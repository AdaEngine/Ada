# Camera Look Presets

Give a 3D camera a cinematic look in one step. A look preset sets a camera's
exposure, bloom and vignette together, similar to what a new camera shows in
engines such as Unreal Engine 5: the image adapts to bright and dark areas,
bright lights glow softly and the corners darken slightly.

A preset only copies values into the camera's `Environment3D.postProcess`. The
scene stores those values, not the preset's name, so you can edit any of them
afterwards and a scene made with a preset opens in any engine version.

## Presets

| Setting | Neutral | Filmic |
| --- | --- | --- |
| Tone mapper | ACES | ACES |
| Exposure compensation | 0 EV | 0 EV |
| Auto exposure | Off | On, −3 to +3 EV |
| Adaptation when the scene darkens (`speedUp`) | 1 | 1 |
| Adaptation when the scene brightens (`speedDown`) | 2.5 | 3 |
| Bloom | Off | On: intensity 0.3, threshold 0.8, soft knee 0.5, scatter 0.7 |
| Vignette | 0 | 0.4, radius 0.75, smoothness 0.4 |

**Neutral** is the engine default: `PostProcess3D()` and a new `Environment3D()`
use it, so existing scenes are unchanged.

A preset owns only the settings in the table. Applying one leaves color grading,
the color-correction LUT and curves, depth of field, lens effects and motion
blur exactly as they were. Motion blur is not part of **Filmic**.

## Apply a Preset in Ada Studio

1. Select a camera that has an **Environment 3D** component.
2. In the Inspector, open **Look Preset** at the top of Environment 3D and
   choose **Filmic** or **Neutral**.

Choosing a preset is a single edit: one **Undo** restores all previous values.
If you then change any setting from the table, **Look Preset** shows
**Custom**. Your edit is kept; choose a preset again to replace it.

**Add Entity → Camera 3D** creates a camera that already has Environment 3D
with the **Filmic** look. 2D cameras are unchanged.

## Apply a Preset in Code

```swift
var environment = Environment3D()
environment.postProcess = PostProcessPreset3D.filmic.applied(to: environment.postProcess)

app.main.spawn(
    "Camera",
    bundle: Camera3D(camera: camera, transform: Transform(position: [0, 2, 5]), environment: environment)
)
```

`PostProcessPreset3D.filmic.settings` returns the full preset values on top of
the engine defaults. `PostProcessPreset3D.matching(_:)` returns the preset that
a `PostProcess3D` value currently matches, or `nil` after you edit a preset
setting.

## Cost and Limitations

- No new render pass is added. **Filmic** turns on the existing bloom chain and
  auto-exposure meter, which cost one downsample/upsample chain and one small
  metering pass per camera. These run on every supported backend: Metal and
  Vulkan through SAGA, and WebGPU in the browser.
- The look is close to Unreal Engine's default, not identical. AdaEngine uses
  an ACES fit rather than Unreal's adjustable filmic curve, and it has no lens
  flares. Screen-space reflections stay a separate Environment 3D setting.
- Field of view is not part of a preset. AdaEngine measures
  `PerspectiveProjection.fieldOfView` vertically (70° by default, about 102°
  wide at 16:9). Unreal's 90° horizontal default is about 59° vertical.
- Auto exposure starts at 0 EV and adapts over a few seconds. For screenshots
  or tests that need a stable first frame, set both adaptation speeds to
  `.infinity`.
