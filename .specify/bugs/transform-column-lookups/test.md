# Dense animated hierarchies verification

- **Slug** — `transform-column-lookups`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

A 24 by 16 forest used to publish 384 scalar writes. The batched path avoids those writes and the test checks transforms and change notifications after a second, partial edit. The separate independentClipRowsMatchSinglePlayers test compares 137 animated rows to individual players.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter animatedForestBatchesGlobalWrites`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 2 tests in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
