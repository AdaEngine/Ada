# Isolate AdaScript Window Play on Windows

**034-isolate-windows-play** · Improvement · 2026-12-15

## User Scenarios & Testing

### Run the saved game (P1)

A developer launches Ada Studio on Windows and runs a saved
AdaScript project with the usual Window command. The editor keeps its editable scene.
The game appears in its own OS window with the project title, dimensions, input,
scene camera, active build settings and diagnostics preference. Its renderer can
submit and present frames while the editor is busy. The user can distinguish the
two PIDs in Task Manager and the editor Output.

### Stop and recover (P1)

Stop, closing the game and closing the editor each end the owned game session.
A failed launch or a child crash reports the error in Output, leaves the editor
usable and permits a new run. A delayed exit from an earlier run must not reset
the next one. An unrelated Studio process is never targeted.

### Inspect, reload and capture (P1)

Select a live entity in the game and see its current components in the editor.
Edit an AdaScript buffer and observe a compatible change in the same running game.
An invalid update reports the error and keeps the previous code running. Capture
the game through Studio and run a scripted Play scenario against the same session.

### Play on iPadOS, iOS and Web (P1)

Play runs in the same process as its host on iPadOS, iOS and Web. Preserve
each platform's existing tools and execution model. No second application,
desktop process launcher or interprocess connection is required there.

### Compare frame times (P2)

Measure the game by its PID, separately from editor presentations, at 1920 × 1080
with the same camera and content, both with SOLYARA and without GI. Include both
focus states. Report GPU time, frame gaps, mean FPS and worst rolling second.

## Requirements

- FR-001. Windows AdaScript project Play in Window mode uses a separate game
  process by default, including launches through the editor command service.
  No opt-in setting or Atrio-specific launcher is required.
- FR-002. Run the same installed executable in a game-only role. It owns a new
  runtime, window and rendering device. Do not initialize a second editor, an
  editor server or a remote deployment service. Keep the project's resource and
  save paths. Use the existing project validation and runtime construction.
- FR-003. The launching editor owns the child lifetime. Use a private, local
  session channel. Propagate startup errors, log output and termination. Release
  session resources on exit. Never use a process name to stop a game.
- FR-004. Preserve native keyboard and mouse controls and project window settings.
  Keep Scene Play, Debug, embedded previews and SwiftPM unchanged. Play on iPadOS,
  iOS and Web stays in process. Keep macOS and Linux behavior unchanged in this
  Windows implementation.
- FR-005. Do not silently downgrade image quality, switch off SOLYARA or cap the
  player to obtain a better result. Do not ship Atrio content in the engine.
- FR-006. Associate runtime inspector selection, component updates, hot reload
  including unsaved source overrides, game frame capture and Play scenario commands
  with the owning session. Reject stale replies. Complete or cancel outstanding
  requests on exit. Keep the existing capture metadata and scenario results.
  Transfer frames on demand only. Neither rendering loop depends on synchronous
  per-frame communication with the other process.

### Edge cases

Cover paths with spaces and non-ASCII names, repeated Play, invalid project,
Stop during startup, child exit, parent exit, and parallel unrelated sessions,
late replies, failed reload and a capture requested while the child is closing.

## Success Criteria

- SC-001. Staged Windows Studio produces separate editor and player PIDs. A
  rendered game window responds to input while the parent remains editable.
- SC-002. The lifecycle cases release the correct player. A following run works.
  Verify live selection, a successful and a rejected hot reload, frame capture
  and scripted input against the correct child. Verify that iPadOS, iOS and Web
  use their existing in-process Play paths without desktop dependencies.
- SC-003. Record paired PresentMon traces and the minimum over complete rolling
  seconds against the 60 FPS target. If GPU contention remains, report it.
- SC-004. Run focused automated lifecycle tests, native build and staged smoke
  tests. Check the user guide and its navigation.

## Assumptions

Both processes share one physical GPU and may duplicate resources. Isolation
removes CPU scheduling dependencies and cannot guarantee spare GPU capacity.

## AdaEngine Design

This extends Windows Project Run in AdaEditor. Keep the build settings and
runtime plugin contracts of ADR-0009 and the reload behavior of ADR-0007. The game role reuses the existing AdaScript project runtime.
The session owner belongs to the project command layer. Only Windows Window Play
needs the local transport. Other hosts call the runtime directly. The renderer
and SAGA remain process-local. A second swapchain inside the editor still couples the
two frame loops. A second full editor would duplicate unrelated UI work.
No change to the editor layout or new controls is intended.

Update the existing DocC article
`Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioDebugging.md` and
the linked Studio guide navigation. Include the platform differences, an example
run, PID check, inspector, reload, capture, Stop and recovery. Verify the commands
on a local project, run documentation link checks and build the guide.
