# Tasks: Collaboration Sessions in Desktop Studio

**Spec**: [spec.md](spec.md) (approved) | **Plan**: [plan.md](plan.md) | **Branch**: `021-studio-collaboration-sessions`

Rules for every task: write the test first and record Red, Green and Refactor with the runner; register each new production and test file with `python script/check_contribution.py scope --task 021-studio-collaboration-sessions --files …` before editing it; run filtered, time-bounded Swift tests (the full editor suite hangs on Windows); never edit the `sj` worktree. `[P]` marks tasks that can run in parallel because they touch different files. Paths are relative to the repository root; `Session/` is `Editor/Sources/AdaEditor/Session/`.

## Increment 0: Foundation

- [ ] **T001** Baseline. Copy the prototype's adopted files from the `sj` worktree, read only: `Session/EditorSessionProtocol.swift`, `EditorSessionGuest.swift`, `EditorSessionInvite.swift`, `EditorSessionCameraOverlay.swift`, `Editor/Tests/AdaEditorTests/EditorSessionTests.swift`. Do not copy the viewer files or the temporary interop test. Build on this branch and run `swift test --package-path Editor --filter EditorSessionTests`; record whether the prototype builds and its ten tests pass on current main. (FR-014)
- [x] **T002** Windows long-path spike. Write a 512-character relative path under the planned session root with Foundation on Windows, with and without the extended-length prefix. Record the result in `research.md` (D4) and choose between extended-length paths and a documented refusal. (FR-009, edge case on paths)
- [x] **T003** [P] Shared vectors, Node side. Create `Editor/Tests/Fixtures/SessionProtocol/vectors.json` (accept and refuse cases for rules 1 to 7 of the contract, native-only cases marked) and `Editor/WebUI/test/collab-vectors.test.mjs`. Red first for any vector that `protocol.js` handles differently; fix the vector or report the difference. (FR-009, FR-014)
- [x] **T004** Shared vectors, Swift side. Create `Editor/Tests/AdaEditorTests/EditorSessionVectorTests.swift` reading the same file. Expect Red on the known gaps: revision at the integer limit, case-folded collisions across revisions, `Assets/png`, `Docs/x.MD`, names with combining marks, pending-assembler memory. (FR-009, FR-014)
- [x] **T005** Fix protocol and guest to make T004 Green: bounded revision, cross-revision collision tracking, the extension rule, case rules, code-point name cap, a cap on pending assemblers' memory, native stricter path rules (reserved names, trailing dot or space), distinct end reasons (`expired`, `diskFull`, `invalidData`, `declined`, `removed`). Files: `Session/EditorSessionProtocol.swift`, `Session/EditorSessionGuest.swift`. (FR-009, FR-015)
- [x] **T006** [P] Transport `ready` signal (D7). Test, then implement an additive way to tell `ready` from `connected` without changing `MultiplayerTransportEvent`. Files: `Sources/AdaMultiplayer/CloudWebSocketTransport.swift`, `Tests/AdaMultiplayerTests/CloudWebSocketTransportTests.swift`. Make the guest bind its host on `ready`. (FR-003, FR-014)
- [x] **T007** [P] Pacer. Tests for rate, burst, control-first and newest-only presence per recipient, then `Session/EditorSessionPacer.swift` and `Editor/Tests/AdaEditorTests/EditorSessionPacerTests.swift`. (limits in 015, SC-006)
- [x] **T008** [P] Relay client. Tests with a mock Cloud API: create and join send `purpose: "editor"`, a signed-out account fails before any request, 404 maps to `relayUnavailable`, full and expired rooms map to their reasons. Then `Session/EditorSessionRelayClient.swift` using `EditorCloudAccount.request` and `CloudWebSocketTransport`; test file `Editor/Tests/AdaEditorTests/EditorSessionRelayClientTests.swift`. (FR-001, FR-002 of 015, FR-015, FR-016)

## Increment 1: Host from Studio (US1, P1)

