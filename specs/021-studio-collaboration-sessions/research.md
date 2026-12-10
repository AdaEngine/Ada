# Research: Collaboration Sessions in Desktop Studio

Findings from the repository on 2026-12-09 (origin/main 53a6eb1e) and from a read-only review of the uncommitted guest prototype on branch `codex/studio-session-join` (worktree `.claude/worktrees/sj`). The review was done by a separate agent; its three most serious findings were re-checked against the code (revision overflow, `enableAdaScript` on the received resource root, temporary folder without marker). Build and test status of the prototype is unverified.

## What exists

| Area | State on main |
| --- | --- |
| Playground sessions | Complete for host and guest: `Editor/WebUI/src/collab/*`, `Plugins/AdaWebExportPlugin/Runtime/studio-peers.js`, tests, article in `StudioWeb.md` |
| Relay client | `CloudWebSocketTransport` in `AdaMultiplayer`: reliable, ordered, no send pacing, `ready` and `connected` collapsed into one event |
| Cloud API client | `EditorCloudAccount.request`; `createMultiplayerRoom()` sends an empty body, so it creates game rooms, not editor rooms |
| Native sessions | None on main. A guest prototype (about 1550 lines, uncommitted) exists in the `sj` worktree |
| Host inputs | `EditorProjectFileWatcher` (coalesces file events, 0.15 s latency), `EditorSceneViewportModel.cameraState(for:)`, `EditorInspectorSidebarViewModel.selectedEntity` |
| Guide | `Editor/Documentation/EditorGuide.md` has no sessions section; offline catalog is built by `Editor/Scripts/update-offline-documentation.py` |

## Decisions

### D1. Session code lives in `AdaEditor`, transport stays in `AdaMultiplayer`

- **Decision**: a new folder `Editor/Sources/AdaEditor/Session/`. The transport is reused.
- **Rationale**: the session needs the project store, the viewport and Cloud account state, which are editor types. Only the relay client is generic.
- **Alternatives**: a new engine module (rejected: nothing outside the editor uses it); a second WebSocket client in the editor (rejected: duplicates the transport and its tests).

### D2. Adopt the guest prototype file by file, not as a whole

- **Decision**: take the files with these verdicts: `EditorSessionProtocol` (reuse with fixes), `EditorSessionGuest` (reuse with fixes), `EditorSessionInvite` (as is), `EditorSessionCameraOverlay` (reuse with fixes), `EditorSessionTests` (extend), router, launch-argument and Windows-auth diffs (reuse). `EditorSessionViewerModel` and `EditorSessionViewerView` are rewritten. The temporary interop test is not committed.
- **Rationale**: the wire-level guest matches `protocol.js` closely. The viewer has the unsafe parts.
- **Fixes required** (each becomes a test first): revision range check (`isSafeInteger` equivalent; `revision + 1` traps at `Int.max`); case-fold collisions across revisions, not only within one; extension rule (`Assets/png` is accepted today); `Docs/x.MD` case; names capped by code points, not grapheme clusters; a cap on pending assemblers' memory; the host peer bound on the relay's `ready`, not the first `connected`; distinct end reasons (`expired`, disk full, invalid data) instead of one "no session" message; selection outline and Playing mark.
- **Coordination**: that worktree is another agent's uncommitted work. This branch copies from it read-only and never edits it. The owner of that worktree should be told that native session work continues on `021-studio-collaboration-sessions`, to avoid two diverging copies.

### D3. The guest opens a dedicated session viewer, not a normal project

- **Decision**: a received project opens in a separate viewer surface that builds only a scene viewport, a read-only file and scene tree, and the participant panel. It never constructs the workbench, terminal, agent, build, run or language services. Save, Run, Terminal and Agent are drawn disabled with a stated reason, as in the proposal.
- **Rationale**: FR-010 and FR-011 are then true by construction rather than by hiding buttons, and a test can assert the viewer's dependency set. A read-only mode inside the full workbench would have to guard every service and would regress whenever a service is added.
- **Hardening of the viewport** (the review found these paths already leak in the prototype): never call `UIComponentRuntime.enableAdaScript` for a session resource root; never run `ProjectSystem.loadProject` on received metadata beyond reading the title and startup scene as plain values; build `ProjectDirectories` with a fixed per-session storage identifier and user-data and cache directories inside the session folder, never from the host's `project.id`; disable viewport edit shortcuts instead of discarding their results.
- **Residual risk**: scenes, models, images and audio from the host are decoded in-process by the existing decoders. The plan limits them by the existing size caps and extension allow-list and records the risk for the independent review. It is not removed by this design.
- **Alternatives**: a read-only mode of the full workbench (rejected, see rationale); a web view of the Playground (rejected in the spec).

### D4. Session folder: private location, marker, launch sweep, retried removal

