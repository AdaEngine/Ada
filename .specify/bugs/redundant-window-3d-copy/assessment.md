# Redundant fullscreen copy at native 3D window resolution

- **Result**: in-contract

## Reproduction

Run the built-in 3D graph on a BGRA8 window at native size, with a full viewport, no camera effect and no color load. The camera creates a second BGRA8 texture and sends an Upscale Pass after compositing. The Windows Vulkan Pica Pica and Many Lights traces contain this extra pass on every frame. They submit six and five batches per frame respectively.

## Contract

The built-in camera graph must preserve the window's final pixels, scene and overlay order, render completion and lifetime of the frame-local drawable. It already draws to the final attachment for texture cameras and compatible 2D windows. The fullscreen shader copies the scene without blending. The same size and format need no scaling or conversion.

## Remediation and checks

Use the frame's existing output attachment only for compatible whole-window built-in cameras that clear their own color. Keep separate storage for post-effects, reconstruction, subviewports, scaling, foveation and cameras that depend on the previous color. Do not retain a surface in the cache across frames. Verify target identity, retirement and attachment replacement. Measure the submission count separately from frame rate and compare the final output at a fixed camera pose.
