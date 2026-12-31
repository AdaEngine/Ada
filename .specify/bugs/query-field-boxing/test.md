# Scalar query property access verification

- **Slug** — `query-field-boxing`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The warmed scalar loop used to create 793 wrappers. The bounded-allocation assertion and the repeated field access check both pass. In a separate instrumented 120-actor run, wrappers per update fell from about 42,300 to 1,400. The full script still spends time on control flow, list values and collection.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter scalarQueryWrapperCount`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 2 tests in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
