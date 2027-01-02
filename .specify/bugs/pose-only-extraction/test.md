# Pose-only extraction verification

- **Slug** — `pose-only-extraction`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Changing the pose of a skinned cube used to advance geometryBuildCount from two to three. It now remains at two. The fixture checks moving bounds and forces the ordinary extraction path on an invalidating edit.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter skinnedPoseReusesGeometry`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 1 test in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
