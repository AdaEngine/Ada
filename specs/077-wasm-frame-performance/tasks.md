# Tasks for WASM frame performance

## Setup

- [x] T001 Confirm the isolated Swift 6.3.2 toolchain, dependencies, and web export with Package.swift.
- [x] T002 Record Red for completed-frame samples, invalidation and summaries using Benchmarks/WASM/metrics.test.mjs. Implement Benchmarks/WASM/metrics.mjs, record Green and Refactor. See [Run.samples](data-model.md).

## User Story 1 — Play both scenes

Independent test — launch either route, interact, switch load, reset, suspend and resume, inspect real frames.

- [x] T003 [US1] Wire Package.swift and Benchmarks/WASM/Sources/Showcase.swift for shared time, seed, route and commands. Cover both [Workload.scene and Workload.load](data-model.md).
- [x] T004 [P] [US1] Draw and steer the two ordered sprite layers in Benchmarks/WASM/Sources/Fireflies.swift.
- [x] T005 [P] [US1] Build the rotating metallic ring, light, shadow and camera in Benchmarks/WASM/Sources/Foundry.swift.
- [x] T006 [US1] Package the HUD, pointer and keyboard controls and errors using Benchmarks/WASM/prepare.mjs and Benchmarks/WASM/showcase.mjs. Exercise both loads and scene transitions.

## User Story 2 — Verify engine gains

Independent test — replay identical workloads with two exports and compare counted completions, image and state checks, latency and long frames.

- [x] T007 [US2] Exercise invalid and successful runs through Benchmarks/WASM/run.mjs. Save a baseline including warmup, sample data, workload and environment.
- [x] T008 [US2] Profile shared execution under Sources/AdaRender, Sources/AdaSprite and Sources/AdaScene. Register the identified owner and focused tests, capture Red, improve the measured path and record Green and Refactor.
- [x] T009 [US2] Compare three pairs per load with Benchmarks/WASM/run.mjs and report medians, spread, p95 and target misses. Check input, counts, stability, images, lifecycle and frame caps. Verify the AdaScript player via script/web_golden_saga.mjs and run applicable GPU suites.

## Delivery and review

- [x] T010 Update Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WASMFramePerformance.md, Sources/AdaEngine/AdaEngine.docc/AdaEngine.md and Benchmarks/README.md. Run guide, example, navigation and DocC checks.
- [x] T011 Converge specs/077-wasm-frame-performance against actual evidence, run the contribution review profile, obtain independent Ada review and verify Done.

Execution of T009–T011 includes recording failed or unavailable checks. See [measurements and limitations](results.md) and the contribution runner report for the separate acceptance decision. A completed task does not imply hardware validation or release approval.

## Dependencies and strategy

T001 and T002 precede US1. T004 and T005 can proceed independently after T003. T006 makes both playable. US2 uses the resulting immutable baseline. Profile and visual capture may be prepared separately but timed runs must be sequential. Finish documentation after measurement and review the complete change.
