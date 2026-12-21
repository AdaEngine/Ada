# Isolate AdaScript Window Play on macOS

**052-macos-window-play** · Improvement · 2026-12-21

## User Scenarios & Testing

### Run and inspect the game (P1)

Run a saved AdaScript project with the usual Studio Window Play command or
the equivalent product command on macOS. Studio stays editable. The game has
its own process, Metal queue, input, window and frame loop. Its PID appears in
Output. The selected project settings, language, diagnostics, inspector,
hot reload, game capture and scripted scenarios continue to work.

### Stop and recover (P1)

Stop during startup or gameplay, close either window, or end the child
unexpectedly. Studio releases the owned session, reports launch failures and
allows another run. A stale event cannot affect the new session.

## Requirements

- FR-001. Extend the existing Windows window-player role and session protocol
  to macOS. Launch only the current executable with a distinct session ID,
  inherited pipes and the selected project. No network listener or shell.
- FR-002. Keep play-in-viewport, other hosts, exports and the existing Studio
  layout unchanged. Keep project resolution, shading and postprocessing intact.
- FR-003. Stop only the owned child. Close pipes on shutdown and handle EOF,
  failed launch, crash, cancellation and repeated Play without a second editor.
- FR-004. Preserve existing controls, logs, inspection, reload and frame tools.
  Allow local Metal HUD diagnostics via the inherited launch environment.

## Success Criteria

- SC-001. Verify different PIDs, a real frame, scenario input, Stop and a
  successful subsequent run on staged macOS Studio. Exercise channel failures.
- SC-002. Benchmark Medival siege at 2048 × 1400 against the 60 FPS goal,
  recording actual completed frames and any remaining bottleneck.
- SC-003. Verify focused tests and guide links. Document platforms not run.

## Assumptions

Both processes share one physical GPU. The project is trusted local code.
The request concerns the existing macOS desktop Window Play path.

## AdaEngine Design

Extend spec 034 to macOS. AdaEditor owns launch, process lifetime and tools.
Reuse the game runtime and the existing session protocol with a native macOS
process adapter. A second editor would duplicate UI work. An extra window in
the same process shares the main loop. Keep rendering and simulation local
to the child. No game-specific code, new controls or global HUD settings.

Update the existing StudioDebugging article under
`Sources/AdaEngine/AdaEngine.docc/Articles/Studio` and check its navigation,
including Play, PID verification, profiling, Stop and retry on a real project.
