# Tasks for isolated Play
- [x] T001 Red, Green and Refactor in Editor/Tests/AdaEditorTests/WindowsPlayChannelTests.swift against the production channel. Check framing, routing and malformed input.
- [x] T002 FR-001–003. Implement Windows child role, launch, ready, exit and Stop in AdaEditor. Test process lifetime, startup failures, paths and restart.
- [x] T003 FR-004,006. Integrate live inspection, hot reload, captures and scenarios. Preserve direct calls elsewhere. Check staged Windows Play and non-Windows isolation.
- [x] T004 FR-005. Verify game rendering and separate PID measurements with both GI configurations. Do not commit project resources.
- [x] T005 Update StudioDebugging.md and AdaEngine.md navigation. Check the example and links and build DocC.
- [x] T006 Run required repository validation, converge against spec and obtain independent review.

## Validation notes

- The Windows Release integration test exercises product Play, scenario input and rendered frames, CLI and MCP session identity, duplicate launch rejection and Stop. A separate lifecycle harness observes OS handles, forced child exit, early Stop, restart and parent teardown. The paired project test uses separate MCP ports for the two editors. Children never start MCP servers.
- The channel suite covers each split point, coalescing, wrong markers and malformed input. In the UI the chosen live entity and component list matched across windows. Reload changed the camera selected by a key. Invalid source retained the last working behavior.
- Swift parsing covered iOS, wasm32 and Linux. A conditional compilation audit checked Windows-only references. No mobile or browser runtime test ran on this Windows workstation.
- Both changed guide pages built in a small DocC catalog. Guide checks, navigation and offline snapshot validation passed. Full catalog conversion failed on a Windows path. The earlier full-package test encountered a dependency conflict. Strict lint on touched Swift files still reports issues outside the changed lines.
- See the local validation artifacts for separate player PID traces. The game and editor were never combined into a single FPS number. The measured workload used idle editor UI, with no user edit gestures. Isolating presentation did not guarantee 60 displayed frames in every rolling second.

The initial independent review requested stronger scenario assertions and current validation evidence. The test now checks the returned status, input, rendered frames, output file and session identity. The review stage must recheck the findings and run the complete validation suite. The task checklist records work performed, not approval or a passing repository gate.
