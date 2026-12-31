# Packed palette draw splits verification

- **Slug** — `packed-skin-draws`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The 120-rig fixture required twelve pages before the change. It fits in one large page and checks current and previous matrix bytes while growing, reordering and shrinking. The per-rig maximum stays at 256 joints. Color and directional shadow images were checked on SAGA Vulkan.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter crowdPaletteGrowthPreservesHistory`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 1 test in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
