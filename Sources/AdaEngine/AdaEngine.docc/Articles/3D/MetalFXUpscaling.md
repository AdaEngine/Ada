# MetalFX Upscaling

Render the scene at a reduced resolution and reconstruct the output at the camera's full size. SAGA Metal uses Apple MetalFX on compatible macOS and iOS devices.

## Configure a 3D camera

```swift
camera.temporalUpscaling = TemporalUpscalingSettings(renderScale: 0.75)
```

The default `.automatic` method selects MetalFX Temporal when the device and camera targets support it. The renderer uses color, depth, motion, and a reactive transparency mask. Each camera keeps its own history and resets it after a cut, resize, or change to `resetGeneration`. UI is composed at output resolution after temporal reconstruction.

Set `method: .metalFX` to request MetalFX explicitly. Use `.portable` to select the built-in shader reconstruction. Automatic and explicit MetalFX selection use portable reconstruction when MetalFX cannot be used. Read `TemporalReconstructionStatuses` in the render world to inspect the active method and fallback reason.

## Configure spatial upscaling

Use `renderUpscaling(.spatial(renderScale: 0.75))` for a window without temporal reconstruction. MetalFX Spatial uses the current color image. A device without a native spatial scaler renders at native size. Pixel-perfect cameras retain nearest-neighbor presentation and foveated cameras use the compositor's sizing.
