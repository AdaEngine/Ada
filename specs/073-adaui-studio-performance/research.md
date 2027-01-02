# Findings and decisions

### Panel resize

The workspace already invalidates geometry on drag. A layout subview asks a child for a size before placement. A flexible frame or scroll view can in turn measure a whole subtree even when finite proposed dimensions settle its own answer. Prove the shortcut with instrumented content and retained geometry tests. A wider cache keyed only by width could return stale text or environment results. Repeated new proposals also make an unbounded text cache unsuitable.

The lazy stack consults the old offset during reconciliation. If the last row is above that offset, it can currently instantiate the whole list. Test the subsequent clamp and real scroll targets before changing the range.

### Animation

Reading the clamped offset calls the row builder. The drawing and marquee loops read it repeatedly. Ruler input consults unrelated filters. A missing track also conflates summary and empty channel rows. Use a single resolved set of rows for an operation and query only intersecting rows and key times. Validate pose, history and clip invalidation. Do not retain all visible key arrays between frames. Playback state belongs to the existing preview player.

### Scenes

Manual opening and background workspace preparation have different owners. The viewport already supports progressive spawning, yet some preparation and release paths still synchronously revisit the document. Measure those separately. Prefer the existing prepared model, target indexes and incremental entity encoder where source and revision match. Blanket reuse across tabs risks stale edits. A partial scene cannot be edited until its existing readiness guard permits it.

### Evidence

Use real Studio and the production view and input paths. An isolated layout probe can count work but cannot establish displayed frame rate. Preserve all rendering settings and record display constraints independently of CPU timings.
