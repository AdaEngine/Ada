# Implementation Plan: Collaboration Sessions in Desktop Studio

**Branch**: `021-studio-collaboration-sessions` | **Date**: 2026-12-09 | **Spec**: [spec.md](spec.md) (approved revision SHA-256 `fc9e7625…a4edb`)

**Input**: Approved feature specification. Findings and decisions: [research.md](research.md). Types: [data-model.md](data-model.md). Wire rules: [contracts/session-wire.md](contracts/session-wire.md). Validation scenarios: [quickstart.md](quickstart.md).

## Summary

Port the session protocol to Swift inside the editor, add a host (snapshot, admission, pacing, presence, change forwarding) and a hardened guest viewer, and give both a native UI with remote cameras. The wire format, limits and Cloud API do not change; the Playground stays the reference and shares test vectors with the Swift code. The guest never opens the received project as a normal project: it opens a dedicated session viewer that cannot reach the workbench, build, run, terminal, agent or language services.

## Technical Context

**Language/Version**: Swift 6.2 language mode (Windows toolchain 6.3.1, macOS 6.3.2) for the editor; JavaScript (ES modules, Node `node --test`) for the shared-vector test.

**Primary Dependencies**: `AdaMultiplayer` (`CloudWebSocketTransport`), AdaUI, `EditorCloudAccount`, `EditorProjectFileWatcher`, `EditorSceneViewportModel`, CryptoKit/`Crypto` for SHA-256 (already used by the prototype tests).

**Storage**: the guest's session folder only. No Cloud storage, no stored presence, no recent-projects entry.

**Testing**: Swift Testing in `Editor/Tests/AdaEditorTests`; Node tests in `Editor/WebUI/test`; a local relay and mock Cloud API for interoperability (the 015 harness).

**Target Platform**: desktop Studio on macOS and Windows. This machine can run Windows only; macOS evidence comes from CI or is reported as blocked. Linux follows when Cloud sign-in ships there.

**Project Type**: desktop application (Swift package `Editor/`) plus a shared fixture used by the browser tests.

**Performance Goals**: SC-001 (20 MiB open in 60 s), SC-002 (camera within 300 ms), SC-006 (host frame rate drop at most 5% with seven guests).

**Constraints**: relay frame 256 KiB, host send rate at most 512 KiB/s, 512 files, 64 MiB, 16 MiB per file, no remote-triggered trap, every received value validated before use.

**Scale/Scope**: one session per Studio, eight participants, two hours.

## Constitution Check

| Principle | Status |
| --- | --- |
| Approved behavior before planning | Met: spec approved at the revision above |
| Scoped changes, preserve unrelated work | Met: new folder `Session/`, small hooks in existing files; the `sj` worktree is read only |
| Red, Green, Refactor evidence | Planned per task, see Validation |
| Existing validation profile; missing tools declared | Planned; macOS and GPU-free runtime checks listed as blocked where they cannot run here |
| User documentation and verified example | Planned in increment 3 |
| Studio visual proposal and rendered validation | Proposal exists; rendered checks planned for every screen |
| Independent review before closing | Planned, with the residual decoder risk handed over |

No violations. The relay readiness stream is additive. The Windows socket adapter implements the existing transport contract without changing the wire format or its public events.

## Increments

Each increment ends in a state that builds, passes its tests and can be reviewed alone.

**0. Foundation** (no UI). Prove the prototype builds on current main; Windows long-path spike; shared vectors and the Node test; Swift protocol (prototype adopted with the fixes in D2, Red tests first); the transport's `ready` signal (D7); the host-side token bucket (D6); the Cloud client for editor rooms with `purpose: "editor"`.

**1. Host (US1)**. Snapshot builder with the portable rules and metadata clearing (D8, D10); stable-read change forwarding (D5); host state machine (admit, decline, remove, roster, presence forwarding); session controller; presence publishing from the viewport; remote camera overlay in the host's own viewport; session panel and admission prompt; refusal dialog; localization. Exit: a Studio host serves a Playground guest in the interop run.

**2. Guest (US2)**. Session folder with marker, launch sweep and retried removal (D4); session viewer and its hardening (D3); join screen with manual code and link entry; one-session-per-Studio rule; end-reason messages; Follow; selection outline and Playing mark; execution-barrier tests with the canary project. Exit: a Studio guest joins a Playground host with zero markers and no leftover folder.

**3. Mixed session, documentation, verification (US3)**. Three-participant run; frame-rate check; `EditorGuide.md` section and `StudioWeb.md` sentence; offline catalog; rendered checks; independent review.

## Project Structure

### Documentation (this feature)

```text
specs/021-studio-collaboration-sessions/
├── spec.md
├── proposal.html, proposal.png
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/session-wire.md
├── checklists/requirements.md
└── tasks.md               # next stage
```

### Source code

