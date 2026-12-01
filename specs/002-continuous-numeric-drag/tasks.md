# Tasks — Continuous Desktop Numeric Drag

## Shared mouse gesture

- [x] T001 [US1] Reproduce fixed-location movement, button release, competing capture, and loss in Tests/AdaUITests/TextFieldAdjustmentTests.swift.
- [x] T002 [US1] Acquire acknowledged capture in Sources/AdaUI/CoreUI/UIWindowManager.swift and use relative input from Sources/AdaUI/DSL/Nodes/TextFieldAdjustmentViewNode.swift. Preserve captured samples in Sources/AdaUI/CoreUI/UIWindow+InputEvents.swift.
- [x] T003 [US1] Implement native X11 relative capture and cursor restoration in Sources/AdaPlatform/Linux/LinuxWindowManager.swift and Sources/AdaPlatform/Linux/LinuxInput.swift.
- [ ] T004 [US1] Verify Windows, macOS, and Linux native behavior against quickstart.md and run the focused Swift and contributor checks.

## Delivery

- [x] T005 Update Documentation/Designs/studio-numeric-fields.md, Editor/Documentation/NumericFields.md, and the generated offline catalog. Verify guide discovery and the example.
- [ ] T006 Run independent review and record the evidence and any platform limitations.

## Validation notes

- The Windows build passed 13 focused tests for the numeric field, window input routing, and pointer capture. The initial focused test run reproduced the missing relative motion and the incorrect commit on deactivation.
- An independent Xorg smoke sent 1440 pixels of movement in each direction on a 640-pixel display during one press. It received button release and restored the pointer from the same capture. It also checked that a removed XInput device ID is harmless.
- The offline catalog verified all 52 guides. No issues remain in the independent code review. Full rendered checks on the final Windows editor, macOS, and XWayland are pending. The contributor check still reports existing lint and secret-scanner findings. The Studio frame rate has not been measured in the final build.
