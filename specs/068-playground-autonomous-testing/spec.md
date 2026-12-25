# Feature Specification for Autonomous Playground Testing

- **Work item** 068-playground-autonomous-testing
- **Created** 2026-12-24
- **Status** Draft
- **Request** Implement the proposed Playground testing tools in order so the assistant can reproduce a gameplay bug, fix it, and verify the fix.

## User Scenarios & Testing

### User Story 1 — Run a gameplay scenario and check the result (P1)

A creator asks the assistant to verify that passing an obstacle scores once and that restarting clears the current score. The assistant starts a fresh solo Play session for the current browser project revision, replays a timed keyboard sequence, and checks values read from the running game. It can repeat the same scenario after an edit and identify which revision produced each result.

1. Given the bundled `side-scroller-3d` example, when the assistant plays through one obstacle and restarts, then the report shows the score before the obstacle, the single increment, the score remaining stable until restart, and the reset afterward. Restart preserves the best score according to the existing game rules.
2. Given a change that awards points twice, when the assistant repeats the same scenario, then the failing assertion identifies the checkpoint, watched field, expected value and actual value. Restoring the rule makes the same scenario pass.
3. Given a text-only model, when the scenario runs, then it still returns checks, bounded diagnostics and state. A vision-capable model may also request game frames at named checkpoints.

### User Story 2 — Exercise mouse, touch and fixed-step gameplay (P2)

A creator asks the assistant to check a game menu by clicking or tapping and to reproduce a physics or timing bug by advancing a known number of game ticks. The assistant operates on the game surface through the same hit testing and input handling as player input.

1. Given a game menu and HUD, when a scenario clicks or taps Start and then Restart, then the requested game controls receive the events and the scenario verifies the resulting game state. Test at a desktop viewport and a touch-sized viewport.
2. Given a game with a jump action, when the assistant holds the action for 12 ticks, releases it and advances another 30 ticks, then the report identifies the sampled tick and live player position. Repeated runs from the same fixture produce the same discrete state and numeric values within the declared tolerance.
3. Given a scenario with a held input, when the creator stops the run, then the test session releases the input and stops. A subsequent run starts with an empty input state.

### User Story 3 — Run saved AdaScript regression tests (P3)

A creator asks the assistant to run the game's whole test suite or a named test after changing a gameplay rule. The assistant receives per-test results and source locations and can rerun the same selection after a fix.

1. Given the existing tests in the 3D side-scroller example, when the browser assistant runs the suite, then tests that advance `TestWorld` execute with their existing source and assertions.
2. Given a failing test, when the assistant filters for it, then the result includes its name, source location, outcome, duration and assertion diagnostics. Given a filter that matches nothing, the result reports that explicitly.
3. Given an ordinary Play session or exported game, when it loads a project with tests, then test functions and test-only sources stay out of the game execution path according to the existing AdaScript contract.

### Edge Cases

- An invalid scenario fails before sending input. A missing or ambiguous entity, component or field produces an explicit assertion result. A runtime error, timeout or cancellation produces an execution status and marks any remaining checks as unevaluated.
- A project edit, scene change, account or conversation switch, preview reload, or late callback invalidates the run when its ownership or revision changes. Previously captured results still identify the revision they describe.
- A compile error reports diagnostics for the tested revision. A frame capture failure is reported separately from state assertions. An assertion that was skipped or could not read its target can never count as a pass.
- A delayed or backgrounded browser can time out a real-time run. Fixed-step checks count acknowledged simulation ticks and do not infer progress from elapsed wall-clock time.
- Missing runtime or provider capabilities yield an actionable unavailable result. Live multiplayer, browser chrome, native windows and published games are outside the test input boundary.

## Requirements

### Functional Requirements

- **FR-001.** The assistant MUST advertise and execute testing actions through the existing Playground tool catalog and permission path. Availability MUST reflect the negotiated Player and provider. Plan mode can describe tests. Executing a test follows the same permission boundary as Play. Test execution creates no project edits or Undo records.
- **FR-002.** Every scenario MUST bind to the current project's content revision and open scene, load a fresh isolated solo Play session, wait for readiness and release all run resources at termination. A creator's active Play session, authored scene and file contents MUST be protected during the run.
- **FR-003.** The first delivery MUST replay a bounded sequence of keyboard presses, releases and holds, provide named checkpoints, and return run identity, revision, execution status, diagnostics, requested live snapshots and optional completed game frames. Reads MUST occur at a synchronized point in the running world's update. Snapshots expose transforms, supported native component fields and typed AdaScript component fields for the requested entities, including entities spawned during Play.
- **FR-004.** Scenario assertions MUST support existence, equality and numeric comparisons including an explicit tolerance. Each result MUST report the checkpoint and field, outcome, expectation and observed value or lookup error. The report MUST distinguish `passed`, `failed` and `incomplete` assertions from scenario execution status. A scenario without assertions reports evidence without an assertion verdict.
- **FR-005.** The second delivery MUST provide pointer movement, mouse button actions and touch tap, hold and drag on the game surface through its normal gameplay and UI routing. Coordinates are relative to the rendered surface, with viewport dimensions attached to the run. The assistant MUST receive a visible frame only when the game produced one and the call can return images.
- **FR-006.** The second delivery MUST also support scenarios indexed by simulation tick. Inputs for a tick are applied before its game update. State checks are evaluated after the requested update completes. When a capture is requested, the returned frame identifies the corresponding completed game frame. Runs that cannot acknowledge the requested game tick MUST report the failure explicitly.
- **FR-007.** The third delivery MUST run authored AdaScript `@test` functions in the current revision, including tests in `Tests/`, and honor project source and contract settings. It MUST support running all tests or a filtered selection and return per-test outcomes, counts, source diagnostics and durations. Passing assertions require actual execution. An unavailable runner, test discovery failure or empty selection yields its own result.
- **FR-008.** Test execution MUST isolate project data to the test job, enforce input, output, runtime and concurrency limits, and support cancellation. Permission and revision checks apply at dispatch and result delivery. No test job joins a multiplayer session, gains operating system access, sends project source to a new service, or exposes editor credentials. Tests and captures use the existing assistant result path.

