# Quickstart: validating Studio collaboration sessions

Validation guide only. Contracts: [session-wire.md](contracts/session-wire.md); data: [data-model.md](data-model.md).

## Prerequisites

- Two or three participants: desktop Studio built from this branch (host and/or guest) and a Playground built from the same branch (`python ada_tool.py build playground`, `python ada_tool.py serve playground`).
- A local Ada Cloud relay or the 015 two-participant harness with `/v1/multiplayer/sessions` and `/v1/multiplayer/join` accepting `purpose: "editor"`. Use the local service for these checks.
- Two test accounts. An AdaScript test project with a scene, about 20 MiB of portable files split into files up to 16 MiB each, and the canary files listed below.

## Canary project

Add these to the host project and expect none of them in a guest's copy:

- a fake provider key in the project's AI settings and in a leftover chat file
- an agent attachment and a build-output folder
- an `ai.mcp` server entry and a `run.executable` entry in the project metadata that would write a marker file if started
- a script, an import step and a build command that each write a marker file if run

## Scenarios

1. **Studio host, Playground guest (US1, SC-001, SC-002, SC-005).** Share from Studio, join from Playground, admit. Time to open a 20 MiB project; fly both cameras; confirm names and follow. Inspect the received file list for canaries.
2. **Refusal before a session (US1 scenario 5).** Share a project with native Swift sources and one above 64 MiB. Expect a reason and no relay request.
3. **Playground host, Studio guest (US2, SC-003, SC-004).** Join by code and by link; expect the join screen to wait for an explicit **Join**. Open the canary project, wait, leave. Expect zero markers written, a view-only banner, disabled actions with reasons, and no session folder afterward.
4. **Cleanup paths (SC-004).** End the session five ways: guest leaves, host ends, host removes the guest, kill Studio during the session and relaunch, disconnect the network. After each, list the application's session location.
5. **Mixed session (US3, SC-007).** Studio host, Studio guest and Playground guest; remove one guest; host saves a change; all remaining participants receive it.
6. **Hostile host (FR-009).** A test peer sends traversal paths, drive and reserved names, links, oversized values, bad checksums and malformed frames from `vectors.json`. Expect `invalidData`, nothing written outside the session folder and a visible reason.
7. **Frame rate (SC-006).** Seven guests joined, host viewport camera moving: compare the frame rate against a no-session baseline.
8. **Storage (SC-008).** Compare the mock Cloud's stored objects before and after.

## Expected evidence

Test output for the Swift and Node suites, timings for scenarios 1 and 7, the marker and folder listings for scenarios 3 and 4, and rendered screenshots of every new screen for the platforms and states in the plan's validation section.

On Windows, run `python script/validate_windows_relay.py` from a shell configured for the pinned Swift toolchain. The fixture covers 96 KiB payloads in both directions, a fragmented inbound WebSocket message, and cancellation of an outstanding receive. SwiftPM options such as `--scratch-path` can follow the script name.
