# Establish a closed room before measuring sunlight

- **Slug** — roof-light-baseline
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Settle the real scene with the sun off. Require a populated field with no pending or excluded meshes, then let the sun shine on the closed roof for 34 frames. Compare the closed sample to the thirtieth frame after the roof moves. Keep both measured frames, require the original threefold change and also require a visible increase above 0.05, as in the open-room check.

## Validation

The full Vulkan suite measured 0.344 closed and 0.781 open. In two of sixteen isolated processes the initial image was already too bright to triple. With light present during geometry arrival, white walls can retain light from the partly built room. Varying the immediate scheduler from one to six slots changed the closed baseline. All twelve controlled trials passed the original ratio, so that experiment alone did not reproduce the intermittent failure.

See [test results](test.md) for reproduction. This test change does not change authoring, public API, scene formats or configuration.
