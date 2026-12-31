# Repeated skinned part resolution verification

- **Slug** — `shared-skin-batches`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Adjacent compatible skins previously resolved the same parts twice. The fixture observes three resolutions instead of four and checks that distinct source data survives. Visibility equivalence and skinned GPU checks cover the batch output.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter adjacentSkinsResolvePartsOnce`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 1 test in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
