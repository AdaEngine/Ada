# Avoid rebuilding unchanged explicit instance batches

- **Result**: in-contract

## Reproduction

A fixed camera looking at 8,000 stationary cube instances mixed with 441 ordinary lamps spends approximately 1.8 ms per frame in Main3D.PrepareVisible. The extraction cache can already establish that there are no edits, but it never publishes a reusable batch revision if even one source uses explicit placements.

## Constraints

Share a batch revision only across consecutive stationary snapshots with unchanged geometry, material state, membership, previous transforms and placements. Preserve all camera and visibility checks. Explicit placements cannot use the rigid-motion buffer update path. A skipped view must observe the next edit, including a change to an individual placement. Keep the existing fallback for unsupported features. No public API or scene setting changes.
