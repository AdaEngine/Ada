# WASM frame performance in Swift tech demos

**Branch** `codex/wasm-performance`

**Created** 2026-12-27

**Status** Draft for approval · Improvement

**Request** Improve AdaEngine game frame rates in a separate worktree and show the result in high-FPS Swift or AdaScript tech demos.

## User Scenarios & Testing

### User story 1 — Play two live scenes (P1)

A player opens a local browser export, sees motion immediately after loading and can affect it with the pointer. The two scenes exercise different costs in a real game frame.

| Scene | Interaction | Standard load | Stress load | Target at 1920 × 1080 |
| --- | --- | ---: | ---: | ---: |
| Firefly Current | Steer a luminous swarm between two swirling currents. Click to send a ripple through it. | 10,000 moving sprites | 50,000 | 120 FPS |
| Orbital Foundry | Orbit a sunlit ring of moving metal tiles. Click to send a wave down the ring and watch the shadows move. | 1,024 moving instances | 4,096 | 60 FPS |

**Independent test** Open each scene directly, leave it running without input, then steer, trigger a wave, switch loads and reset. The scene keeps moving, the visible response follows the input and reset restores the original formation. The counter shows the selected load and the current frame rate. The default scenes are the performance targets. Stress results show where the frame budget runs out.

### User story 2 — Verify an engine improvement (P1)

A developer replays the same motion and input on two engine builds. They need to distinguish a faster simulation from more completed frames and identify why long frames occur.

**Independent test** Run the same scripted route twice from the same seed. Check the state at fixed simulation times, the number of active and drawn objects, and representative images before comparing results. A hidden tab, a resolution change or a failed render invalidates the run and explains why.

### Edge cases

- A missing hardware WebGPU adapter or a lost device produces an actionable message. A failed or partial run cannot produce a passing score.
- On a slower display, show the measured browser callback rate alongside the result. A refresh-limited run cannot verify a higher target.
- Pausing, hiding or detaching the canvas suspends work without building a queue of missed ticks. Resume with fresh timing. Keep explicit frame limits, event wakeups and the current two-presentation bound.

## Requirements

### Functional requirements

- **FR-001** Both Swift demos must use AdaEngine's normal browser export and SAGA WebGPU path. The simulation changes every frame. Include layered translucent sprites in 2D and lit geometry, moving shadows and camera motion in 3D.
- **FR-002** Provide direct launch links, keyboard controls for switching loads and resetting, a repeatable automatic route, and a compact toggleable readout with scene, active count, physical canvas resolution, FPS and p95 frame interval. Switching modes starts a fresh sample.
- **FR-003** Count completed copies to the game canvas once each. Keep browser callbacks, simulation updates, GPU submissions, texture acquisition and completion distinct. Report the elapsed sample time, frame count, FPS, median, p95 and p99 completion intervals, intervals over 50 ms, and the workload and machine settings in a local machine-readable report. The browser compositor may display fewer images.
- **FR-004** An optimization must reduce measured work or waiting in the shared engine or export path. Attribute the gain with a profile separating simulation, render preparation, browser transport and presentation waits. Avoid moving the simulation to JavaScript, increasing queue depth, reducing quality, skipping objects or slowing game time to inflate FPS.
- **FR-005** Preserve existing application pacing, ordering, input, window lifetime, capture and device-error behavior. Keep the AdaScript player as a regression check. The benchmarks must be usable offline over loopback after export. No telemetry or publication is required.

### Key entities

A **workload** fixes the scene, seed, route, object count, lighting, render scale, canvas dimensions and pacing. A **run** records one build and workload, its environment, validity, timing samples and visual and simulation checks.

## Success Criteria

### Measurable outcomes

