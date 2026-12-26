# Ownership and invalidation

| Owner | Inputs and reuse | Invariant |
| --- | --- | --- |
| AdaUI node | Current proposal, content, environment and local layout state | Skip only measurements that cannot change the result. Placement and required invalidation still run. |
| Lazy stack | Ordered stable IDs, row heights, spacing and viewport | Geometry follows the current data. Retain mounted rows around the viewport only. A clamped offset and programmatic scrolling must repopulate them. |
| Workspace drag | Start geometry, active divider, translation, clamp limits and release | Preserve capture, terminal position, cancellation, focus and persisted sizing. |
| Timeline | Rig hierarchy, selected clip, filters, expansion, scroll and selection | Distinguish summary, populated and empty channels. Preserve key identity and inclusive row and time bounds. Do not reuse stale rows after changes. |
| Preview | Current model, library, clip, clock, pose and camera | Preview state belongs to the active workspace. A change commits through existing history. Replacement and close invalidate outstanding work. |
| Scene tab | Source snapshot, file identity, revision and prepared data | Reject stale completions. Preserve dirty files and edit readiness. One transform drag commits at most one reversible edit. Preserve untouched source and unknown fields. |

UI state remains main-actor isolated. Background work can consume only safe snapshots. Release resources with the original owner. No new persistent data, global cache or public serialization API.
