# Implementation Plan

## Summary
Use existing SAGA baking and compiled files for both languages. Introduce a WESL sprite adapter and reserve the existing camera ABI. Keep source buffers and temporary assets session-local. Serialize relative baked references and overrides through the existing scene component payload. Use the existing bottom panel and shared code view. Preserve authored values on import failure.

## Technical Context
Swift 6.2 language mode, AdaUI, Python host CLI, SAGA. Studio Windows and macOS authoring, native and WebGPU players. No third-party dependencies. Limit input paths to project assets and tools to trusted installation locations. Keep UI updates on MainActor, isolate subprocess work and coalesce revisions.

## Constitution Check
Use Swift Testing and Python regression tests before changes, retain Swift concurrency boundaries and existing artifact validation. Preserve earlier work. No changes to the store or gallery.

## Project Structure
script/ada_tools/canvas.py
script/ada_tools/camera_effect.py
script/ada_tools/cli.py
script/test_wesl_sprite.py
Plugins/AdaShaderGraphBaker/AdaShaderGraphBaker.swift
Examples/CanvasShaders/frost.wesl
Tests/AdaEngineTests/SpriteMetalRenderingTests.swift
Editor/Sources/AdaEditor/EditorShaderFields.swift
Editor/Sources/AdaEditor/EditorComponentRegistry.swift
Editor/Sources/AdaEditor/EditorComponentFieldCoding.swift
Editor/Sources/AdaEditor/UI/Editor/EditorInspectorSidebar.swift
Editor/Sources/AdaEditor/UI/Editor/EditorShaderEditor.swift
Editor/Sources/AdaEditor/UI/Editor/EditorBottomPanel.swift
Editor/Sources/AdaEditor/UI/Editor/EditorViewModel.swift
Editor/Sources/AdaEditor/UI/Editor/EditorView.swift
Editor/Sources/AdaEditor/EditorShaderImporter.swift
Editor/Tests/AdaEditorTests/ShaderStudioTests.swift
Documentation/Designs/saga-renderer-cutover.md
Documentation/Tooling.md
Editor/Documentation/ShaderEditor.md
Editor/Documentation/EditorGuide.md
Editor/Documentation/ShaderGraph.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WESLShaders.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/CameraPostEffects.md
Sources/AdaEngine/AdaEngine.docc/Articles/Developers/GodotCanvasShaders.md

## Validation
Bake all four examples and compare sprite readbacks for both layouts. Exercise state and persistence, broken sources and conflicting revisions, preview in desktop Studio and test exports. Update the ShaderEditor guide and link it from EditorGuide and ShaderGraph. Verify DocC conversion and sample steps. Run contributor checks and independent review. Track unavailable platforms explicitly.
