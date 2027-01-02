# Realistic UI benchmark for AdaUI and GPUI on Windows

**Work item** `102-ui-stress-profiler` · **Revision** 2 · **Status** Draft for approval

Compare the cost of the same editor interactions in AdaUI and GPUI on the user's Windows PC.
Run the original [Realistic UI benchmark](https://github.com/zed-industries/gpui/blob/e7aeb804605e8b220d0213e47617e23a5c258b3b/crates/gpui_platform/benches/realistic_ui.rs)
unchanged. Build its AdaUI counterpart and deliver the measured comparison. The directory
keeps the original task ID for continuity.

## Clarifications

### Session 2027-01-01

- Q: Which screen should serve as the reference? → A: The user selected GPUI Realistic UI in place of the earlier engine profiler and requested the AdaUI version and a comparison run.
- Q: Which computer should run both benchmarks? → A: The user's Windows PC.

## User Scenarios & Testing

### User story 1 — Inspect the workload (P1)

A developer can check a rendered AdaUI frame against the source workload before trusting timings.

1. The initial 1728 × 1080 workspace has a title bar, a 280 px project dock with 600 entries,
   two panes each with seven tabs, breadcrumbs and a 2,000-line highlighted Rust buffer,
   a 420 px chat dock with 24 messages, and a status bar.
2. The two editor panes show distinct seeded files. The first editor starts with its top row
   at index 120 and caret at (140, 16). The active tab index is 2. Project selection starts at 40.
3. The typing case opens a completion popup with a shadow. Chat shows wrapped text and code.
   Capture the workspace outside timing so missing content and clipping can be inspected.

### User story 2 — Exercise the nine upstream actions (P1)

From a fresh, warmed workspace per case, each measured iteration applies exactly one
corresponding step. Compare the state after representative steps and at cycle boundaries.

| Original case | Work per step |
| --- | --- |
| full-refresh | Request a full refresh without changing the document |
| cursor-blink | Toggle the first editor's caret |
| typing | Insert the next character, update the completion query and status, restart the burst every 32 steps |
| editor-scroll | Advance the first editor by three lines and wrap using the upstream visible-line rule |
| project-panel-navigation | Select the next entry modulo 600 and scroll to center it within bounds |
| agent-streaming | Append one word to the last chat paragraph and update the bottom-aligned list |
| hover | Dispatch a pointer move along the upstream 48-step path over the file tree and tabs |
| window-resize | Follow the 32-step size cycle from 1728 × 1080 to 1344 × 888 and back |
| font-zoom | Follow the 18-step cycle between 11 and 20 px in the workspace and both editors |

### User story 3 — Compare results (P1)

A developer runs the two optimized benchmarks sequentially and sees a row for each case,
with the time per operation, relative cost, spread and links to the raw evidence.

1. Both runs identify the source revision, hardware, toolchains, actual rendering backends,
   sample settings and measured boundary. The reader can reproduce each row.
2. A missing renderer, failed check, lost action or incompatible measurement marks the affected
   result unavailable or diagnostic only. The report retains the explanation.

### Edge cases

- Handle scroll wrap, selection wrap, burst resets, long streamed paragraphs and the smallest
  viewport. Preserve clipping, wrapping, syntax coloring and hit targets throughout.
- Check completion counts and actual frame submissions. If iterations skip draws, report
  cost per action and draw counts separately. Flag workload drift when adaptive sampling
  changes the amount of visible content, especially for appending chat text.

## Requirements

### Functional requirements

- **FR-001** Pin GPUI to `e7aeb804605e8b220d0213e47617e23a5c258b3b`. Use the original
  benchmark, production rendering and its assertions. Record any environment prerequisites.
  No replacement Rust viewer or modifications to the measured reference are in scope.
- **FR-002** Build the workspace with AdaUI controls, layout, text, lists, pointer handling
  and GPU rendering. Match the reference's data, seeds, colors, icons, font faces (IBM Plex
  Sans and Lilex), row sizes and visible content. Retain unaffected panels where supported.
  Exclude static screenshots, headless no-op graphics and synthetic timing substitutes.
- **FR-003** Apply the nine actions above. Check one-step behavior, cycles, content counts
  and rendered evidence outside measurement. Retain the upstream scene checks including
  over 4,000 glyph-related sprites and over 150 quads. Verify comparable visible work on
  AdaUI using content and geometric checks independent of backend batching.
- **FR-004** Match GPUI's [unpaced renderer boundary](https://github.com/zed-industries/gpui/blob/e7aeb804605e8b220d0213e47617e23a5c258b3b/crates/gpui/src/app/bench_context.rs#L882-L947).
  Include the action, its layout and paint work, and resulting offscreen GPU submission.
  Exclude fixture construction, initial layout, screenshots, disk I/O, display pacing and
  extra per-frame readbacks. State differences in queueing, caching and synchronization.
- **FR-005** Use the same PC and GPU, optimized builds, no simultaneous benchmarks and
  a warm-up. Target the upstream 20 samples, one second of warm-up and four seconds of
  measurement per case. Run at least two pairs in opposite order. Retain actual counts,
  warm-up, sample durations and any deviations. Smoke checks are separate from measurements.
- **FR-006** Report matching elapsed time per action in milliseconds, using the median of
  per-sample times normalized by iteration count on both sides. Show per-run spread and
  AdaUI/GPUI cost ratios for comparable cases. Include the 8.33 ms reference budget and
  distinguish sample averages from individual-frame latencies. Do not infer displayed FPS,
  dropped frames or input-to-photon latency from unpaced timings.

### Key entities

A **case** defines one starting workspace and a repeated action. A **sample** records elapsed
time and iterations. A **pair** contains one run per framework. Each **report row** ties a
case to its checks, raw samples and comparison status.

## Success Criteria

- **SC-001** A real AdaUI GPU capture shows all four main regions, text and icons. Initial
  state, both buffers and all specified counts match the reference.
- **SC-002** Each action passes state and draw checks. Tests cover 32-step typing and resize
  boundaries, 48 hover positions, the zoom cycle, wrapping and a growing chat.
- **SC-003** Two opposite-order pairs cover nine cases on this PC. Every comparable ratio
  can be recomputed from retained samples. Failures are reported as gaps, never as zero.
- **SC-004** A reader can rerun one case or the suite from the guide and verify a measured
  result. Neither framework is required to win.

## Assumptions

The requested screen is the original simulated editor benchmark. Editing real projects, live
AI services, a general IDE, an engine profiler and unrelated stress screens are out of scope.
The artifact includes a preview of the rendered AdaUI screen. A separate windowed
display-latency experiment would answer a different question.

## AdaEngine Design

Own this work in `Benchmarks/RealisticUI/` with the nearest appropriate tests. Keep the
reference checkout, build caches and raw results outside tracked sources. Pin and attribute
upstream material and preserve its license and font notices. Keep normal engine builds
independent of GPUI. Use existing AdaUI and rendering paths without optimizing either
framework during the comparison. A CPU-only draw-command test would omit submission cost.
A windowed FPS run would introduce refresh pacing absent from the source benchmark.

### User documentation

Provide a Windows walkthrough at `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md`,
link it in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Benchmarks/README.md`.
Document prerequisites, pinned assets, commands, measurement boundaries and limitations.
Verify the single-case example and suite, check DocC generation, navigation and
`python scripts/check-docc-guides.py`. No Studio offline article is affected.
