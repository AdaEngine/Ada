# Stream dense transform changes verification

- **Slug** — dense-hierarchy-staging
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Update a dense forest, move a branch, insert a transformless gap and allocate a missing global. Verify final matrices and component journal entries. The old staging path copied 192 full dirty rows for the extra hierarchy snapshot. Dense propagation now retains no duplicate relationship snapshots.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Run the package tests serially with the following filter.

~~~sh
swift test --no-parallel --filter 'AdaTransformTests|AnimationLOD3DTests|ComponentChangeJournalTests|Model3DIncrementalExtractionTests'
~~~

Both focused runs passed all 27 tests in 4 suites, including animation, extraction and change journal coverage.
