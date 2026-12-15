# Studio interaction performance

Work on main with the existing unrelated edits preserved. Measure the baseline before compiling changed sources. Keep scratch builds, generated assets and traces outside tracked source. Windows Swift 6.3.1, Swift Testing, AdaEditor package and root AdaUI package. Use the same distribution, GPU, resolution, scale, foreground input, fixture revision and capture tool for each pair.

## US1 / FR-001–002

Keep graph topology and geometry independent from camera revisions. Cull before constructing child views, use conservative Bézier bounds for indexed candidate wires, and keep the full input geometry available. Retain the rig path. Use ID-based group bounds and a bounded animation history. Cover zoom, crossing wires, edges, selection order, input and cancellation in real AdaUI tests. Compare horizontal and vertical hidden pairs, groups and the eight-node control. Check a visible interaction at normal and small sizes.

## US2 / FR-003–004

Measure warm JSON and YAML selection, inspector, idle and scrolling separately. Keep ordinary state changes local to the editor section with safe fallback for noncanonical input. Preserve format and external readers. Check the cost of marker, CSG, instance and 2D preview invalidation with relevant fixtures. Limit invalidation to affected dependencies and test stale, reparented and removed data. Preserve concurrent hierarchy work.

## US3 / FR-005

Check large-file input through the real TextEditorViewNode and document binding. Reuse unchanged lines with valid indices and exact offsets. Bound undo storage for small edits, retain a safe refresh after whole-document replacement, and cover Unicode, CRLF, wrapping and folds. Verify final text and report latency independently of display cadence.

## Validation / FR-006 and SC-001–004

Record Red, Green and Refactor in the contribution runner. Repeat each core measurement at least three times, retain raw captures, report spread, p95/p99 and misses. Separately inspect CPU and memory. Preserve rendered appearance, selection, files and navigation. Run owning suites, applicable platform checks, lint and independent review. Document blocked platforms and any missed targets. Update Editor/Documentation/WindowsPerformance.md via Editor/README.md and execute the guide example and link checks. No new dependency or public API.
