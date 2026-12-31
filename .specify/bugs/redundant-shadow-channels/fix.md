# Store one depth value per shadow texel

- **Slug** — `redundant-shadow-channels`
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Changes

The pipeline descriptor, the directional atlas and the GPU visibility prepass use the same R32F target. Each pass still writes 32-bit floating-point depth. The filter samples, cascade selection and depth/stencil target are unchanged. Replacing either texture now invalidates cached tiles. Four 2048 × 2048 tiles occupy 64 MiB of color storage instead of 256 MiB.

The [rendering guide](../../../Sources/AdaEngine/AdaEngine.docc/Articles/Guides/EngineRenderingFoundation.md) documents the memory cost. See [verification](test.md) for reproduction and results.
