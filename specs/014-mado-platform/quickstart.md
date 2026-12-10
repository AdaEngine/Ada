# Migration verification

1. Run `swift test --filter MadoPlatformTests` and then `swift test --parallel` with the task's isolated scratch path. Capture the selected suite and its result.
2. On Windows and Linux, build Studio with `python ada_tool.py build studio`. Run the resulting native distribution and a standalone Ada app. Open two windows, resize and restore, move between monitors, interact with text and mouse capture, then close each window. On Linux repeat under X11 and native Wayland. On Windows exercise Studio's title bar and file drop.
3. Build and install the Android app through the existing Android workflow. Capture logcat and a rendered frame before and after rotation and backgrounding. Confirm touch, software keyboard and Back on the resumed surface.
4. Build and serve the WASM bundle with `python ada_tool.py build wasm --output dist/web` and the WASM serve command. Exercise Web Player and Studio's real host with a resized canvas, IME/text entry, pointer lock, dropped files and remount.
5. Exercise a headless target, an Apple build, and the documentation build using the repository's existing profiles. Attach runtime logs and screenshots to the review evidence. Record any unavailable runner explicitly.
