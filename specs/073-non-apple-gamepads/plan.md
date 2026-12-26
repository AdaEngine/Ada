# Implementation plan for cross-platform gamepad input

Branch `codex/non-apple-gamepads` · [Approved specification](spec.md)

## Summary

Sample the OS gamepad state at the beginning of AdaInput's normal input frame and queue normalized events with the existing input events. Keep Apple's GameController manager and startup stream on its existing path.

## Technical context and ownership

- The Swift 6.2 AdaInput resource owns a MainActor monitor per game session. The monitor publishes connection changes before the first controls, compares samples, and discards delivered control state when gameplay input is gated. The engine's existing parser remains the source of gamepad and action state.
- A small CGamepad module provides Windows XInput and Linux evdev sampling. Windows uses the four documented slots. Linux scans a bounded interval and reads available capabilities with nonblocking descriptors. Detect vanished or replaced device nodes, read initial state, and close descriptors when the monitor stops.
- Android keeps its existing NativeActivity input queue owner. The Android linker redirects the existing queue read through a CAndroid wrapper that handles recognized gamepad events and forwards other events to the caller. JNI device discovery uses Android InputDevice. The main looper updates state and the Swift monitor samples it. Clear input state on focus loss and activity pause.
- On WASI, use JavaScriptKit to call the browser's Gamepad API, including when a browser denies the call. Read only standard-mapped slots and use the shared input frame for both browser app entry points.
- Backend normalization converts stick and trigger input to the approved ranges. Keep each session's device state separate and leave unsupported controls neutral.

## Constitution check

The approved specification covers the supported runtimes, lifecycle, user documentation, and acceptance criteria. The changes fit the owning input and platform packages. Controller access remains conditional on runtime permissions and device capabilities. Tests use Swift Testing through the normal input parser. The feature adds no external libraries.

## Source and test boundaries

- `Package.swift`
- `Sources/AdaInput/InputPlugin.swift`, `InputManager.swift`, `GamepadAxes.swift`, `PlatformGamepadInput.swift`, `NativeGamepadSource.swift`, and `BrowserGamepadSource.swift`
- `Sources/CGamepad/include/CGamepad.h`, `Sources/CGamepad/WindowsGamepad.c`, and `Sources/CGamepad/LinuxGamepad.c`
- `Sources/CAndroid/include/CAndroid.h`, `Sources/CAndroid/Android.c`, and `Sources/CAndroid/AndroidGamepad.c`
- `Tests/AdaInputTests/PlatformGamepadInputTests.swift`

## AdaEngine validation

- Register each path and check the plan with the scoped runner. Use a task-local SwiftPM scratch path. Capture behavioral Red, Green and Refactor for the parser and the state it exposes to games. On Windows, build the test product directly before running filtered tests with `swift test --skip-build --no-parallel`. Run the AdaInput suites and the scoped review profile.
- Exercise the normally launched Windows and Linux applications, an Android APK, and a served WASM export with a compatible controller. Check preconnected startup, hotplug, two devices, controller action state during suspension, both sticks and triggers, and unavailable gamepads. Save runtime evidence or record the unavailable environment per target.
- Update the existing Gamepad Input tutorial and Android Apps article. Add a linked Gamepad Compatibility article in the AdaEngine DocC guides so the platform requirements are also discoverable in the main Topics page. The contribution runner accepts Markdown articles and will check the compatibility and Android guides alongside a separate check of the tutorial reference.
- Build DocC and the existing player movement example where the toolchain permits. Confirm tutorial code and published control directions agree. Review the current code, documentation and evidence independently after convergence.
