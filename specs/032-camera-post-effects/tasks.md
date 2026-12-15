# Tasks
- [x] T001 Register ownership and run the first CLI test in script/test_camera_effect.py.
- [x] T002 [P] [US1] Build the camera program and parameter instance in Sources/AdaRender/Camera/CameraPostEffect.swift and Tests/AdaSpriteTests/CameraPostEffectTests.swift.
- [x] T003 [P] [US1] Wire camera targets and UI ordering in CameraPlugin.swift, Core2DPlugin.swift, UIRenderNode.swift and UpscaleNode.swift.
- [x] T004 [P] [US2] Translate the bounded Pixelate input in script/ada_tools/canvas.py with focused tests.
- [x] T005 [US1] Link and validate host WESL in AdaShaderGraphBaker.swift and script/ada_tools/camera_effect.py. Run CLI TDD.
- [x] T006 [US1] Encode CameraEffectPass.swift and exercise both producers in Examples/CanvasShaders/CanvasDemo.swift.
- [x] T007 [US2] Compare GPU frames with Godot and CPU samples. Check regressions and cost at both sizes.
- [x] T008 Update CameraPostEffects.md, guides, navigation and durable design. Verify DocC and samples.
- [ ] T009 Run platform and contributor validation, converge and independent review.
T001 precedes independent parallel implementation T002 through T004. T005 requires T002. T006 integrates all three paths before T007 through T009.
