# Native 3D presentation checks

- **Result**: verified

The Debug test reproduced seven failed expectations on the original camera implementation at 74d672afb. All nine camera tests passed after switching to the drawable. An additional transition test then reproduced 15 failures on that intermediate version. With shared retirement and completion handling all ten tests passed twice. They cover surface replacement and loss, the frame-local drawable, attachment reuse, resizing after the drawable leaves the cache, and retiring temporal and intermediate textures exactly once. A camera that loads color or requests temporal upscaling still uses separate storage.

The Vulkan counter runs at 1440 × 810 removed one pass, one fullscreen draw, one descriptor set and one queue submission per frame. Pica Pica went from six submissions to five with 489,039 indices. Many Lights went from five to four with 415,014 indices. The same change held with the denoiser disabled. Native 1920 × 1080 captures of the static and rotating 40,000 cubes and the fixed poses of 120 and 2,000 foxes were byte-identical.

Both scenes matched byte for byte with the world radiance cache disabled. With it enabled Many Lights matched, while 303 of 1,166,400 Pica Pica pixels changed by more than three channel levels relative to 74d672afb. Relative to the pre-optimization build 809 pixels changed, compared to 613 and 1,237 for two repetitions of the original. These checks cover fixed poses on Windows. The contributor platform matrix remains outstanding.

The revised Windows rendering selection passed 517 tests with 32 skipped. The Vulkan smoke test encoded 120 of 120 frames with the portable denoiser and world-space cache at 1440 × 810. SwiftLint reported the same 23 warnings as the baseline, all in CameraEffects3DRenderNode.swift.
