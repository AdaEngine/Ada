# Normals on small rotated meshes verification

- **Slug** — `scaled-pbr-normals`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The rotated centimeter-scale fixture failed the normal-view image check before the shader change. It matches the equivalent unit-scale fixture on SAGA Vulkan. The skinned rendering and shadow fixtures also passed.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter smallModelNormalsMatchWorldSpaceGeometry`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 1 test in 2 suites passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
