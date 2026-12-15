# Feature Specification: Native 2D camera post-effects

**Feature Branch**: codex/godot-canvas-shader-import
**Created**: 2026-12-15
**Status**: Draft for human review

## User Scenarios & Testing

### User Story 1 - Write a camera effect in WESL (Priority: P1)

A Swift game author writes a small fragment in a local .wesl module, builds it with Ada tools and assigns the resulting effect to a 2D camera. No Godot source, importer or runtime is required. The sample changes a grayscale mix from zero to one while the game runs. The world loses colour while a coloured HUD stays sharp. Removing the effect restores the scene. The native example must build and run with all Godot fixtures absent.

### User Story 2 - Reuse Pixelate (Priority: P1)

An author imports the unmodified [CC0 Pixelate](https://godotlearning.com/shaders/pixelate) through an explicit camera target. The same Swift API controls pixel_size (1–32, default 4), palette_steps (0–16, default 0) and dither (default false). Two cameras may use different values or leave one unaffected. The block grid stays fixed relative to each viewport when the view moves or resizes.

### Edge Cases

An inactive, missing or zero-sized viewport does no effect work. On resize, replace size-dependent resources before the next valid frame and retain in-flight resources through GPU completion. Unsupported target combinations, invalid parameters, mismatched artifacts and compilation failures produce recoverable diagnostics. Reject invalid assignments without mutating the last valid configuration. When rendering cannot apply the effect, present the unaffected scene and HUD and report the failure once per configuration.

## Requirements

### Functional Requirements

- FR-001. Expose one optional effect instance per window-backed 2D camera. Swift can attach, replace, clear and adjust typed parameters without rebuilding the pipeline. Share immutable compiled programs, isolate instance values and capture them consistently for the render frame. Existing cameras default to no effect.
- FR-002. Provide a documented native WESL fragment contract. Ada supplies a full-screen triangle, viewport-local pixel centres with top-left origin, normalized UVs, inverse viewport dimensions, elapsed game time with the existing canvas rollover and a read-only scene texture with nearest clamped sampling at level zero. The fragment returns RGBA. Allow local WESL helper imports, reflected numeric, vector and boolean parameters with explicit defaults. Validate entry points, parameter layouts and reserved bindings at build time. Keep vertex stages, storage writes and additional resources outside this initial contract.
- FR-003. The native host path uses the existing WESL linker and SAGA validation. Package linked WGSL and reflected metadata as a versioned camera artifact for native and browser use. Runtime loading needs no source compiler. Reject sprite artifacts at the camera boundary and vice versa. Preserve source locations in diagnostics and atomically replace output only after successful validation.
- FR-004. Order each affected view explicitly. Finish the scene including 2D lighting, scale to physical viewport pixels, apply the effect once, compose camera UI and window HUD exactly once, then present. Read a completed, resolved image distinct from the writable destination. Confine reads and writes to the viewport. The first contract uses SDR normalized display-encoded sRGB values and straight alpha at the shader boundary. Convert according to target format exactly once. Preserve source alpha in the native sample. Pixelate writes opaque output as authored.
- FR-005. Retain the existing path and allocations for cameras without effects. Reuse resources at steady size. Diagnose Pixel Perfect, texture output, temporal upscaling, rate-mapped or HDR views when an effect is requested. Preserve those modes when no effect is selected. No effect stacks, 3D cameras, depth, history, mip chains, sprite WESL authoring or Studio UI in this revision.
- FR-006. Extend the bounded importer from [031](../031-godot-canvas-shader-import/spec.md) as a second producer of the camera artifact. Support one hint_screen_texture, SCREEN_UV, SCREEN_PIXEL_SIZE, viewport-local FRAGCOORD.xy, explicit level-zero textureLod and bounded constant arrays and indexing needed by Pixelate. Keep the sprite screen-read rejection. Retain resource and loop limits. Reject unprovable indices and unsupported sampling. Pin pixelate.gdshader from the linked archive by SHA-256 385b8749dd00e51dfafb3b43529c6152714f523db104adb230a943fd7c66edad.

### Key Entities

A camera program owns immutable stages and parameter declarations. An effect instance owns overrides. A view owns intermediate render targets and the input snapshot. The source language does not participate in rendering decisions.

## Success Criteria

- SC-001. A native WESL-only sample renders identity at mix zero and grayscale at mix one. Compare RGB within 2/255 and check an unchanged coloured HUD, lit sprites, independent cameras, live edits, clearing, resize, nonzero origins and invalid inputs. Verify no cross-camera sampling or duplicate UI.
- SC-002. Compare Pixelate to Godot reference frames and a CPU calculation at block sizes 1, 3, 4 and 32, partial edge blocks, steps 0, 1, 4 and 16 and both dither settings. Require exact block membership and Bayer phase. Require RGB within 2/255 away from rounding thresholds. For threshold ties, log each differing pixel and explain any one-level difference against the CPU calculation before acceptance. No unexplained differences.
- SC-003. Validate both producers headlessly. Capture Vulkan, Metal and exported WebGPU frames before claiming each platform. Exercise malformed imports and last-good replacement. Run sprite, lighting, UI, Pixel Perfect, full GPU and contributor checks. Report unavailable runs separately.
- SC-004. Compare enabled and disabled frame captures on the same device at 1280 × 720 and 1920 × 1080. Record GPU time, pass count and intermediate memory. Verify one effect draw per enabled view, no steady-state target churn and zero effect draws or extra targets when disabled.

## Assumptions

The user selected camera-only native WESL authoring. The existing Sprite Outline milestone has Windows readback and browser visual evidence. Its outstanding Metal and full-suite checks remain tracked separately. This proposal expands the camera milestone without changing that approved document.

## AdaEngine Design

AdaRender owns the camera-facing contract and target lifetime. AdaCorePipelines owns the 2D graph and full-screen pass. AdaSprite lighting and AdaUI join explicit scene and overlay boundaries. Today Core2DPlugin places UpscaleNode after endPass while lighting and UI share that marker. CameraPlugin also permits aliased texture outputs. A sprite overlay cannot guarantee correct ordering or isolation. A dedicated Godot renderer would duplicate the native path. Use one engine-owned pass and two independent build-time front ends.

Update the durable rendering design in Documentation/Designs/saga-renderer-cutover.md when the contract is accepted. Publish Sources/AdaEngine/AdaEngine.docc/Articles/Developers/CameraPostEffects.md with a standalone WESL example first, Swift attachment and parameter edits, colour semantics, unsupported modes, diagnostics and the optional Pixelate import. Link from AdaEngine.md, WESLShaders.md and GodotCanvasShaders.md. Update Documentation/Tooling.md. Run the exact documented commands, native sample and web export, build DocC and verify navigation.