- **Decision**: `<application support>/AdaStudio/Sessions/<short id>` (not the system temporary directory; on Linux `/tmp` is shared). A marker file records the session, the process and the start time. At launch Studio deletes every folder whose marker is missing or whose process is gone. Removal retries with backoff, because on Windows files held by the viewport can block it. Studio also removes the folder on application quit.
- **Rationale**: SC-004 requires no folder after a crash and restart; the prototype only cleans a stale folder when the next join happens, and only after three hours.
- **Spike result (T002, 2026-12-09, Windows 11, Swift 6.3.1, `LongPathsEnabled=1` in the registry)**: a 504-character relative path under a 90-character root (590 characters in total) fails in `FileManager.createDirectory`, `createFile`, `Data.write(.atomic)` and reading with Win32 error 206 (`ERROR_FILENAME_EXCED_RANGE`). The extended-length form `\?\C:\...` does not work either: Foundation turns it into the URL `file:////%3F/C:/...` and fails with error 123. The executable has no long-path manifest, so the registry switch does not help it.
- **Decision**: no extended-length paths. The session root stays short (`<application support>/AdaStudio/Sessions/<8 characters>`), and on Windows the guest refuses, with `invalidData`, a file whose full path (root, separator and relative path) would be 259 characters or more. Other platforms keep the 512-character limit of the protocol. The shared vectors stay platform independent; the Windows budget is a native-only test in `EditorSessionGuestTests` (T017) using the real root length. The limitation goes into the user article (T024).

### D5. Host reads files only when they are stable

- **Decision**: a save is a debounced burst from `EditorProjectFileWatcher`. The host reads each changed file, hashes it, reads it again after the debounce and sends it only when both reads agree; otherwise it waits for the next event. `revision` is a bounded integer.
- **Rationale**: FR-006 forbids sending half-written files, and file events fire during writes.

### D6. Host pacing is a token bucket in front of the transport

- **Decision**: one bucket (512 KiB/s, 192 KiB burst) for every frame the host sends, control messages first, newest-only presence per recipient. The relay disconnects a sender above 1 MiB/s, and `CloudWebSocketTransport` does not pace.
- **Alternatives**: pacing inside the transport (rejected: it is a shared engine type and other users have different needs; the bucket is a small editor-side wrapper).

### D7. The guest binds the host on the relay's `ready` control

- **Decision**: add a non-breaking way for `CloudWebSocketTransport` to report `ready` apart from `connected` (an accessor or an additional stream; the `MultiplayerTransportEvent` enum is not changed, so existing exhaustive switches keep compiling). Transport tests cover it.
- **Rationale**: the web guest sets its host only on `ready`. With the collapsed event, the first `connected` peer would become the host, which another participant could race.
- **Windows implementation**: the pinned FoundationNetworking runtime failed on a full snapshot chunk in a loopback test. Windows uses the system WinHTTP WebSocket API for complete messages, with cancellation and bounded writes. `CloudWebSocketTransport` retains the same public events and relay envelope. `script/validate_windows_relay.py` exercises a native 96 KiB send, fragmented receive and cancellation. [WinHTTP WebSocket concurrency](https://learn.microsoft.com/en-us/windows/win32/winhttp/concurrency-in-winhttp)

### D8. A project is shareable by its source files, not by every file on disk

- **Decision**: a project is shareable when its build system is AdaScript, it has no Swift targets, and the files that pass the shared path rule fit the limits. Other files, such as build output and caches, are never sent, and the host sees how many files were left out. This reads the spec's "all files are in the portable set" as "all source files". If that reading is not acceptable, the spec needs an amendment before implementation.
- **Rationale**: a literal reading would refuse almost every real project, because build and cache folders are normal.

### D9. One wire implementation check shared by Node and Swift

- **Decision**: `Editor/Tests/Fixtures/SessionProtocol/vectors.json` is read by a new Node test and by a Swift Testing suite. Native-only stricter rules are marked in the file.
- **Rationale**: the spec's FR-014 and its verification section ask that both implementations accept and refuse the same bytes.

### D10. Execution fields in project metadata are cleared before sending and ignored on receipt

- **Decision**: the host clears `ai` (including MCP servers and agent settings), `editor`, `run` (executable, arguments, environment), `runtime`, build targets, and the build and generated paths in the copy of `.ada/project.json`, as Playground's portable copy does. The guest additionally never reads them.
- **Rationale**: native metadata contains fields that start processes. The host clears them so a Playground guest is also safe, and the guest ignores them so a hostile host cannot rely on the host's cleaning.

## Unknowns that remain, and how they close

| Unknown | Closes by |
| --- | --- |
| Windows long-path behavior | Spike at the start of increment 1 (task in `tasks.md`) |
| Whether the prototype builds and its tests pass on current main | First task of increment 1, before any reuse |
| 3D rotation convention between Studio and Playground presence | Interop vector with a known camera pose, in increment 2 |
| Where the relay would be reachable for a real two-machine check | Local relay for tests; production stays a deployment decision |