### Key Entities

- **Test run** — the selected project, scene and revision, the run identity, requested steps or test filter, and execution status.
- **Checkpoint** — a named position in a scenario with elapsed time or tick, selected live state, and an optional completed frame.
- **Assertion result** — the checkpoint, field, comparison, expected and actual values, and pass, fail or incomplete outcome.
- **Regression test result** — a test's name, source location, outcome, duration and diagnostics for the tested revision.

## Success Criteria

### Measurable Outcomes

- **SC-001.** A real 3D side-scroller scenario reports an increment of exactly one, a stable score before restart and a reset. Introducing and then repairing a scoring regression produces pass, fail and pass on three invocations of the same scenario through the browser assistant.
- **SC-002.** A real game-surface fixture exercises a menu with a mouse and with touch. Three fresh fixed-step jump runs under the same settings agree on sampled tick and game phase, and agree on position within the fixture's tolerance.
- **SC-003.** The browser regression action runs the existing 3D side-scroller test suite. A failing assertion reports a source location, a filter runs only matching tests, and an unknown filter produces a distinct outcome. Include at least one test that calls `TestWorld.run` through a helper.
- **SC-004.** Cancellation, a stale revision, a missing watched field and an unavailable Player produce distinct results. None reports a passing check or mutates the authored project. A text-only provider can verify a gameplay assertion. A vision-capable route can return a frame from the same scenario.

## Assumptions

- Deliver the three stories in order. Each story has its own acceptance check before the next story is added. All three are in scope for the feature.
- Browser Play is the authority for browser gameplay, rendering and input. `@test` execution is intended for gameplay rules in an isolated test world. Fixed-step reproducibility is evaluated on the same fixture and runtime, with explicit tolerances for numeric comparisons.
- Test actions are available through existing assistant conversations. This design adds no panels, buttons, visual states or manual-run UI.

## AdaEngine Design

The WebUI assistant owns permission checks, project revision, tool dispatch and report delivery. The fixed AdaPlayer owns input routing, scene loading, simulation, synchronized world reads and capture. Preserve the existing desktop scenario API and reuse its step and watch semantics where they fit. Share typed state serialization and scenario contract logic where ownership permits. The browser test session uses the normal Player scene and gameplay path with isolated state. The existing preview can reuse a world when its source snapshot is unchanged. Every test run needs a fresh runtime identity and must release it at termination. Keyboard-timed replay can use the current input and capture bridge as its starting point. Synthetic input stays in the test session. Verify touch through the game's touch input and UI hit testing. The current browser pointer bridge translates touch pointers into mouse events, so the touch route needs an explicit implementation and fixture. The fixed-step action advances the existing scheduler and acknowledges simulation completion separately from frame presentation.

The AdaScript regression tool runs in a browser-local, cancellable context and uses the existing test discovery, assertions, source locations and `TestWorld` behavior. WASI currently rejects synchronous test-world stepping because the scheduler needs the browser event loop. The browser runner needs a cooperative execution path that yields while the scheduler advances, including calls inside test helpers. An always-on native test service would add source transfer and deployment dependencies. It is an alternative requiring a separate design decision if browser-local execution proves infeasible. A dedicated browser worker is an isolation option, and still needs an execution path that yields to its scheduler. The existing native test command retains its current behavior.

Browser verification uses the exported Player and bundled examples. Exercise the full assistant dispatch path with deterministic provider fixtures, including grouped hosted schemas and the local or BYOK catalog path. Verify keyboard input, state and vision capture, mouse and touch event routing, tick completion, stale results and cleanup, then run browser and native AdaScript test parity checks. Target Chrome on the available workstation and a touch device or touch-enabled browser context. Report device and hosted limitations from the checks actually run.

Update the [Studio Web user guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md), discoverable through [AdaEngine DocC Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and the existing [offline Studio navigation](../../Documentation/DocCTheme/guides.json). Add prompts using `side-scroller-3d`, expected assertion and test reports, device and Player prerequisites, Stop behavior and how to rerun after editing. Update the [browser agent guide](../../Editor/Documentation/AgentGuides/browser.md) for action availability. Execute the public example, validate DocC guide links and check the regenerated offline documentation snapshot before review.
