# Tasks for Studio Tweaks Panel

Paths are relative to `Editor/` unless they start with `specs/`. Every testable slice records Red, Green and Refactor with the Ada runner.

## Setup

- [x] T001 Confirm the approved spec, scoped paths, build environment and a baseline editor build.

## User Story 1: persistent tab

Outcome: a hand-written file gives working controls that survive restart, without an agent. Check: `EditorTweak` tests and the Studio steps 1 to 6 in `quickstart.md`.

- [x] T002 [US1] Tests for the file format, validation, limits and safe storage in `Tests/AdaEditorTests/EditorTweakDocumentTests.swift` (FR-002, FR-004, FR-005, FR-012).
- [x] T003 [US1] Implement `Sources/AdaEditor/Tweaks/EditorTweakDocument.swift` and `EditorTweakStore.swift`.
- [x] T004 [US1] Tests for targets, mixed and broken states, writes, colour and radiance in `Tests/AdaEditorTests/EditorTweakApplyTests.swift` (FR-003, FR-009, FR-010).
- [x] T005 [US1] Implement `Sources/AdaEditor/Tweaks/EditorTweakResolver.swift` and `EditorTweakWriter.swift`.
- [x] T006 [US1] Tests for preview, one Undo step per interaction, autosave and interruption in `Tests/AdaEditorTests/EditorTweaksPanelTests.swift` (FR-007, FR-008, SC-003, SC-005).
- [x] T007 [US1] Implement the workbench preview and `Sources/AdaEditor/Tweaks/EditorTweaksViewModel.swift`, `EditorViewModel+Tweaks.swift`.
- [x] T008 [US1] Implement the tool strip entry, panel, controls, slider, states, selection of targets, removal, and English and Russian text (FR-001, FR-006, FR-013, FR-014, FR-015).

## User Story 2: agent authoring

Outcome: the agent creates and extends groups safely. Check: tool tests and `quickstart.md` step 7.

- [x] T009 [US2] Tests for list, save, remove, rejection without writing, the file route and the new-group badge in `Tests/AdaEditorTests/EditorAgentTweakToolsTests.swift` (FR-011).
- [x] T010 [US2] Implement `Sources/AdaEditor/Agent/EditorAgentTweakTools.swift`, MCP registration, validated `Tweaks/` file access for Ada AI, the **Ask the agent** draft and the bundled `ada-tweaks` skill.

## User Story 3: script fields

Outcome: exported AdaScript values are tunable. Check: script cases in `EditorTweakApplyTests`.

- [x] T011 [US3] Cover script targets and values stored for Play in `Tests/AdaEditorTests/EditorTweakApplyTests.swift` and complete the resolver and writer paths.

## Delivery and review

- [x] T012 Write `Documentation/Tweaks.md`, link it from `Documentation/EditorGuide.md`, update the offline catalog and `Documentation/AgentGuides/agent-interface.md`; load the guide's example in a test.
- [ ] T013 Verify rendered states in Studio on Windows, both languages and narrow width; measure SC-001, SC-002 and SC-004.
- [ ] T014 Run the Ada validation profile; report macOS and Linux as unverified.
- [ ] T015 Converge, obtain independent Ada review and record it.

On 2026-12-08 the user asked to stop running so many tests, so the full profile of T014 was stopped before it finished and no final review was recorded.
