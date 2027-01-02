# Repeated GPU uploads for packed skeletal history

- **Source** — Animated crowd investigation with 20, 40, 60 and 120 animated enemies.
- **Verdict** — valid
- **Result**: in-contract

Skinning3DUniforms.finishPackedWrites uploads two full 16 KiB palettes per occupied page on every frame. For unchanged entity order, page, joint range and skeleton identity, the second payload is the preceding frame's current GPU page. The render path already binds buffers by explicit slot. The motion pass needs exactly the preceding palette, independent of how it was produced.

Reuse the previous page only for contiguous compatible layouts. Retain the exact repacking fallback for reordering, replacement, gaps and changes between packed and standalone material paths. Keep one extra ring slot to protect reads across the maximum frames in flight. Preserve all joint counts, history and shadow silhouettes. Verify with real GPU buffer identity, readback, motion tests, rendered shadows and the game crowd.
