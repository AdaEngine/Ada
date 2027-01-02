---
description: Studio Tools implementation and behavioral evidence
---

# Tasks for Studio Tools and Audio Mixer

## Setup

- [x] T001 Record the approved design revision and confirm the pinned Windows toolchain. Register exact file ownership before edits.

## User Story 1 — Tools navigation (FR-001–002, FR-011)

- [ ] T002 [US1] Cover Tools restoration, asset entry and safe Terrain exit in `Editor/Tests/AdaEditorTests/EditorAuthoringDockTests.swift` before implementation.
- [ ] T003 [US1] Route Tools through `EditorView.swift`, `EditorBottomPanel.swift`, `EditorViewModel.swift`, `EditorViewModel+Workspace.swift`, `EditorWorkspacePanelsLayout.swift`, `EditorWorkspaceView.swift`, `AdaEngineStyleLayoutMetrics.swift` and `EditorShaderSession.swift` in the native editor. Localize controls and check keyboard navigation and rendering.

## User Story 2 — Mixer and pitch (FR-003–006)

- [ ] T004 [US2] Express legacy defaults and production offline signal behavior in `Tests/AdaEngineTests/AudioSourceTests.swift` and `Tests/AdaAudioTests/AudioPlaybackTests.swift` before adding the behavior.
- [ ] T005 [US2] Add project configuration, source controls, validated live routing, metering, low-pass and snapshots in `Sources/AdaAudio/AudioMixer.swift`, `Sources/AdaAudio/AudioSource.swift`, `Sources/AdaAudio/AudioPlaybackController.swift`, `Sources/AdaAudio/AudioPlugin.swift`, `Sources/AdaAudio/AudioServer.swift`, `Sources/AdaAudio/OfflineAudioRenderer.swift`, `Sources/AdaAudio/Engines/MiniAudioEngine.swift` and `Sources/AdaAudio/Engines/MiniAudioMixer.swift`.
- [ ] T006 [US2] Add project edits and mixer controls in `Editor/Sources/AdaEditor/UI/Editor/EditorAudioMixerPanel.swift` and source controls in `Editor/Sources/AdaEditor/EditorAudioSourceComponentDescriptor.swift`. Exercise editor play, saved mixer asset, portable packaging and offline output.

## User Story 3 — Agent editing (FR-007–010)

- [ ] T007 [US3] Cover valid and stale edits through a real workspace in `Editor/Tests/AdaEditorTests/EditorAgentStudioAuthoringTests.swift` before enabling new agent operations.
- [ ] T008 [US3] Integrate the three structured operations with `Editor/Sources/AdaEditor/Agent/EditorAgentAuthoringMCPTools.swift` and `Editor/Sources/AdaEditor/Agent/EditorAgentStudioAuthoring.swift`. Use the same audio project, shader and terrain services as the panels. Verify native chat discovery, read-back, edit history and failure results.

## Delivery and Review

- [ ] T009 Update Studio Audio Mixer, Studio Guide, Shader Editor, Terrain, Scene Authoring, Agent Catalog and Engine Audio DocC articles, catalog navigation and offline guide mapping. Verify the example from `quickstart.md` through its production entry points.
- [ ] T010 Run focused and owning suites with Ada TDD evidence, review rendered desktop states, verify native and web audio paths and run DocC and offline guide checks.
- [ ] T011 Run convergence, complete the Review profile, obtain independent Ada review, resolve findings and verify Done against the final snapshot.