```text
Editor/Sources/AdaEditor/Session/
├── EditorSessionProtocol.swift      # messages, path rule, assembler (adopted + fixed)
├── EditorSessionGuest.swift         # guest state machine (adopted + fixed)
├── EditorSessionHost.swift          # host state machine, roster, admission
├── EditorSessionSnapshot.swift      # portable file set, metadata clearing, stable reads
├── EditorSessionPacer.swift         # token bucket
├── EditorSessionRelayClient.swift   # create/join with purpose, transport pump
├── EditorSessionFolder.swift        # private folder, marker, sweep, retried removal
├── EditorSessionController.swift    # one per Studio, @MainActor, bridges to UI
├── EditorSessionInvite.swift        # join link (adopted)
├── EditorSessionCameraOverlay.swift # remote cameras, Follow (adopted + fixed)
├── EditorSessionPanel.swift         # host panel, admission prompt, refusal dialog
├── EditorSessionJoinView.swift      # code and name entry, waiting, receiving
└── EditorSessionViewerView.swift    # view-only viewer surface (rewritten)

Sources/AdaMultiplayer/CloudWebSocketTransport.swift   # additive ready signal (D7)
Sources/AdaMultiplayer/WindowsRelayWebSocket.swift    # Windows system WebSocket adapter (D7)
Sources/CWindowsWebSocket/                           # asynchronous WinHTTP C bridge (D7)
Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportView.swift   # presence + overlay hooks
Editor/Sources/AdaEditor/UI/EditorProjectOpenURLRouter.swift       # join links
Editor/Sources/AdaEditor/AdaEditorApp.swift                        # launch sweep, launch arguments
Editor/Sources/AdaEditor/Cloud/EditorWindowsCloudAuthentication.swift  # adopted prototype diff
Editor/Sources/AdaEditor/Assets/Localization/{en,ru}.json

Editor/Tests/AdaEditorTests/EditorSession*Tests.swift
Editor/Tests/Fixtures/SessionProtocol/vectors.json
Editor/WebUI/test/collab-vectors.test.mjs
Editor/Documentation/EditorGuide.md, StudioWeb.md
Editor/Sources/AdaEditor/Assets/Documentation/catalog.json
Tests/AdaMultiplayerTests/…   # transport ready-signal test
```

**Structure Decision**: one new folder in the editor, additive hooks in four existing files, one additive change in `AdaMultiplayer`. File and type sizes stay within the lint limits by splitting host, guest, snapshot and UI.

## Risks and how the plan answers them

| Risk | Answer |
| --- | --- |
| Hostile host crashes or fills the guest (revision overflow, unbounded assemblers, case collisions) | Fixes with Red tests first; shared hostile vectors; memory cap on pending assemblers |
| Received project runs code or writes outside its folder | Viewer built without those services; fixed per-session storage identity; canary test (SC-003) |
| Crash or quit leaves hostile files on disk | Private folder, marker, launch sweep, quit hook, retried removal (SC-004) |
| Two diverging native copies of the guest | This branch is the single home; the `sj` worktree is read only; tell its owner |
| Windows path length | Spike first; extended-length paths or a documented refusal |
| Hostile assets in the existing decoders | Residual risk, bounded by size and extension; handed to the independent review |
| Relay not deployed | Local relay for all tests; production enablement is outside this feature |

## Complexity Tracking

No constitution violations to justify.

## AdaEngine Validation

**Task ID**: `021-studio-collaboration-sessions`. Exact owned paths are the files in the source tree above; `tasks.md` lists them per task and the scope is expanded as files are added.

**Profiles**: `editor` (Swift), `web` (shared-vector Node test), `documentation`, `user_documentation`. Run `python script/check_contribution.py` per stage as in `.agents/knowledge/workflow.md`.

**Red and Green** (filtered, bounded runs; the full editor suite is known to hang on Windows):

- `swift test --package-path Editor --filter EditorSessionProtocolTests`, `EditorSessionGuestTests`, `EditorSessionHostTests`, `EditorSessionSnapshotTests`, `EditorSessionFolderTests`, `EditorSessionViewerBarrierTests`
- `swift test --filter CloudWebSocketTransportTests` for the transport signal
- `node --test Editor/WebUI/test/collab-vectors.test.mjs` and the existing `collab-*.test.mjs`
- Use an isolated `--scratch-path` if the shared `.build` reports a toolchain mismatch.

**Runtime and platform evidence**

- Windows: interoperability runs 1, 3, 5 and 6 of the quickstart, canary markers, folder listings, frame-rate comparison, rendered screenshots of every new screen in English and Russian, with default, hover, focus, disabled, error and long-label states.
- macOS: the same runs are required for the release and cannot run on this machine. They are reported as blocked here, with the macOS CI job as the evidence source, and are not claimed as passed.

**User documentation**: article source `Editor/Documentation/EditorGuide.md` (new section **Work together**). Navigation source `Editor/Documentation/StudioWeb.md`: its existing **Work together** section drops the "not available yet" sentence and links to the new Editor Guide section, because the runner requires the article and its navigation to be different files. The offline catalog `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json` is regenerated with `python Editor/Scripts/update-offline-documentation.py`. Declared with `python script/check_contribution.py documentation --task 021-studio-collaboration-sessions --articles Editor/Documentation/EditorGuide.md --navigation Editor/Documentation/StudioWeb.md`. Verified example: quickstart scenarios 1 and 3, with each step compared to the article text.

**Independent review handoff**: the approved spec, this plan, `tasks.md`, the final diff, the validation report, the rendered screenshots with their compliance notes, and a note on the residual decoder risk and the blocked macOS runs.
