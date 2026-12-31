# Keep the moving-light samples in range

- **Slug** — clipped-point-light-probe
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Use a fixed exposure of −2 EV in this one linear test scene to leave headroom for the readback. The light intensity, surfaces, filters, probe locations, thirty-frame window and twofold change requirement are unchanged. Extra assertions reject clipped samples and check that the brighter side switches. This is a measurement fix. Production lighting is unchanged.

## Validation

On Windows Vulkan, move the point light from one side of the room to the other. The original brighter patch had all 81 sampled green values at 255 in ten of ten independent runs. Four failed the twofold comparison. The readback could not distinguish additional light above white.

See [test results](test.md) for reproduction. This test change does not change authoring, public API, scene formats or configuration.
