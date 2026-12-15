# Implementation Plan for Godot canvas import

## Summary
Implement FR-001 and FR-002 for US1 and US2. FR-003 and SC-004 require a separate approved camera design and successful sprite evidence.

## Technical Context
Python standard library token parser on the host. Swift 6.2 AdaShaderGraphBaker links both sprite templates through SAGA. AdaRender owns immutable reflected fragments and checked uniform slots. AdaSprite selects an independent instance with atlas bounds at extraction. No editor or graph authoring changes.

## Constitution Check
Approved SHA in task state. Restrict source and loop budgets before compilation. Preserve stock ordering and batching. No shared mutable parameter state. No new dependencies. Apply AdaEngine development, TDD, converge and independent review.

## Project Structure and ownership
script/ada_tools/canvas.py
script/test_import_canvas.py
Plugins/AdaShaderGraphBaker/AdaShaderGraphBaker.swift
Sources/AdaRender/Shaders/ImportedCanvasMaterial.swift
Sources/AdaRender/Shaders/Graph/ShaderGraphMaterial.swift
Sources/AdaSprite/SpriteGraphPipeline.swift
Package.swift
script/ada_tools/cli.py
Examples/CanvasShaders/CanvasDemo.swift
Examples/CanvasShaders/.gitattributes
Examples/CanvasShaders/GameAssets/outline.canvasmaterial
Examples/CanvasShaders/GameAssets/tint.canvasmaterial
Sources/AdaSprite/SpriteComponent.swift
Sources/AdaSprite/SpriteRenderSystem.swift
Tests/AdaSpriteTests/CanvasMaterialTests.swift
Tests/AdaEngineTests/SpriteMetalRenderingTests.swift
Examples/CanvasShaders/sprite_outline.gdshader
Examples/CanvasShaders/tint.gdshader
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/GodotCanvasShaders.md
Sources/AdaEngine/AdaEngine.docc/AdaEngine.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WESLShaders.md
Documentation/Tooling.md

The evidence directory contains project.godot, render.gd, godot.png, ada.png and README.md.

## AdaEngine Validation
Run python -m unittest script.test_import_canvas through Red, Green and Refactor, swift test --filter CanvasMaterialTests, headless host import and the real SpriteMetalRenderingTests harness. Compare readbacks with Godot at texel centres (2/255 per channel, exact binary masks). Run script/validate_gpu.sh, Windows Vulkan and macOS Metal CI, browser WebGPU export, DocC navigation and quickstart. Record missing hardware explicitly. Run contributor review and hand off final diff and logs for independent review before done.
