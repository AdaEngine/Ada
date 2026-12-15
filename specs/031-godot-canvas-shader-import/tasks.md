# Sprite milestone tasks
## Setup and foundations
- [x] T001 Record Red with script/test_import_canvas.py against Examples/CanvasShaders fixtures.
- [x] T002 Implement bounded grammar and metadata in script/ada_tools/canvas.py.
## US1
- [x] T003 [US1] Bake both stages with Plugins/AdaShaderGraphBaker/AdaShaderGraphBaker.swift and validate in Sources/AdaRender/Shaders/ImportedCanvasMaterial.swift.
- [x] T004 [US1] Bind time, atlas and instances in Sources/AdaSprite/SpriteRenderSystem.swift and SpriteComponent.swift using AdaRender graph binding storage.
- [x] T005 [US1] Run Examples/CanvasShaders/CanvasDemo.swift with its packaged GameAssets. Exercise original and tint through Tests/AdaEngineTests/SpriteMetalRenderingTests.swift including flips, tint, widths, pattern, clipping and stock regression.
## US2
- [x] T006 [US2] Test diagnostics, unsafe loops, failed replacement in script/test_import_canvas.py and invalid binding, defaults and conflicts in Tests/AdaSpriteTests/CanvasMaterialTests.swift. Record Green and Refactor.
## Delivery
- [x] T007 Write GodotCanvasShaders.md, AdaEngine.md, WESLShaders.md and Documentation/Tooling.md. Run quickstart and DocC.
- [ ] T008 Compare Godot and Vulkan, Metal, browser frames per plan. Run GPU and contributor checks, converge and independent review.

T001 precedes T002 and T003. T004 requires T003. T005 and T006 can run independently after T004. T007 and T008 finish the milestone. Defer US3.
