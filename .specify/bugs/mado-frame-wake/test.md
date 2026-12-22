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
