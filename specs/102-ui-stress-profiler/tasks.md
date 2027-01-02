# Realistic UI tasks

## Setup and evidence

- [x] T001 Confirm the pinned reference and nine smoke cases, declare the guide and isolate the opt-in target in Package.swift.
- [x] T002 [US3] Record Red, Green and Refactor on normalized samples and failures in Benchmarks/RealisticUI/test_compare.py and compare.py.

## Workspace and actions

- [x] T003 [US1] Reproduce the pinned generators, icon set and fonts in Benchmarks/RealisticUI/Sources/Fixture.swift and document upstream attribution in Benchmarks/RealisticUI/README.md.
- [x] T004 [US1] Compose the project dock, editors, completion overlay and chat in Benchmarks/RealisticUI/Sources/Workspace.swift and Panels.swift.
- [x] T005 [US1] Mount and submit through AdaUI and SAGA in Benchmarks/RealisticUI/Sources/Renderer.swift. Inspect full and typing captures.
- [x] T006 [US2] Exercise each step and cycle boundary, warm the renderer and record samples and submission checks in Benchmarks/RealisticUI/Sources/Benchmark.swift.
- [x] T007 [US3] Exercise single-case and paired reports in Benchmarks/RealisticUI/compare.py, keeping raw samples, missing data and workload warnings.

## Delivery

- [x] T008 Document verified commands and limitations in Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md, link from AdaEngine.md and Benchmarks/README.md, check guides and DocC.
- [x] T009 Check convergence against specs/102-ui-stress-profiler/spec.md, run repository validation and request independent review, then verify Done when all prerequisites pass.

## Validation status

The checklist records execution of the work, including the validation request. The
repository has not reached Done. Review preflight blocks the platform matrix and
dependency advisory review for the manifest change. The full Review checks did not
run and Done verification has no current Review evidence.

Both offscreen suites passed their nine smoke cases on the RTX 4070. The final paired
report has 18 rows, each with 20 samples per renderer. The two hover and two chat rows
are diagnostic. The separate editor-scroll command also passed both pairs. The local
evidence directory is `.build-tools/realistic-ui-102` in the primary worktree. See
`final/report.md`, `single/report.md`, `frames.log` and `frames/*.png`.
The post-review zoom check in `font-check.txt` compares the actual GPU readbacks.
The project and chat docks remained pixel-identical, while the editor changed.
The nine comparison tests, targeted SwiftLint, Ruff and the guide checker passed.
DocC generated the article and navigation in WSL using the Windows module symbol graph.
Native Windows DocC rejected filenames in the combined catalog.
