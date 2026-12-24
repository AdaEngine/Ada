# WASI player verification

- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Checks Performed

The Swift 6.3.2 release export failed on the unavailable atomic write before the change. The same export with the WASI branch compiled AdaRender and linked AdaWebPlayer.wasm (94,318,526 bytes). The local replay command from Git Bash is `wsl.exe -d Ubuntu --exec bash .build-tools/build-playground-wasm.sh`. The untracked helper synchronizes sources to a private WSL cache and runs script/export_studio_web.py with the existing UI distribution.

The fixed Player QA harness in Chrome loaded keyboard-movement in Play mode, accepted ArrowRight input and captured a 1024 × 327 frame. The image is .build-tools/playground-web-smoke.png. The dev launcher reported Player present for `npm run dev -- --player ../../.build-tools/playground-web/player --check`. The existing player and default profile were preserved.

This validates the original WASI compile failure and a browser smoke test. It does not exercise native disk cache or GPU behavior.
