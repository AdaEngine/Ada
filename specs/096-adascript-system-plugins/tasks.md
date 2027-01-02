# Tasks for AdaScript system plugins

Use the [approved design](spec.md), [plan](plan.md), [contracts](contracts/services.md) and [ownership rules](data-model.md). For each behavior start with a failing production-path test, then record Green and Refactor with identical tests. Register exact paths with the runner before editing. A completed implementation task does not imply live acceptance.

## Setup

- [x] T001 Confirm approval, host prerequisites, ownership and documentation registration for `specs/096-adascript-system-plugins/spec.md` and `plan.md`.

## Foundation

- [x] T002 Exercise restricted imports, activation, failed callbacks, retirement and ordered delivery in `Tests/AdaScriptingTests/SystemPluginRuntimeTests.swift`.
- [x] T003 Close ambient VM access in `Sources/AdaScripting/AdaScriptCommunityPolicy.swift` and implement API 5 transactions in `Sources/AdaScripting/AdaScriptToolRuntime.swift` and `AdaScriptSystemBridge.swift` per [data-model.md](data-model.md) Session.generation and Job.ticket.
- [x] T004 Exercise and implement JSON, fixed-width bytes and opaque values in `Sources/AdaScripting/AdaScriptSystemValues.swift` and `Tests/AdaScriptingTests/SystemPluginRuntimeTests.swift` per [data-model.md](data-model.md) Data.value.
- [x] T005 Check one valid and one invalid call per family through `Tests/AdaScriptCompilerCoreTests/SystemPluginCatalogTests.swift` and Studio language tests. Share definitions between `Sources/AdaScriptCompilerCore/AdaScriptSystemCatalog.swift`, `AdaScriptAnalyzer.swift` and `Editor/Sources/GravityLanguageCore/GravityAPICatalog.swift`. Verify unsupported contexts and SC-07.
- [x] T006 Test inert inspection, conflicting packages, tampering, unsupported hosts and grant changes in `Editor/Tests/AdaEditorTests/SystemPluginHostTests.swift`. Implement declarations and discovery in `Editor/Sources/AdaEditor/StudioTools/EditorStudioPluginManifest.swift`, `EditorStudioToolDiscovery.swift` and `EditorStudioExtensionPackage.swift` per [data-model.md](data-model.md) Revision.entry and Revision.resources.
- [x] T007 Bind project consent and pickers to revocable sessions in `Editor/Sources/AdaEditor/StudioTools/EditorStudioToolHost.swift`, `EditorStudioToolPermissionDialog.swift` and `EditorStudioToolsSettings.swift` per [data-model.md](data-model.md) Grant.identity. Check denial, stale approvals, locales and focus.

## User story 1 — Model Notes (P1)

After the foundation, install one source ZIP on Windows, Linux and macOS. Save and reopen a real local answer. Keep deterministic data and timing evidence separate.

- [x] T008 [US1] Test root escape, dirty documents, binary data, file lifecycle and interrupted writes in `Editor/Tests/AdaEditorTests/SystemPluginFileTests.swift`. Implement granted file operations in `Editor/Sources/AdaEditor/StudioTools/EditorSystemFiles.swift` and `Editor/Sources/CStudioSystem/files.c`.
- [x] T009 [US1] Test literal loopback, credential scope, redirects, pause, verified resume, cancellation, fragmentation and stalled responses in `Editor/Tests/AdaEditorTests/SystemPluginNetworkTests.swift`. Extend `Editor/Sources/AdaEditor/StudioTools/EditorStudioNetworkService.swift` and `Editor/Sources/AdaEditor/Tooling/EditorBoundedHTTPTransfer.swift`.
- [x] T010 [US1] Package `Editor/Documentation/Examples/StudioTools/ModelNotes/plugin.json`, `Sources/ModelNotes.ada` and `Sources/Panel.ui`. Include an HTTPS credential example and deterministic server. Verify same-build script updates, live inference, errors, 256-byte round trip and cancellation in `specs/096-adascript-system-plugins/results.md`.

## User story 2 — independent dictation (P1)

After the foundation and supervised processes, install a fresh signed package on Windows and Linux x64 and use both chat composers without fallback.

- [x] T011 [US2] Exercise signed protocol 5, publisher denial, missing and inert code, alternative script behavior and protocol 4 compatibility in `Editor/Tests/AdaEditorTests/SystemPluginSpeechTests.swift`.
- [x] T012 [US2] Implement explicit provider selection, release leases and generic audio delivery in `Editor/Sources/AdaEditor/StudioTools/EditorStudioExtensionViewModel.swift` and `Editor/Sources/AdaEditor/Agent/EditorAgentDictation.swift` per [data-model.md](data-model.md) Take.provider. Preserve draft, Undo and privacy.
- [ ] T013 [US2] Migrate independent `AdaEngine/TinyASR-Plugin/TinyASR.ada` and `package_voice.py`. Run fixture installation, changed script and live recording checks per SC-01 and SC-05 and record them in `specs/096-adascript-system-plugins/results.md`.

## User story 3 — programs and sockets (P1)

After the foundation, exercise a user-selected fixture and local peers on all desktops. Implement process supervision before speech and native execution.