- [x] **T009** Snapshot builder. Tests: only allowed paths, limits, skipped-file count, canary files absent (provider key, chat, attachment, build output, `ai.mcp`, `run.executable`), project metadata cleared as in D10, scene `editor` state removed, Swift-target and over-limit projects refused with a reason before any request. Then `Session/EditorSessionSnapshot.swift` and `Editor/Tests/AdaEditorTests/EditorSessionSnapshotTests.swift`. (FR-004, FR-005, SC-005)
- [ ] **T010** Stable-read change forwarding. Tests with a fake file system and clock: a half-written file is not sent, a burst becomes one change, removals are forwarded, the revision is bounded. Implement on `EditorProjectFileWatcher`. Files: `Session/EditorSessionSnapshot.swift` (or a new `EditorSessionChanges.swift`, registered when created), `Editor/Tests/AdaEditorTests/EditorSessionChangesTests.swift`. (FR-006)
- [ ] **T011** Host state machine. Tests: no project data before admission, decline sends nothing, removal, roster versions, presence forwarded with the sender taken from the relay `source`, eight-participant and two-hour limits with a specific message for a refused guest, a reconnecting guest needs a new join and a new admission, host disconnect over ten seconds ends the session. Then `Session/EditorSessionHost.swift` and `Editor/Tests/AdaEditorTests/EditorSessionHostTests.swift`. (FR-001 to FR-003, FR-012, FR-015)
- [ ] **T012** Controller. Tests: one session per Studio, sign-out or project switch ends it, eligibility reasons, unsaved project asks to save. Then `Session/EditorSessionController.swift` and `Editor/Tests/AdaEditorTests/EditorSessionControllerTests.swift`. (FR-001, FR-004, FR-015, edge cases)
- [ ] **T013** Presence publishing from the viewport: scene, camera pose and projection, selection, play state, on change and at most 15 times per second, never stored. Tests with a fake clock and a stub camera state; hook in `Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportView.swift` and, if needed, `EditorSceneViewportModel.swift`. (FR-012, SC-006)
- [ ] **T014** Remote cameras in the viewport: body, view direction, name tag, selection outline, **Playing** mark, hidden when in another scene, shown as position and view only when the viewer is in the other of 2D and 3D mode, Follow and Stop following. Add a known-pose vector to settle the 3D rotation convention against Playground. Files: `Session/EditorSessionCameraOverlay.swift`, `Editor/Tests/AdaEditorTests/EditorSessionOverlayTests.swift`. (FR-013, SC-002)
- [ ] **T015** Host UI: toolbar button, session panel, admission prompt with the unverified-name notice, refusal dialog, participant list; English and Russian text, tooltips and accessible names, visible keyboard focus. Files: `Session/EditorSessionPanel.swift`, `Editor/Sources/AdaEditor/Assets/Localization/en.json`, `ru.json`, `Editor/Tests/AdaEditorTests/EditorSessionPanelTests.swift`. Matches [proposal.png](proposal.png). Before building, extend the proposal with the states it lacks (session-ended notice with each reason, the one-session-at-a-time message, relay-unavailable and sign-in-required errors), show it to the human and use the approved revision. (FR-002, FR-003, FR-015, FR-017)
- [ ] **T016** Interop run, Studio host and Playground guest (quickstart 1 and 2). Record timings and the received file list. Gate for the increment. (SC-001, SC-002, SC-005)

## Increment 2: Join from Studio (US2, P2)

- [ ] **T017** Session folder. Tests: private location outside the system temporary directory, marker file, launch sweep removes folders with a missing marker or a dead process and keeps a live one, retried removal when a file is held, removal on quit, crash simulation, a full disk or an uncreatable folder ends the session with `diskFull` and the host sees the guest leave. Then `Session/EditorSessionFolder.swift` and `Editor/Tests/AdaEditorTests/EditorSessionFolderTests.swift`; hook the sweep in `Editor/Sources/AdaEditor/AdaEditorApp.swift`. (FR-008, SC-004)
- [ ] **T018** Hostile-input run on the guest write path: every refusing vector from T003 writes nothing outside the session folder and ends with `invalidData`. Extend `EditorSessionVectorTests.swift`. (FR-009)
- [ ] **T019** Viewer barrier. Tests first: the viewer's constructed services contain no workbench, terminal, agent, build, run or language service; no AdaScript runtime on the received resource root; `ProjectDirectories` use a fixed per-session identifier and folders inside the session folder; received metadata is read only for title and startup scene; the canary project writes zero markers. Then rewrite `Session/EditorSessionViewerView.swift` and the viewer model, and replace the prototype's `session` flag in `EditorSceneViewportView.swift`. Files: `Editor/Tests/AdaEditorTests/EditorSessionViewerBarrierTests.swift`. (FR-010, FR-011, SC-003)
- [ ] **T020** Disabled actions with reasons: banner, Save, Run, Terminal and Agent drawn disabled with a reason on hover and focus, **Leave session**, viewport edit shortcuts disabled instead of discarded. Localized. (FR-010, FR-017)
- [ ] **T021** Join flow: code entry, join link, name, explicit **Join**, waiting and receiving states with progress, one session per Studio with an explanation, specific end messages, router and launch-argument handling and Windows sign-in diffs adopted from the prototype. Files: `Session/EditorSessionJoinView.swift`, `Session/EditorSessionInvite.swift`, `Editor/Sources/AdaEditor/UI/EditorProjectOpenURLRouter.swift`, `AdaEditorApp.swift`, `Cloud/EditorWindowsCloudAuthentication.swift`, `Editor/Tests/AdaEditorTests/EditorSessionJoinTests.swift`. (FR-007, FR-015, FR-017)
- [ ] **T022** Interop run, Playground host and Studio guest (quickstart 3 and 4): by code and by link; five end paths; no leftover folder; zero markers. Gate for the increment. (SC-003, SC-004)

## Increment 3: Mixed session, documentation, verification (US3, P3)

