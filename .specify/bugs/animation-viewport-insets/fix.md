# Animation asset viewport fix

The animation asset editor now hosts the shared viewport directly, as the rig editor previously did. Animation documents also use the existing flush canvas mask. The model hierarchy, toolbar, and camera controls use their normal viewport path. Imported model documents retain their dedicated framing.

The regression test opens a real animation library and measures the viewport against the document bounds at 940 × 520 and 420 × 300.
