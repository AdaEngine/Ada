# Implementation plan for Realistic UI

**Date** 2027-01-01 · [Approved design](spec.md) · Task `102-ui-stress-profiler`

## Summary

Reuse the pinned GPUI benchmark without edits. Run an opt-in Swift executable in the
root package with the same nine actions and assets. Collect raw Criterion samples and
AdaUI samples on one Windows PC with ordered, separate launches.

## Technical context and ownership

Windows x64, Swift 6.3.1 in the package language mode, Rust 1.100, Python 3.11+.
Keep temporary checkouts and measurements in ignored output. Production GPU submission
uses Direct3D 11 on GPUI and SAGA Vulkan on AdaUI. Separate preview readbacks from timing.
Use the editor snapshot test's AdaUI mount, tessellation and draw path with reusable
targets and GPU resource retention. Use benchmark-only access to internals without changing
public runtime API. The CLI engine target only builds AdaEngine, so build the opt-in
executable with SwiftPM in the same Windows developer environment after ada_tool preparation.

## Project structure

- `Package.swift` registers only the opt-in product. In `Benchmarks/RealisticUI/`,
  `Sources/Fixture.swift` owns the data and transitions, `Sources/Workspace.swift` and
  `Sources/Panels.swift` own AdaUI composition, `Sources/Renderer.swift` owns submission,
  and `Sources/Benchmark.swift` owns validation, sampling and output.
- `Benchmarks/RealisticUI/compare.py`, `test_compare.py` and `README.md` own the paired
  runner, report validation and usage. Reference fonts, icons and licenses remain with
  the unmodified pinned checkout. Retain attribution in the benchmark documentation.
- `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md`,
  `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Benchmarks/README.md` deliver
  the user guide and navigation. The design artifacts live beside this plan.

## AdaEngine validation

Record Red, Green and Refactor on the production comparison path with
`python -m unittest discover -s Benchmarks/RealisticUI -p test_compare.py`.
Exercise uneven sample sizes, malformed evidence and incompatible runs. Validate actual
state cycles and a real GPU frame in the executable. Verify fixture size, view geometry,
CPU-side actions, delivery and GPU completion. Check the original GPUI assertions and
capture AdaUI preview pixels. Run a focused case and then GPUI, AdaUI, AdaUI, GPUI,
retaining per-run logs, counts, configuration and medians. Keep diagnostic cases distinct.
Verify guide links, DocC, `python scripts/check-docc-guides.py`, preflight, Review and Done.
Send the final diff and measured evidence to an independent reviewer. Report blocked checks.

## Constitution check

The exact spec is approved. No other worktree changes are part of the task. Recheck
ownership and approval before code. The comparison targets Windows only, with no change
to the renderer or Studio. The paired median and scene checks cover FR-001 through FR-006.
