# Mobile Studio selection, Play stalls, navigation and frame pacing

- **Slug**: mobile-studio-stability
- **Created**: 2026-12-31
- **Result**: in-contract
- **Verdict**: valid
- **Severity**: high
- **Source**: physical iPhone 16 Pro, iOS 27.2, 57c6f0499, Studio Release 2026123101 and isolated same-source AdaInput host 2026123102

## Report and contract

A hierarchy choice must survive switching to Properties. Changes, Undo and Redo must affect the chosen entity. The mobile workspace guide and the accepted 078 workspace specify a shared workbench. Buttons must remain reachable through rotation. Play and Restart must remain responsive and preserve scene semantics. Existing adaptive display pacing requests the display maximum during interaction, with idle and thermal limits. Measure against 120 Hz on the connected ProMotion phone while retaining these limits.

## Reproduction

1. Open Tests/WebGolden/SAGAPhysics3D on a phone. Choose Sun or Floor in the hierarchy. Inspect the Properties button with a hit test before tapping it, adjust X and undo/redo. The inspection changed the selection to Camera and the edit changed Camera.X to 0.18. Direct touch alone preserved the selection in the control run.
2. Run Play, Restart, pause, resume, close. In 30 profiled opens and 10 restarts every action produced a main thread hang. Median durations were 1.14 s and 1.17 s. Monitor memory over consecutive world lifetimes.
3. Rotate Projects and Scene both ways. At 874 × 402 pt the vertical tabs cover navigation actions. The longest world update per rotation took a median 97 ms over 20 rotations. Idle Projects consumed about 39% CPU.
4. Move the camera in 3D and 2D with the phone's thermals and display cadence recorded. In the first trace 3D averaged 58.4 FPS in Fair and 29.3 in Serious. No sustained 120 Hz result has been demonstrated.

## Suspected code paths and root cause hypothesis

Hierarchy writes go through MobileEditorSceneEditor and the workbench. Trace selection through viewport configuration, panel layout, touch ownership and scene persistence to find who overwrites the choice. Confidence is high in the reproduction and pending in the cause. On Play, SceneViewCoordinator builds the scene world and checks bundled shader imports repeatedly. WESLHostCompiler.LinkedSource.isCurrent appears in 887 of 929 active main-thread samples inside four hangs. NavigationBarNode and LiquidGlassTabBarStyle clamp their frames independently. The initial and rotated window repeatedly invalidates MobileEditorRootView. Measure CPU, GPU and thermal constraints separately.

## Proposed remediation

First make the selected document entity authoritative through the panel transition and value commits. Then avoid repeated synchronous filesystem validation of immutable built-ins while keeping writable shaders, imports, overrides and variants correct. Resolve phone control collisions with existing controls and 44 pt hit regions. Remove redundant UI and rendering work identified by measurement and correct delivery of adaptive frame pacing.

**Files likely to change**

- Editor/Sources/AdaEditor/UI/Mobile/MobileEditorSceneEditor.swift, MobileEditorWorkspaceSession.swift and nearby viewport, navigation or lifecycle owners identified by reproduction.
- Sources/AdaRender/Shaders/BuiltinShaderCache.swift and its built-in loading boundary.
- Sources/AdaUI/DSL, Sources/AdaPlatform/Apple/AppleEmbedded and the owning mobile viewport components as evidence warrants.

**Tests to add or update**

Exercise real mobile views, touch and a saved scene in Editor/Tests/AdaEditorTests, shader isolation and import freshness in Tests/AdaRenderTests, relevant layout and frame pacing coverage in the owning test targets. Repeat the recorded launch, orientation, selection, editing, background, Play, camera movement and memory scenarios on the physical phone. Compare Hangs, thermal state, CPU and frame cadence.

## Risks and considerations

Preserve empty selection, desktop workflows, mutable resource reload, renderer correctness, physics and frame pacing outside active interaction. Keep platform-specific code guarded. Do not mask measurement or bypass thermal limits. Keep test inputs and additional diagnostics in separate test executables. Use a disposable project and leave the existing library untouched.
