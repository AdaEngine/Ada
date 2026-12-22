# Mado frame wakeup verification

- **Slug** mado-frame-wake
- **Assessment** [Frame wakeups](assessment.md)
- **Fix** [Frame wakeup repair](fix.md)
- **Result**: partial

The exported AdaWebPlayer reproduced 12 Mado animation callbacks in 200 ms after
canvas retirement. The fixed export recorded zero callbacks and presented again
after remount. The 160 × 96 golden comparison passed with mean error 0.4594 and
1.40625% of pixels outside per-channel tolerance. The contributor runner recorded
Red, Green and Refactor using the same Chromium test.

Windows runtime evidence is pending. The native HWND test is enabled in the
Windows SwiftPM workflow. Browser WebGPU presentation and remount were exercised
in Chrome on macOS with the Swift 6.3.2 WASM export.

## Integration checks

- The macOS WindowGroup and window-pacing filter passed 11 tests.
- Studio's AOT Web export presented the shader graph sprite at 1024 × 700 and
  760 × 540 and resumed after remount. The exported fixture used the same Mado
  browser runtime as the published ARM64-compatible revision.
- Mado built on Ubuntu ARM64 and WASI with Swift 6.3.2. The Ada window lifecycle
  test passed on X11 under Xvfb and Wayland under headless Weston, using Ada's
  headless renderer with the published Mado source.
- The Studio Web build passed. Its documentation search test reproduces the
  same incorrect visionOS ranking with the `origin/main` catalog and contract.