- [ ] **T023** Mixed three-participant run, hostile-host run, frame rate with seven guests, storage comparison (quickstart 5 to 8). (SC-006 to SC-008, SC-007)
- [x] **T024** User documentation: new **Work together** section in `Editor/Documentation/EditorGuide.md`; replace the "not available yet" sentence in `Editor/Documentation/StudioWeb.md` (the declared navigation source) with a link to that section; regenerate `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json` with `python Editor/Scripts/update-offline-documentation.py`. The article and navigation are already declared with the runner (`--articles Editor/Documentation/EditorGuide.md --navigation Editor/Documentation/StudioWeb.md`); check the quickstart example against the article text. (documentation delivery in the spec)
- [ ] **T025** Rendered verification on Windows: every new screen in English and Russian; default, hover, pressed, focus, disabled, selected, open and error states; long labels; narrow window; caret visibility; tooltips; keyboard use. Screenshots saved under `specs/021-studio-collaboration-sessions/evidence/`. macOS is reported as blocked here and tied to its CI job. (FR-017, AGENTS visual rules)
- [ ] **T026** Validation and convergence: `python script/check_contribution.py` through the review stage, `$speckit-converge` against the approved spec, `swiftlint --config .swiftlint.yml` on the changed files, and the JavaScript and localization checks.
- [ ] **T027** Independent review in a separate context with the handoff listed in the plan; fix findings and repeat the affected checks; record the review; `python script/check_contribution.py spec-kit done --item specs/021-studio-collaboration-sessions`.

## Dependencies

T001 blocks T004, T005 and everything that reuses the prototype. T002 blocks T017. T003 and T004 precede T005. T006 precedes T011 and T021. T007 and T008 precede T011 and T012. T009 to T015 precede T016. T017 to T021 precede T022. T016 and T022 precede T023. T024 and T025 can run after T022 and in parallel with T023. T026 and T027 come last.

## Local verification

- The Windows path probe reproduced Foundation write failure at 608 UTF-16 units, including with the extended path prefix.
- The full Windows Editor test package ran 41 selected session tests after snapshot integration. The later focused Swift runs cover 33 tests across the updated protocol, host, pacing, stable reads, presence and temporary folders, plus three transport readiness tests. The browser collaboration suites pass 60 tests.
- A native Windows WebSocket exchange passed against a local test socket. A separate disposable Ada Cloud run with PostgreSQL and Redis verified authenticated editor room creation, immediate routing after readiness with two guests, denial before authentication and the room-full control.
- The supplemental [session notices](session-notices.png) ([source](session-notices.html)) were explicitly approved on 2026-12-10. Runtime verification and macOS results are tracked by T025.
- The [Windows mixed-client run](evidence/windows-session.md) exercised host admission, snapshots, a saved change, removal, folder cleanup and host termination with a local Ada Cloud relay backed by PostgreSQL and Redis. The Playground participant ran the production JavaScript session and transport code in Node.
- The offline catalog matches its guide sources. The full Studio localization check also reports the pre-existing missing rig-inspector message for reach errors.

## Coverage of the spec

| Spec item | Tasks |
| --- | --- |
| FR-001 to FR-003 | T008, T011, T012, T015 |
| FR-004, FR-005, SC-005 | T009, T016 |
| FR-006 | T010 |
| FR-007 | T021 |
| FR-008, SC-004 | T017, T022 |
| FR-009 | T003 to T005, T018 |
| FR-010, FR-011, SC-003 | T019, T020, T022 |
| FR-012, FR-013, SC-002, SC-006 | T013, T014, T023 |
| FR-014, SC-007 | T001, T004, T006, T023 |
| FR-015 | T005, T008, T011, T012, T021 |
| FR-016, SC-008 | T008, T023 |
| FR-017 | T015, T020, T021, T025 |
| US1, US2, US3 | T016, T022, T023 |
| Documentation delivery | T024 |

## Increment 4: Convergence

- [ ] **T028** Verify the viewer's execution and asset boundary across a live update. Use a Studio guest to open a project with an in-root model, sprite and linked tile set, then have the host replace the active scene with one that refers outside the received project. Confirm contained assets still render, the outside reference is refused, and no trigger marker is written. Reference cases belong in `Editor/Tests/AdaEditorTests/EditorSessionViewerBarrierTests.swift`. (FR-011, SC-003; expands the T019 runtime evidence)
- [ ] **T029** Reconcile transport-loss timing with the 10-second edge case in the approved spec. `CloudWebSocketTransport` currently treats a closed socket as terminal, and the relay ends a room when its host socket disappears. Verify interruption timing with the local relay and preserve the existing explicit End behavior. Document how the ticket and room lifetimes satisfy the edge case, or take an incompatible requirement back for approval. (FR-001, FR-015; expands T011 and T022)
- [ ] **T030** Validate 20 MiB transfers with the Windows system WebSocket transport. The local fixture in `script/validate_windows_relay.py` covers full native frames, WebSocket fragmentation and cancellation. Run the packaged Studio against the Playground and local relay in both directions. (FR-014, SC-001; expands T016 and T022)
