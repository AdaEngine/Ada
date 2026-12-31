# Independent poses and skins verification

- **Slug** — `coincident-pose-passes`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The matched fixture originally produced 137 transient pose snapshots. The joined path produces none and preserves the matrices of each owner. Cross-linked ownership and paused players exercise the general path.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter independentSkinRowsMatchOwners`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 31 tests in 6 suites passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
