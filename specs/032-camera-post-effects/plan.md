# Implementation Plan

## AdaEngine Design
Add native WESL authoring with an effect(uv: vec2f) -> vec4f function, host-provided scene sampling and typed uniform getters. The explicit Godot camera translator produces the same module contract. Use SAGA compiler reflection on the host. Store linked fragment, parameter metadata and reflection. Share a full-screen vertex shader. Opt in on Camera, preserve the normal path when unset. After scaling resolve to an isolated viewport image, draw once and compose UI. Validate inputs and reject incompatible modes.

## Ownership
Sources/AdaRender/Camera/CameraPostEffect.swift
Sources/AdaRender/Camera/CameraComponent.swift
Sources/AdaRender/Camera/CameraPlugin.swift
Sources/AdaCorePipelines/CorePipelines/Core2DPlugin.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes2D/UpscaleNode.swift
Sources/AdaCorePipelines/CorePipelines/RenderNodes2D/CameraEffectPass.swift
Sources/AdaSprite/Lighting2D/Light2DPlugin.swift
Sources/AdaUI/Render/UIRenderNode.swift
Plugins/AdaShaderGraphBaker/AdaShaderGraphBaker.swift
script/ada_tools/canvas.py
script/ada_tools/cli.py
script/ada_tools/camera_effect.py
script/test_camera_effect.py
Tests/AdaSpriteTests/CameraPostEffectTests.swift
Examples/CanvasShaders/CanvasDemo.swift
Examples/CanvasShaders/grayscale.wesl
Examples/CanvasShaders/pixelate.gdshader
Examples/CanvasShaders/GameAssets/grayscale.cameraeffect
Examples/CanvasShaders/GameAssets/pixelate.cameraeffect
Documentation/Designs/saga-renderer-cutover.md
Documentation/Tooling.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/CameraPostEffects.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WESLShaders.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/GodotCanvasShaders.md
Sources/AdaEngine/AdaEngine.docc/AdaEngine.md

## AdaEngine Validation
Run behavioral CLI and Swift tests through Red, Green and Refactor, then run a native-only example, Pixelate, reference comparison, GPU suite, headless compilation, Metal, Vulkan and exported WebGPU. Measure pass and resource costs and report unavailable hardware. Run contributor validation and independent review. Publish CameraPostEffects.md linked from AdaEngine.md, WESLShaders.md and GodotCanvasShaders.md. Verify DocC navigation and documented commands.
