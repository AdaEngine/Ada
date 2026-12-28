# Implementation plan for WASM frame performance

Branch `codex/wasm-performance` · 2026-12-27 · [Approved scope](spec.md)

## Summary

Export one benchmark executable with two independent Swift scenes. Use URL selection, a small browser HUD and a repeatable comparison driver. Obtain a same-build baseline before optimizing an observed cost, then repeat the exact inputs.

## Technical context

Swift 6.2 language mode, Swift 6.3.2 Release for WASI via the stock export plugin, JavaScriptKit, Mado and the pinned SAGA WebGPU host. Use Windows hardware Chrome with a fixed 1920 × 1080 backing canvas. Reports stay local. Keep 10k/50k sprites and 1,024/4,096 mesh instances active. Standard targets are 120/60 FPS and p95 of 14/21 ms. Keep idle, lifecycle and frame limits intact.

## Constitution check

The user approved revision e78150b8. Preserve that boundary and keep new files in the separate worktree. Record Red, Green and Refactor, run production exports and request independent review. There is no Studio control change, external publication or dependency change. The same conditions apply after research.

## Project structure

- Add the web-only product in `Package.swift`. Use `Benchmarks/WASM/Sources/{Showcase,Fireflies,Foundry}.swift` for lifecycle and scene code.
- Keep browser controls, presentation sampling and reporting in `Benchmarks/WASM/{showcase,metrics,prepare,run}.mjs`. Attach to the exported loader without changing other apps. Keep motion and rendering in Swift.
- Compare stages in profiles. Narrow the shared optimization to a measured bottleneck, registering exact paths with the runner before editing. Reject changes that rely on unbounded caching, alter output or vary quality. Keep the SAGA checkout unchanged.
- See [research](research.md), [data model](data-model.md), [browser contract](contracts/browser.md) and [validation](quickstart.md).

## AdaEngine validation

Run `node --test Benchmarks/WASM/metrics.test.mjs` through the contribution TDD stages. Check invalid intervals, hard failures, changed workload and one count per successful presentation. Add a focused regression in the owning suite for the selected optimization. Run the runner's selected Swift, documentation and tooling checks, real browser smoke and lifetime tests, and native GPU validation if shared rendering changes. Record inaccessible hosts as blocked.

Run the reproducible routes, compare images, state, latency and temporal behavior, and use three alternating pairs per load following SC-001 through SC-004. Include the AdaWebPlayer browser golden. Show full per-run results and any misses. Add `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WASMFramePerformance.md` and link from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Benchmarks/README.md`. Execute the documented commands, check links, run `python scripts/check-docc-guides.py` and build DocC. Hand off final scoped diff, reports and screenshots for independent review.
