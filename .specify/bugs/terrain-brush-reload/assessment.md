# Lost terrain palette and cold reload on an instance stroke

- **Result**: in-contract

A user's stroke on the sixteen-region Valley heightfield leaves the mesh palette empty and the brush disarmed. The saved version edit-16e21000 still contains all four prototype IDs and paths. Refresh currently replaces the palette with nil when the runtime surface is transiently unavailable. Changing the resource URL before every paint also requests a complete cold load, rebuilding unchanged render and query data.

Preserve scene and history contracts. Keep source metadata for the active selection through the handoff, check that asynchronous responses still belong to that resource, and reuse resident heightfield data when making an identical private checkpoint for placement. Do not write to the original. Verify palette recovery, isolation, paint, history and cancellation. Measure time to visible publication separately from save on a disposable Valley copy. Target under a second for feedback.
