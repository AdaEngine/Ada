# Deferred camera verification

The headless test reproduces uniform ring eviction with a live source camera and no extracted view. It passes with the fix and confirms eviction after the source camera ID is removed.

In Windows Chromium, the four comparable late movement windows contained 399 new 624-byte buffers before the fixes and zero with both fixes. The capture still shows delayed WebGPU completion and slow frames. A separate smoke test used the updated local Playground project and observed the debug FPS badge, an animated running character and its directional shadow.

Raw local evidence is in `jump-soak-material-binding-before.json` and `jump-soak-camera-gap-final.json`. The smoke image is `camera-gap-live-debug.png`. All three files are under `.build-tools/playground-starter-preview/`.
