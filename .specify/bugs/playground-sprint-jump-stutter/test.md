# Browser Play regression verification

## Scope of the recorded browser runs

The timings below come from the local development preview, which also had
unpublished starter assets and earlier frame-pacing and cache work. They
show that the callback and frame-queue changes fixed the measured slowdown
in that preview. The isolated patch preserves the upstream application
frame-rate policy.

## Callback lifetime

The focused assertion was run against real WebAssembly Player measurements.
It failed before the repair with 33,218 additional JavaScriptKit handles
over 15,094 SAGA submissions. It passed after the repair with six additional
handles over 14,972 submissions. During the completed 178-second replay, the
repaired host had 45–55 live handles and accepted 103,425 more submissions
than in the initial sample.

A local test rejected one actual render packet before sending its admission
callback. The final Player handled the rejection and continued presenting at
approximately 60 FPS. The two samples after rejection advanced from 948 to
1,250 canvas presents while live bridge references fell from 66 to 60.
The injection was confined to the test host.

## Frame pacing

The test replays the original project snapshot in Windows Chrome with
sprinting, repeated jumping and mouse orbit. Sun shadows are enabled.
It counts completed scene frames and compares frame intervals with the
WebGPU host's presentation progress.

The repaired frame queue produced 59.92–60.08 FPS in movement windows in the
1280 × 720 test and also held approximately 60 FPS in the 1600 × 900 test.
Neither run had intervals longer than 50 ms. With only the callback lifetime
repair, the usual presentation queue delivered 45–51 FPS in the first
three movement windows. The ordered queue is enabled for Studio Play.

The rendered 1600 × 900 capture shows the third-person model, its sun
shadow and the debug 60 FPS badge. Both package exports use the pinned
SAGA WebGPU JavaScript host without modifications.

## Deployed local project

The exact final WASM was loaded from the original local Playground project
at revision 2. A 1600 × 900 Windows Chrome replay ran for 179 seconds with
movement continuing through second 174. Movement windows measured
59.91–60.09 FPS, with a 17.1 ms worst-window 99th-percentile frame interval
and a 21.8 ms longest measured interval. The Swift bridge held 34–66 live
handles while SAGA accepted 103,533 additional packets and the browser
host presented 10,418 more canvas frames. The focused assertion also
passed on this run, with six additional references over 15,003 submissions.

## Repository checks

WASI release builds, the native agent contract fingerprint check and all
13 selected WebUI preview, Playground and native-contract tests passed.
The scoped SwiftLint comparison adds zero findings and leaves seven
pre-existing findings in the Player files. The existing contribution task
also reports unrelated worktree changes outside its registered scope and
the full platform matrix was not run.
