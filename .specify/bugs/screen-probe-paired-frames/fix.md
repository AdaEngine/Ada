# Compare ray guidance with matching geometry arrival

- **Slug** — screen-probe-paired-frames
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Factor the immediate mesh-field scheduler used by the paired panel check into a room helper. Opt in for the two ray-guidance rooms too. Each pair now computes actual mesh fields on the same update. All other tests and production continue to use their existing schedulers.

## Validation

Reproduce FR-304 with the original 48-frame sequences, unfiltered pixels and whole-frame grid. Six of twelve separate Vulkan runs failed. Eleven different image pairs were observed in the first sampled frames.

See [test results](test.md) for reproduction. This test change does not change authoring, public API, scene formats or configuration.
