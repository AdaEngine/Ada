# Avoid GPU work on clear-only 2D and empty UI passes

The 2D node binds its view constants only when the sorted transparent items
need drawing. Clear-only passes still clear the same target, use the same
viewport, and signal completion.

The UI node still publishes its projection in the usual place. It uploads
the constants while opening the first render pass and reuses the buffer
across passes split for glass. It skips committing when there is neither
a UI pass nor a pixel-perfect composition. This avoids an ordered-retirement
wait in SAGA's WebGPU queue.

The browser regression observed 25 unused projections after warm-up both
before the fix and with the UI upload change alone. The centered projection
came from the 2D camera. The matching change is in Main2DRenderNode. The
independent review found that 2D items retain their binding, and that glass
and pixel-perfect composition keep their existing ordering.
