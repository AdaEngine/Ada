# Tasks · Studio Playtest Tools

## Setup

- [x] T001 Confirm the approved revision and initial checkout state in `specs/041-studio-playtest-tools/spec.md`.

## User Story 1 · See live game statistics

- [x] T002 [P] [US1] Implement opt-in render counts in `Sources/AdaRender/PlaytestRenderMetrics.swift`, `Sources/AdaRender/RenderGraph/RenderGraphExecutor.swift`, `Sources/AdaRender/RenderWorldPlugin.swift` and `Sources/AdaRender/Backends/SAGA/SAGACommandBuffer.swift`. Cover counts in `Tests/AdaRenderTests/PlaytestRenderMetricsTests.swift` and `Tests/AdaRenderTests/SAGAIndexedIndirectTests.swift`.
- [x] T003 [US1] Sample the displayed frame, main simulation duration, runtime scene, animation and process memory in `Editor/Sources/AdaEditor/UI/Editor/EditorPlaytestStats.swift`. Verify cadence and modes in `Editor/Tests/AdaEditorTests/EditorPlaytestToolsTests.swift`; exercise loading, first sample, pause, reopen and teardown.
- [x] T004 [US1] Mount the shared Stats control and panel from `Editor/Sources/AdaEditor/UI/Editor/EditorPlaytestOverlay.swift` in `Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportView.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorAdaScriptProjectRuntimeView.swift`. Route Performance through `Editor/Sources/AdaEditor/UI/Editor/EditorDocumentWorkbench.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Commands.swift`.

## User Story 2 · Control the running game

- [x] T005 [P] [US2] Verify the engine clock in `Tests/AdaEngineTests/StudioPlaytestClockTests.swift` and `Tests/AdaEngineTests/StudioPlaytestPlaybackTests.swift`. Implement the live clock in `Sources/AdaApp/AppBuilder.swift`, `Sources/AdaApp/SimulationControl.swift`, `Sources/AdaApp/MainScheduler.swift`, `Sources/AdaECS/SimulationClock.swift` and `Sources/AdaECS/Scheduler.swift`. Exercise held input in `Sources/AdaInput/InputManager.swift` and `Tests/AdaInputTests/PlaytestInputTests.swift`.
- [x] T006 [US2] Implement playback and mute in `Editor/Sources/AdaEditor/UI/Editor/EditorGameWindowControls.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorPlaytestToolbar.swift`. Verify game-scoped output through `Tests/AdaEngineTests/AudioSourceTests.swift`.

## User Story 3 · Inspect live 2D and 3D objects

- [x] T007 [P] [US3] Express production pick and selection cases in `Editor/Tests/AdaEditorTests/EditorPlayPickingTests.swift`. Implement frame-aware picking and markers in `Editor/Sources/AdaEditor/UI/Editor/EditorPlayPicking.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorMeshPicking.swift` with frame capture in `Sources/AdaEngine/SceneView/SceneViewCoordinator.swift`, `Sources/AdaEngine/SceneView/SceneView.swift` and `Sources/AdaEngine/SceneView/AdaptiveSceneView.swift`.
- [x] T008 [US3] Connect the shared segmented controller to game input and Inspector in `Editor/Sources/AdaEditor/UI/Editor/EditorGameWindowControls.swift` and both SceneView hosts. Verify immediate Windows selection on a paused frame and teardown, plus English and Russian UI.

## User Story 4 · Try different game window sizes

- [x] T009 [US4] Verify native window mode, retained geometry and invalid custom values through `Editor/Sources/AdaEditor/UI/Editor/EditorGameWindowControls.swift`. Present accessible menus and actual-size feedback in `Editor/Sources/AdaEditor/UI/Editor/EditorPlaytestToolbar.swift` using `Sources/AdaUI/DSL/ContextMenuButton.swift`.

## Delivery and review

- [x] T010 Author `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioPlaytesting.md`, update Studio Guide, Studio Debugging and Studio Build & Export, link it in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Documentation/DocCTheme/guides.json`, and regenerate the existing Studio offline catalog.
- [ ] T011 Run focused Red/Green/Refactor checks, native build and rendered validation on applicable hosts, render and localization checks, convergence and independent review. Use `specs/041-studio-playtest-tools/quickstart.md` and preserve scoped runner evidence.

## Phase 1: Convergence

- [x] T012 Verify that picking of overlapping camera views uses the camera order of the published image per FR-008 (partial).
