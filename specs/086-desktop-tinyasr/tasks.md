# Desktop speech tasks

## Setup

- [x] T001 Confirm approved design, contracts and platform constraints. Use the runner scope for exact files. Record focused behavioral Red, Green and Refactor evidence for each testable slice, with explicit blockers where necessary.

## Install a speech provider

- [x] T002 [US2] Exercise and implement deterministic signed builds, file limits, model integrity and real worker sessions in [AdaEngine/TinyASR-Plugin](https://github.com/AdaEngine/TinyASR-Plugin).
- [x] T003 [US2] Verify signed packages, host, publisher, per-release grants and animation compatibility in Editor/Tests/AdaEditorTests/EditorSpeechTests.swift and Editor/Sources/AdaEditor/StudioTools/EditorStudioExtension{Package,ViewModel,Store,Panel}.swift plus EditorSpeechExtension.swift. Reuse the current store implementation.

## Public API and recognition

- [x] T004 [US3] Test session lifetime, preview, invalid input and cancellation in Tests/AdaAudioTests/SpeechRecognitionTests.swift. Add the contract in Sources/AdaAudio/SpeechRecognition.swift.
- [x] T005 [US1] Test filtering, partial replacement, malformed data, error and cancellation in EditorDictationTests.swift. Implement supervised pipes and the provider in Editor/Sources/AdaEditor/StudioTools/EditorSpeech{Worker,Stream}.swift.

## Composer and delivery

- [x] T006 [US1] Test insertion, cancellation and ownership in Editor/Tests/AdaEditorTests/EditorDictationTests.swift. Integrate with Editor/Sources/AdaEditor/Agent/EditorAgent{Dictation,ViewModel,ViewModel+Drafts,ViewModel+Suggestions}.swift. Handle deactivation in Sources/AdaUI/CoreUI/UIWindow.swift and failed capture initialization in Sources/AdaAudio/Engines/MiniAudioCaptureSession.swift.
- [x] T007 [US1] Render localized controls in Editor/Sources/AdaEditor/UI/Editor/EditorAgent{Sidebar,DictationControls,ConversationLayout,PromptEditor}.swift and Assets/Localization/{en,ru}.json.
- [x] T008 Update the approved DocC guides, navigation, Editor/Documentation/AgentGuides/agent-interface.md and offline output. Verify example, DocC, links and offline content.
- [ ] T009 Run engine, editor, producer and independent consumer checks. Stage Windows and Linux builds, verify both real packages, audio matrix, languages, keyboard, errors, lifecycle and rendered states against dictation-v1.png.
- [ ] T010 Converge, run the full review profile, obtain independent Ada review, resolve findings and verify Done.

See [validation evidence](quickstart.md#local-verification) for the limits of these checks. T009 and T010 remain open.
