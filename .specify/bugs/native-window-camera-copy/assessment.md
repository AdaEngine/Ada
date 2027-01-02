# Bug Assessment: Redundant native-resolution window copy

- **Slug**: native-window-camera-copy
- **Source**: https://github.com/AdaEngine/Ada/issues/322
- **Verdict**: valid
- **Severity**: low
- **Result**: in-contract

A window-backed camera allocates a BGRA scene texture even when the drawable can be used as the scene's final attachment. The built-in 2D graph then submits an equal-size fullscreen draw before the window overlay.

## Reproduction

Run the built-in 2D camera preparation against a full-size BGRA window drawable with upscaling disabled. The main and output textures are distinct, which triggers the fullscreen draw in `UpscaleNode`.

## Root cause and remediation

`Sources/AdaRender/Camera/CameraPlugin.swift` prepares separate targets regardless of whether presentation needs a copy. For a full-window built-in 2D camera with compatible format and independent color clearing, alias the frame's main target to its drawable under native-resolution settings. Exclude viewport composition, scaling, reconstruction and post-effects. Keep camera and UI graph ordering and avoid caching the frame-local drawable. Retire a previous intermediate using the existing frame retirement path.

Exercise preparation and cache handoff in `Tests/AdaRenderTests/CameraTargetAvailabilityTests.swift`, including a fresh drawable, drawable loss, and transitions to paths that still need an intermediate. GPU validation should check output and pass behavior on the native renderer.

## Bevy comparison and expected cost

Bevy shares intermediate color attachments across compatible cameras targeting the same output. Its usual `Write` path still draws a fullscreen triangle into the output and can apply color-space conversion or blend with earlier cameras. `CameraOutputMode::Skip` suppresses a camera's output write while a later camera presents the shared intermediate. [Bevy view targets](https://github.com/bevyengine/bevy/blob/8081542c2376e82527313934e034681de55f27b8/crates/bevy_render/src/view/mod.rs#L1289-L1432), [output mode](https://github.com/bevyengine/bevy/blob/8081542c2376e82527313934e034681de55f27b8/crates/bevy_camera/src/camera.rs#L859-L887), [upscaling](https://github.com/bevyengine/bevy/blob/8081542c2376e82527313934e034681de55f27b8/crates/bevy_core_pipeline/src/upscaling/node.rs#L29-L105).

The Ada fast path removes one fullscreen draw, one render pass and the dedicated BGRA8 camera color texture. The allocated texel payload is 7.9 MiB at 1080p and 31.6 MiB at 4K. The eliminated texture write and read account for about 15.8 MiB and 63.3 MiB of logical texel traffic per frame, respectively. Cache, compression and tile storage affect physical memory traffic and frame time.