- **SC-001** On the reference PC, aim for at least 120 and 60 completed canvas frames/s respectively in the standard scenes. The p95 interval targets are 14 ms and 21 ms on the 143 Hz test display. Report every missed target and its measured limiting factor.
- **SC-002** Show a repeatable gain over the unoptimized engine. Require at least 10% more completed frames/s on a workload below the refresh ceiling, or at least 10% lower p95 frame interval at equal or higher FPS. For the improved metric the difference between medians must exceed the range of baseline results. Neither standard scene may lose over 5% in FPS or worsen by over 5% in p95. Report both stress loads as well.
- **SC-003** Use identical demos and measurement code with baseline `ab04a35c2` and the candidate. Alternate build order in three pairs per workload. Warm each run for 5 seconds after loading, then measure 30 seconds in the foreground. Compare medians of the three runs and retain per-run values. Report FPS as completed frames divided by elapsed seconds. Repeat noisy comparisons before attributing a speedup.
- **SC-004** Check moving content, matching scene state and counts, input response and equivalent images under existing browser golden tolerances at fixed checkpoints outside timed runs. Reject blank, stale or out-of-order frames, an extra median frame of input latency, visual regressions, WebGPU validation errors or unbounded growth. Exercise resize, hide, restore, reset, and explicit 30 and 60 FPS limits. A normal AdaScript player scene must still render and respond to input.

## Assumptions

Swift is the proposed first language because it exercises the engine directly and the request allows either language. Building parallel versions in AdaScript, modifying Studio controls, changing the scripting VM, changing other repositories and publishing demos are outside this first pass. The reference environment is Windows, Ryzen 9 7900X, RTX 4070, a hardware-accelerated Chrome session delivering about 143 callbacks/s, and a Release WASM build using Swift 6.3.2 in WSL. Use full render scale, fixed quality and a 1920 × 1080 backing canvas. Record driver, browser, device scale and dependency revisions. Results apply to that setup.

## AdaEngine Design

### Current evidence and boundaries

A pilot used the existing local Zerg Rush export (compressed WASM digest starting `53931dc7e80c37`) in headless Chrome 159.0.8154.113 with hardware WebGPU on NVIDIA Lovelace. New browser contexts used the default Fast setting, which renders 3D at 75% per axis. Each run warmed for five seconds after 30 completed copies, sampled the menu for six seconds, started the first wave and held fire for ten seconds. Tracing was off. The order was 720p, 1080p, 1080p, 720p.

| Canvas | Menu FPS | Combat FPS | Browser callbacks/s in combat |
| --- | --- | --- | --- |
| 1280 × 720 | 67.32, 78.66 | 47.68, 54.26 | 142.95, 142.41 |
| 1920 × 1080 | 65.28, 63.33 | 46.19, 46.68 | 142.48, 143.03 |

These short observations count SAGA canvas completions. They show a gap under load but do not identify a bottleneck. This prebuilt game is separate from the worktree and cannot serve as the before build for the new demos.

[WindowGroup](../../Sources/AdaEngine/Scenes/WindowGroup.swift) supplies display-synchronized pacing with a 60 Hz fallback. The [browser scheduler](../../Sources/AdaPlatform/Web/BrowserApplication.swift) uses that fallback. Replaying ten seconds of ideal 144 Hz timestamps through the current Swift decision admitted 600 updates with this policy and 1,440 without a policy. Standalone games can already run without that limit. The [earlier player regression](../../.specify/bugs/playground-play-frame-pacing/test.md) shows why raising every app's cap could reduce completed output.

The demos belong with the playable benchmarks under `Benchmarks/`. AdaPlatform owns redraw scheduling, AdaRender owns SAGA presentation and resource lifetime, and the web exporter owns the packaged host and optional diagnostics. Use the existing [SAGA browser contract](../../Documentation/Designs/saga-migration.md) and [browser checks](../../script/web_golden_saga.mjs). The current export's `?stats` counts texture acquisitions. Cross-check results against SAGA's completed presentation count and distinguish timestamps from estimates. No speculative backend replacement or new dependency is proposed.

### Documentation and verification

Add `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WASMFramePerformance.md` for game authors under **Development and profiling** in [AdaEngine.md](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and link the demos from [Benchmarks](../../Benchmarks/README.md). Include the exact Release export and loopback commands, one replay, controls, interpretation of the timing report and refresh limits. Exercise the published example commands from a clean checkout, check links and run the DocC guide checks and documentation build.

Verify the exported assets over HTTP, hardware-rendered browser images and lifecycle, the affected module tests and browser golden tests. Shared GPU changes also require the native SAGA validation suite. Record unavailable checks separately.
