# Implementation Plan: Liquid Glass render performance

**Branch** `codex/074-liquid-glass-render-performance` · **Spec** [Approved design](spec.md)

## Summary

Compare the current and optimized glass shaders with the same draw inputs, texture copies and animation. Preserve the existing Gaussian kernel, sampling positions and composition rules. Measure the Windows Vulkan renderer before selecting how much of the shader and capture path to change.

The approved horizontal prefilter extension addresses the sampler bottleneck seen in the initial native measurements. For the eligible 14-pixel kernel, AdaUI requests one bounded scratch target and filters the current capture before opening the glass draw pass. AdaCorePipelines supplies the horizontal and filtered-glass shaders. SAGA's Windows Vulkan device owns capability checks and readiness for the optional target. The original filter still handles the other radii, edge-touching regions, small surfaces, unavailable allocations and incompatible devices.

## Technical Context

The renderer uses Swift 6.2 language mode, AdaUI glass draws and a WESL fragment shader compiled through SAGA. The local Windows toolchain is Swift 6.3.1. Swift Testing covers renderer behavior. Windows Vulkan is the reference for timing. Metal and WebGPU also consume the shared shader.

## Constitution Check

The recorded human approval identifies the [exact design revision](spec.md). The implementation stays in the glass renderer and its tests. The change preserves public APIs, presets and rendering semantics. Existing user documentation remains applicable because setup, styling and visible behavior are preserved. Independent review checks this scope and the measured evidence.

## Project Structure

- `Sources/AdaCorePipelines/Assets/Shaders/glass.wesl` owns the glass fragment workload.
- `Sources/AdaCorePipelines/Assets/Shaders/glass_horizontal.wesl` and `Sources/AdaCorePipelines/CorePipelines/GlassRenderPipeline.swift` supply the optional half-pixel horizontal pass and vertical-only glass variant.
- `Sources/AdaRender/Backends/SAGA/SAGARenderDevice.swift` creates the optional Windows Vulkan resources.
- `Tests/AdaUITests/GlassMetalRenderingTests.swift` owns the existing capture and GPU rendering fixture. Extend it to run a matching Vulkan benchmark and compare images against the baseline.
- `Tests/AdaEngineTests/SceneViewUIOverlayTests.swift` covers the production glass overlay with intervening and foreground UI, resized output and isolated game surfaces.
- `script/gpu_validation_package.py` and `script/validate_gpu.sh` integrate the real GPU test in the focused validation package.
- `script/test_gpu_validation_package.py` verifies that the generated package adds and removes the optional glass and SceneView fixtures with their dependencies.
- `Sources/AdaUI/Render/GlassHorizontalPrefilter.swift`, `GlassBackgroundCapture.swift`, `UIRenderNode.swift` and `UIDrawPass.swift` schedule the optional filter between the capture and glass draw. `Tests/AdaUITests/GlassBackgroundCaptureTests.swift` covers the fast-path boundaries.

## Verification

Archive the exact original shader outside the source tree. Run the same optimized fixture for each variant at the same drawable size and use the same animation, visual settings, copy region and viewport. Warm the hardware, alternate variant order, collect at least three paired series, and record median and p95 from the GPU. Use a timing interval that brackets the background copy and the draw. Keep readback outside GPU timing. Compare a no-glass control and record copied area and count. Preserve raw results.

Verify rendered pixels for regular, clear, zero blur and custom dispersive glass. Exercise fractional sampling, moving backgrounds and layering in the reference comparison and run the existing AdaUI capture and interaction suites. Use the production Studio paths for separate per-window presentation evidence. Run serialized SAGA shader, sprite and golden validation and record platform availability and gaps. Obtain separate review on the final state.

See [research](research.md) and [verification commands](quickstart.md).
