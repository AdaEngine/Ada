# Stream dense transform changes

- **Slug** — dense-hierarchy-staging
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

The transform query checks the five existing Added and Changed predicates directly on the bound columns. Sparse propagation keeps the small list of changed nodes. Once the dense threshold is crossed it retains just the changed IDs, then reads each transform once for the forest. Ordered child IDs live in one array. If a parent, relationship or global is missing, the system reruns the original change filter before writing any transforms. Unaffected branches keep their previous values and change sequences.

## Validation

Update a dense forest, move a branch, insert a transformless gap and allocate a missing global. Verify final matrices and component journal entries. The old staging path copied 192 full dirty rows for the extra hierarchy snapshot. Dense propagation now retains no duplicate relationship snapshots.

See [test results](test.md) for reproduction. This optimization does not change authoring, public API, scene formats or configuration.
