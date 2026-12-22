# Spatial upscaling

`renderUpscaling(.spatial(renderScale:))` requests lower-resolution window
rendering on devices whose backend provides a spatial upscaler. The scale is
linear and clamped to `0.5...1`. A scale of `0.75` corresponds to approximately
56% of the output pixel count.

On macOS and iOS, SAGA Metal uses MetalFX Spatial on devices that support it.
An ordinary window camera renders at the lower resolution when configured with
`.spatial`. On a device without a native spatial scaler, the same request keeps
native resolution. If a target is incompatible with the scaler, the renderer
presents it with its regular sampling pass. Pixel-perfect cameras keep their
nearest-neighbor presentation.

For a 3D camera, use the portable temporal reconstruction path to render below
output resolution on SAGA:

```swift
camera.temporalUpscaling = TemporalUpscalingSettings(renderScale: 0.75, method: .portable)
```

The portable method uses scene history and motion vectors. At a scale of 1 it
provides temporal antialiasing. The compositor supplies the render size for
cameras using visionOS foveation.

Run `script/validate_gpu.sh` to exercise render sizing and the native SAGA
renderer.
