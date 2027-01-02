# Tasks: iPad Voice Mode

## Setup and foundations

- [x] T001 Confirm the proposal, scope and approved provider default in spec.md.
- [x] T002 [US2] Test strict data inventory, corrupt releases and installation in Editor/Tests/AdaEditorTests/EditorTinyASRModelTests.swift before implementing StudioTools/EditorTinyASRModels.swift.
- [x] T003 [US2] Build a data-only ZIP and static XCFramework producer in AdaEngine/TinyASR-Plugin. Test the build contract and publish the models to Store.

## User Story 1

- [ ] T004 [US1] Wire static framework selection and packaging in Editor/Package.swift, Editor/project.yml and Editor/scripts/build-ipad-tinyasr.sh. Check Mirror and exported games.
- [x] T005 [US1] Share provider choice across EditorAgentSidebar and MobileEditorVoicePanel. Preserve system speech and localize both menus.

## User Stories 2 and 3

- [x] T006 [US2] Add explicit install, progress, cancellation, removal and retry in MobileEditorVoiceInput.swift and verify installed files before use.
- [ ] T007 [US3] Implement the native SpeechRecognitionProvider and bounded capture in StudioTools and MobileEditorPromptDictation.swift. Test preview, finalization and cancellation.
- [ ] T008 [US3] Keep drafts and speech output separate in MobileEditorVoiceSession.swift and MobileEditorVoicePanel.swift. Check interruptions, late callbacks and manual submission.

## Verification

- [ ] T009 Update StudioAgentInterface and StudioGuide, run the example, verify DocC and the offline catalog.
- [ ] T010 Check both layouts, installed IPA, simulator, physical iPad, languages, permission recovery, voice output and removal. Retain evidence.
- [ ] T011 Converge scope and run contribution checks, independent Ada review and completion verification.
