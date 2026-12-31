# Dense scene update verification

- **Slug** — dense-scene-updates
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Summary

The focused regressions reproduce the extra work and lost notifications in
the original code. They pass after the changes, including comparisons with
full preparation and serial propagation.

## Local reproduction

Run the following Swift Testing suites serially in a debug build. Use a
fresh scratch directory if the local toolchain retains objects referencing
an older component layout.

~~~sh
ADAENGINE_PERF=1 swift test --no-parallel --filter 'QueryIterationRegressionTests|ResourceLifetimeTests|UnsafeBoxLifetimeTests|ComponentChangeJournalTests|AdaTransformTests|AnimationLOD3DTests|MeshVisibilityLOD3DTests|VisibleMesh3DListsEquivalenceTests|Model3DIncrementalExtractionTests|Model3DRenderItemsExtractionTests'
~~~

## Checks performed

Windows x86_64, Swift 6.3.1. The checks use allocation and work counters or
compare output against a fresh computation. Timing is excluded from unit test
assertions. Each row describes a failing regression and its focused suite
after the fix and after refactoring. Suites overlap. The last column counts tests
that executed successfully in each run. Each focused suite also selected
one opt-in timing test, skipped until the combined performance run.

| Reproduction | Failure before correction | Passed twice |
| --- | --- | ---: |
| Borrow tick pointers from component storage | 500 redundant owners | 14 |
| Update independent transforms and edit a dense tree twice | 533 scalar journal writes and repeated link staging | 25 |
| Move a row during iteration and update independent trees | Stale IDs and only one traversal span | 27 |
| Write more than 32,768 globals and reuse ordinary mesh parts | Lost incremental update and repeated part resolution | 21 |
| Skip a camera frame, change a material, and resume | Rebuilt an unchanged main pass | 23 |
| Move rigid meshes, then exchange two visible slots | Resolved the same batches again | 24 |
| Throw after mutating a borrowed value | The journal missed the stored change | 53 |

The forest tests compare matrices with a serial computation, including rotated
and negatively scaled ancestors, topology changes and unrelated archetype
moves. The rendering tests verify culling, stable source order, material
changes, both matrices, immutable instance attributes and motion settling.
Strict SwiftLint found no violations in the changed Swift files.

## Output excerpt

The standard run completed 86 checks and skipped the two optional timings.
With `ADAENGINE_PERF=1`, all 88 selected tests in 11 suites ran and passed,
including `batchedTraversalCost` and `prepareCost`. The latter two report
costs without asserting a frame-time threshold.

## Residual risks

The checks above cover Windows and the common CPU paths. The number of
workers and the cost of uploading buffers depend on the target machine.
Backend-specific GPU validation remains a separate check.

## Recommendation

Keep the serial and full-rebuild comparisons in the regression suite. Confirm
throughput in release builds with identical scenes and no test instrumentation.
