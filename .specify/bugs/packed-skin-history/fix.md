# Packed pose history on the GPU

The current pose page remains available to the following frame. The current ring therefore uses one additional slot beyond the maximum number of frames in flight. Stable packed entries refer to the prior page at the same offset when their joint count, skeleton identity, and frame agree. Pose generation can advance independently.

A changed slot makes the entire page use a separate history buffer. The CPU swaps the previous and current arrays on frame boundaries, so only remapped ranges need reconstruction. Each changed range uses the entity's preceding pose when compatible, or its new pose after a discontinuity. A standalone pose owns its buffers. Shadow and main passes retain the same current GPU buffer, layout, and joint count.

This change is internal to the renderer. It requires no new scene settings, asset changes, public API, or guide updates.
