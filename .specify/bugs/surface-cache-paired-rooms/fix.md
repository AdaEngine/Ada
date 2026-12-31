# Synchronize mesh field arrival in the paired panel check

- **Slug** — surface-cache-paired-rooms
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

For the two rooms in this test, build the real geometry fields with the registry’s immediate scheduler and enough slots for the shell and one panel. This removes background scheduling variation from the stochastic radiance comparison. The production scheduler and other GPU checks remain unchanged.

## Validation

Measure the bare wall and the neighboring patch in the room with a light-only panel. Before synchronizing mesh field arrival, three of ten processes failed the 70 percent minimum. The shader uses the frame index to choose sampling directions, so geometry arriving on a different frame changes the samples.

See [test results](test.md) for reproduction. This test change does not change authoring, public API, scene formats or configuration.