- [x] T014 [US3] Test argument vectors, identity, stdin, concurrent pipes, exit, timeout, revoke and cleanup in `Editor/Tests/AdaEditorTests/SystemPluginProcessTests.swift`. Implement managed processes in `Editor/Sources/AdaEditor/StudioTools/EditorSystemProcess.swift`.
- [x] T015 [US3] Exercise transport policies and real peers in `Editor/Tests/AdaEditorTests/SystemPluginSocketTests.swift`. Implement TCP, UDP, WebSocket, TLS, loopback listeners and cancellation in `Editor/Sources/AdaEditor/StudioTools/EditorSystemSockets.swift` and `Editor/Sources/CStudioSystem/sockets.c`.
- [x] T016 [US3] Verify Unicode CLI and socket examples from `Editor/Documentation/Examples/StudioTools/SystemProbe/plugin.json`. Record ten revoke/reload cycles and isolation in `specs/096-adascript-system-plugins/results.md`.

## User story 4 — native ownership (P1)

After signed inspection and process supervision, install a separate C++ library on Windows and Linux x64. Inspect without executing and verify pointer identity and cleanup.

- [x] T017 [US4] Test authorization, table matching, dependency tampering, memory views, stale aliases, clean teardown and crash/timeout in `Editor/Tests/AdaEditorTests/SystemPluginNativeTests.swift`.
- [x] T018 [US4] Implement the isolated adapter protocol, typed calls and invalidation in `Editor/Sources/CStudioSystem/native.c` and `Editor/Sources/AdaEditor/StudioTools/EditorSystemNative.swift` per [data-model.md](data-model.md) Reference.owner.
- [x] T019 [US4] Build and run `Editor/Documentation/Examples/StudioTools/NativeBuffer/adapter.cpp` with its own `NativeBuffer.ada` and verified inventory. Record SC-04 and unsupported macOS outcomes in `specs/096-adascript-system-plugins/results.md`.

## User story 5 — author guidance (P2)

Use the working examples to validate four independent author requests against both skill distributions.

- [x] T020 [US5] Author `SKILL.md` in `AdaAgentPlugin/plugins/ada-studio/skills/` for `ada-plugin-authoring`, `ada-studio-panels`, `ada-studio-system-plugins` and `ada-studio-native-extensions`. Sync only these directories to `Editor/Sources/AdaEditor/Assets/AgentSkills/`.
- [x] T021 [US5] Verify metadata, distribution parity, Studio list/read, CLI list/show and generated example loading. Record evidence in `specs/096-adascript-system-plugins/results.md`.

## Delivery and review

- [x] T022 Add `Documentation/ArchitectureDecisions/0044-studio-system-plugins.md`, `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md` and update `StudioTools.md`, `StudioAgentInterface.md`, `StudioGuide.md`, `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Documentation/DocCTheme/guides.json`. Build and verify guides, examples and the generated offline catalog.
- [ ] T023 Verify existing tools, galleries, animation, speech, gameplay exclusions and unaffected hosts, rendered UI states and full validation profiles. Record host-specific evidence and blockers in `specs/096-adascript-system-plugins/results.md`.
- [ ] T024 Run convergence, review checks, independent Ada review, corrections and Done verification for `specs/096-adascript-system-plugins/`.

## Dependencies and delivery

T001 → T002–T007 → US1 and US3. T014 also unlocks US2 and US4. US1 is the first installable proof. US5 depends on published example paths. T022–T024 close all stories. Independent checks can overlap across distinct fixtures. For US1 pair local data and network fixtures, for US2 compare signed fixture generation with draft checks, for US3 exercise distinct peers and CLI paths, for US4 compile the adapter during inventory tests and for US5 check metadata alongside CLI discovery. Serialize changes to shared VM and installer files.

## Phase 1: Convergence

- [x] T025 Retain the active tool and callback values through collection in `Sources/AdaScripting/AdaScriptToolRuntime.swift` per FR-04 (partial).
- [x] T026 Tie every session to an individual grant and retire it synchronously on review, replacement or revocation in `Editor/Sources/AdaEditor/StudioTools/EditorSystemSession.swift` per FR-02 and FR-04 (partial).
- [x] T027 Reject overlapping source and signed identities and partition private storage by origin in `Editor/Sources/AdaEditor/StudioTools/EditorSystemFiles.swift` per FR-01 and FR-02 (partial).
- [x] T028 Deliver display-safe errors, HTTP status and an allowlist of response metadata in `Editor/Sources/AdaEditor/StudioTools/EditorSystemHTTP.swift` and align multi-right operations with `Sources/AdaScriptCompilerCore/AdaScriptSystemCatalog.swift` per FR-03 and FR-07 (partial).
- [x] T029 Prevent overlapping generation and file activity in `Editor/Documentation/Examples/StudioTools/ModelNotes/Sources/ModelNotes.ada` and correct the manual installation directory in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md` per US1/AC3 and FR-08 (partial).
- [x] T030 Record device-dependent validation still unavailable under SC-02, SC-05 and SC-06 in `specs/096-adascript-system-plugins/results.md` per the user's reduced test scope (partial).
- [x] T031 Reuse the registered Studio workbenches in `Editor/Sources/AdaEditor/Updates/EditorUpdateCenter.swift` and share the document check for source and signed plugins in `Editor/Sources/AdaEditor/StudioTools/EditorSystemSession.swift` to protect open documents across project windows per FR-02 and FR-03.
