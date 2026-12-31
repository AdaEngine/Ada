# Pose extraction beyond the entity history limit

- **Slug** — dense-pose-journal
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

The journal retains the last observed sequence for each written component type and for structural changes. A bulk write records the final sequence once. Ordinary readers still get the exact ordered stream or the original overflow signal. Readers that re-read all palettes and transforms only ask which types changed. This keeps memory proportional to the number of observed types. Structural changes, invalidation and untracked storage remain conservative.

## Validation

Publish 32,769 global transforms between two extractions. The old path increased the geometry build count from two to three. Check the final transform and the unchanged build count, then remove the skin before another 32,769 writes. The next frame must drop its palette. Journal tests exercise mixed writes that have left the ring, structural edits, invalidation, cursor recovery and raw access.

See [test results](test.md) for reproduction. This optimization does not change authoring, public API, scene formats or configuration.
