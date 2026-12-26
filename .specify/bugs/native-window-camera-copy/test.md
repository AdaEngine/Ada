# Verification of the native-resolution window copy fix

- **Slug**: native-window-camera-copy
- **Result**: verified

In a clean worktree on `e6e005d38`, the headless regression failed on the original camera preparation and passed with the fix. All eight camera-target tests passed. Coverage includes drawable loss and replacement, drawable cache lifetime, a partial viewport, pixel-perfect scaling, and a camera post-effect.

The opt-in SAGA Metal window comparison used the built-in 2D graph and a real macOS drawable. The direct and intermediate paths produced byte-identical readback. The scene clear, camera UI, and overlapping window overlay pixels matched their expected colors. SAGA counted one fewer draw command for the direct path. The related GPU test selection passed, including the sprite layout and tile occlusion smokes and the portable upscaling tests.

Two isolated SAGA Metal copy benchmarks on an Apple M3 Pro reported medians of 0.087–0.089 ms at 1280×720 and 0.161–0.182 ms at 1920×1080 with ten samples per run at each resolution. The window comparison verifies submitted work and output. Whole-frame duration and physical memory traffic remain unmeasured.
