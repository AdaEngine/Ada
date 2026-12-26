---
description: AdaEngine implementation tasks tied to behavioral evidence
---

# Tasks for cross-platform gamepad input

## Setup

- [x] T001 Record the approval and confirm target platforms and package paths.

## Portable input and lifecycle

- [x] T002 [US1] Write parser-path Swift Testing cases in `Tests/AdaInputTests/PlatformGamepadInputTests.swift` and `PlatformGamepadSamplingTests.swift` for preconnected input, mapping and action edges. Record Red using the isolated Windows test build.
- [x] T003 [US2] Test two independent pads, disconnect while held, and reconnect with the same ID in the same suite.
- [x] T004 [US3] Test clearing controls and resampling the current input after suspension.
- [x] T005 [US1] Add per-session sampling and event generation in `Sources/AdaInput/PlatformGamepadInput.swift`, `InputPlugin.swift`, and `InputManager.swift`. Align axis documentation in `GamepadAxes.swift`.

## Runtime adapters

- [x] T006 [US1] Wire the platform module in `Package.swift` and implement XInput and evdev in `Sources/CGamepad/include/CGamepad.h`, `WindowsGamepad.c`, `LinuxGamepad.c` and `Sources/AdaInput/NativeGamepadSource.swift`.
- [x] T007 [US1] Connect Android controller discovery and input in `Sources/CAndroid/include/CAndroid.h`, `Android.c`, `AndroidGamepad.c`, and the Android branch of `NativeGamepadSource.swift`.
- [x] T008 [US1] Sample the browser standard mapping in `Sources/AdaInput/BrowserGamepadSource.swift`.
- [ ] T009 Run Green and Refactor, then the owning input suites and platform smoke tests.

## Delivery and review

- [ ] T010 Update the Gamepad Input tutorial and its movement samples, the Android Apps guide, the Gamepad Compatibility article, and the DocC navigation and guide inventory. Verify the player movement example and documentation.
- [ ] T011 Run convergence and review-stage validation. Record actual runtime results and blockers for each target.
- [ ] T012 Obtain an independent review against the final source and attempt the Done check.

## Convergence

- [ ] T013 Complete Windows hardware checks. The Windows build passed 19 tests. The Ada runner recorded Red, Green and Refactor by rerunning the test bundles compiled from ebb6bc12b and the current source, with the same regression test and no SwiftPM lock-file changes.
- [x] T014 Build the Android tutorial APK with target SDK 36 and cold-launch it on the Android 35 x86_64 emulator. AdaInput discovered two virtual controllers and reported both edges of a short A tap, left-stick and analog trigger values, disconnection, and reconnection. The second controller remained responsive during disconnection. Before and after frames show the tutorial sprite moving when the stick is held. Physical USB and Bluetooth controllers were unavailable.
- [ ] T015 Export and exercise the final browser build using the WASI reactor ABI. The AdaInput WASM target built before the final refinements. The browser fixture stopped at the reactor ABI check, and the WSL disk error blocked rebuilding the fixture and target.
- [ ] T016 Finish the native Linux app and Apple checks. The Linux backend's real evdev smoke passed with two temporary uinput devices, axes, button mapping, disconnect, and reconnect. Hardware and Apple runtime evidence remain pending.
- [ ] T017 Verify the complete DocC archive and finish independent approval. Guide inventory, tutorial reference and focused SwiftLint passed. The Windows archive with the actual symbol graph failed when writing invalid output filenames. Final independent source review found no blocking code findings and withheld formal approval pending validation.
