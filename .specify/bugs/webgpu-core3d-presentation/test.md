# Core3D browser observations

- **Date** 2026-12-26
- **Setup** Windows, headless Chrome 159, NVIDIA Lovelace hardware adapter, Swift 6.3.2 release build for wasm32-unknown-wasip1
- **Sample** [Zerg Rush](https://github.com/AdaEngine/AdaExamples/tree/codex/zerg-rush/Samples/ZergRush)

## Before the fixes

The first failing frame ended at `Main3D.Particles` with `Shader module not found` for `particles_3d.wesl.PARTICLE_INDIRECT`. The app loaded the 151,836-triangle foundry. No call to `getCurrentTexture()` occurred during the first 100 seconds.

After adding the four missing files, the simulation logged `READY frames=12 audio=true` at 7.70 seconds and entered combat at 8.96 seconds. At 13.87 seconds a screenshot still showed the title menu, although the player had already fired and switched weapons.

## After bounding the queue

In the same 1152 × 648 browser viewport, the title screenshot showed the menu. The next screenshot showed the first wave, a moving Hound and the machine gun. The burst and weapon switch appeared on their corresponding frames. The browser reported 237 completed canvas copies at the first combat screenshot and 380 at the burst screenshot, 2.41 seconds later. The same interval contained 2,434 command submissions. Neither counter measures physical monitor scanout.

An embedded run at 1132 × 637 also accepted a click on the first menu row, locked the pointer, released it on pause, resumed, resized to 1366 × 900 in fullscreen and returned to the original size. The full-resolution setting, stronger motion blur and second music track were selected through the menu in a separate browser session.

## Limits

These observations cover the browser launch and controls of this game. The updated golden-frame script, engine suites, Editor, other browsers, mobile devices and immersive WebXR sessions were not run as part of this verification.
