# Playtest Validation

1. Build staged desktop Studio with `python ada_tool.py build studio --debug` and use the owning platform launcher for the fully staged build. Start the bundled `side-scroller-3d` example via Scene Play, then via local Window Play. On Windows check that the Inspector is still in the parent Studio.
2. Toggle Stats, expand Memory and Animation, resize the game, dismiss the panel with Escape, and reopen it. Check warmup, sample cadence, paused values, unsupported measurements, and a fresh run. Compare scene and renderer rows against a small fixture with known draw and entity counts.
3. Pause, step once, resume and compare movement at 0.5× and 2×. Hold a movement button and switch to 2D or 3D. Verify the input releases and cannot affect the game until Input mode. Verify mute and gain restoration with a known sound.
4. Pick an occluded 3D object and its visible foreground neighbor. With a 2D fixture, pick the top overlapping sprite. Test an empty click, a spawned entity, deletion, and scene replacement. Toggle the eye and confirm the Studio Inspector keeps the same selection.
5. In Window Play choose a preset, a custom value, and supported window presentations. Verify game-area feedback, rejected custom input, and return to the last windowed geometry.
6. Exercise the rendered toolbar in English and Russian at normal and narrow sizes. Check keyboard focus, pressed and persistent states, disabled Step, Stats and menu dismissal, click isolation, and the localized overflow.
7. Verify offline content with `python Editor/scripts/update-offline-documentation.py --check` and `python scripts/check-docc-guides.py`. Run the repository's localization check and build the DocC guide.
