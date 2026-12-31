# Pose extraction beyond the entity history limit verification

- **Slug** — dense-pose-journal
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Publish 32,769 global transforms between two extractions. The old path increased the geometry build count from two to three. Check the final transform and the unchanged build count, then remove the skin before another 32,769 writes. The next frame must drop its palette. Journal tests exercise mixed writes that have left the ring, structural edits, invalidation, cursor recovery and raw access.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Run the package tests serially with the following filter.

~~~sh
swift test --no-parallel --filter 'Model3DIncrementalExtractionTests|ComponentChangeJournalTests|Model3DRenderItemsExtractionTests'
~~~

Both focused runs passed all 19 tests in 4 suites. The initial focused run failed the retained geometry assertion as expected.
