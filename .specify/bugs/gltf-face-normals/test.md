# Missing glTF triangle normals verification

- **Slug** — `gltf-face-normals`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The generated glTF previously had no normal attribute. Opposite windings now produce opposite unit normals and degenerate input remains finite. A Vulkan capture of the Khronos Fox renders the skinned mesh and its texture.

## Checks performed

Windows x86_64, Swift 6.3.1. The focused Swift Testing executable exited successfully. The equivalent package filter is `swift test --no-parallel --filter triangleNormalsForMissingGLTFAttribute`. For GPU checks enable `ADAENGINE_GOLDEN_SAGA=1` on a Vulkan host.

> Test run with 1 test in 1 suite passed

This result covers the local regression. Other backends and platform builds need the corresponding CI jobs.
