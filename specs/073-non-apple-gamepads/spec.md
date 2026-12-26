# Cross-platform gamepad input

**Branch** `codex/non-apple-gamepads`

**Created** 2026-12-26

**Status** Draft for approval

## User Scenarios & Testing

### Play with a gamepad on any supported target (P1)

A player can use a supported USB or Bluetooth gamepad in an AdaEngine game on Windows, Linux, Android, or in a browser. A game developer can ship the same gamepad bindings and game logic across these targets.

1. With a gamepad already paired, start the game. Use the south face button, D-pad, both sticks, and both triggers. The game recognizes each supported control. The same stick direction moves the player the same way on every target.
2. Start the game without a gamepad, then connect one during play. The game lists it and responds to it. In a browser that requires gamepad activation, focus the page and press a controller button first.
3. Start with no accessible gamepad. Verify that keyboard, mouse, and touch controls still work where supported.

### Play with two gamepads and reconnect during play (P2)

1. With two supported gamepads connected, use the same control on each in turn. The game can tell which device sent the input, and the other player's state stays independent.
2. Unplug one gamepad while holding a button and moving a stick. Its actions stop and the other gamepad keeps working. Reconnect it and confirm the game receives another connection and can use it again.

### Resume play after input is suspended (P2)

In a game or playtest that suspends gameplay input, hold a stick or button during suspension, then release it before resuming. Verify the input stays neutral. Repeat with the control held through resume. Verify that the current value is available when gameplay input returns and releases correctly.

### Edge Cases

- A single gamepad press must not also trigger the corresponding keyboard action. Repeated reports for a held button must not produce repeated press edges.
- Missing controls remain neutral. An unsupported layout, denied browser access, or denied access to some Linux devices allows the game to start and accessible controllers to keep working.
- Ending a game session releases its monitoring and discards stale state. A subsequent session can discover devices again.

## Requirements

### Functional Requirements

- **FR-001** Normal game startup must expose supported controller input on Windows, Linux, Android, and browser exports. Games can query connected devices and use existing portable bindings without platform setup in game code.
- **FR-002** Expose positional face buttons, D-pad, shoulders, stick clicks, start/select, stick axes, and digital and analog trigger values where the device reports them. The face button positions for `a`, `b`, `x`, and `y` are south, east, west, and north. Stick values use the range −1 to 1 with positive X to the right and positive Y up. Analog trigger values use the range 0 to 1. Supported trigger inputs also supply a digital press and release. A single physical press must produce a single action edge even where the platform reports it in multiple ways.
- **FR-003** Each connected controller has a distinct identity that stays stable while connected. Its connection is visible before its first control update. Disconnecting clears that device's state, releases actions it alone was holding, and allows reconnection without restarting the game. An ID is scoped to the running session and may be reused after disconnect.
- **FR-004** Monitoring respects the existing gameplay input gate, discards stale control input during suspension, and reconciles with current input when it resumes. Keyboard, mouse, touch, and platform navigation retain their current behavior.
- **FR-005** Preserve existing Apple backend behavior and public gamepad and action signatures. This improvement covers standard gamepad input. Vibration on the new targets, profiles for custom hardware, and console exports are outside its scope.

### Key Entities

- **Connected gamepad** identifies a device within a game session and carries its available name and type.
- **Control state** consists of the pressed buttons and normalized axis values for one connected device.
- **Input action** is an existing gameplay binding that can read gamepad controls alongside other input devices.

## Success Criteria

- **SC-001** On each target, a running sample game detects a supported device at startup or during play. Game code can read all of the device's supported standard controls through its existing bindings and device interfaces. Changed controls are available on the game update that processes the platform sample.
- **SC-002** On each target, two supported gamepads report separate state. The first update processing a disconnect releases stale actions for the removed device. Reconnection restores input and leaves the other controller's held actions intact.
- **SC-003** On each target, verify a held-through-resume and a released-during-suspension control. A session without an accessible pad still accepts its existing non-gamepad controls.
- **SC-004** Applicable Apple gamepad and shared action regression checks pass. The existing gamepad tutorial can be followed and its sample built using the same gamepad bindings.

## Assumptions

- Windows coverage starts with XInput-compatible pads, with up to four controllers. Native Linux coverage uses gamepads exposed through evdev with accessible devices and a Linux gamepad mapping. Android coverage uses hardware controllers Android identifies as gamepad or joystick devices. Browser coverage uses devices for which the browser reports a standard mapping and permits gamepad access.
- USB and Bluetooth depend on the host's pairing, driver, and controller compatibility. Browser exports use the browser input path regardless of the host operating system.

## AdaEngine Design

### Ownership and tradeoffs

- AdaInput owns portable gamepad state, action evaluation, and lifecycle integration. Platform adapters feed the existing connection, button, and axis path. Shared normalization and state transitions belong at the backend boundary. Match the Apple stick direction at that boundary and correct the existing axis documentation.
- Use Windows XInput and Linux evdev, which are supplied by their platforms and avoid new runtime packages. GameInput and cross-platform input libraries could expand device coverage and would add integration or packaging work. Linux discovery must be bounded and device reads must be nonblocking. Respect permission failures and filter out devices without gamepad capabilities before reading their input events.
- Android input must coexist with the current Mado NativeActivity queue and existing export startup paths. Maintain a single owner of the input queue. Preserve touchscreen, keyboard, and Back behavior and handle device removal and activity suspension. Normalize trigger aliases and D-pad key and hat reports to a single logical state.
- The browser adapter covers both browser app entry paths and uses the standard browser mapping. Sparse device lists and denied or unavailable access are expected states. Browser policy and player activation govern when devices become visible.
- Integrate with the normal input update without adding a permanent background polling loop. Ensure preconnected devices are first reported after the input consumer is ready. Preserve the existing Apple manager.

### User documentation and verification

Update the **Gamepad Input** tutorial in `Sources/AdaEngine/AdaEngine.docc/Tutorials/AdaEngine/tutorials/GamepadInput.tutorial`. Keep it linked from the AdaEngine tutorial table of contents in `Sources/AdaEngine/AdaEngine.docc/Tutorials/AdaEngine/AdaEngine.tutorial`. Document device setup, controls, supported layouts, Linux permissions, and browser activation and access. Update the hardware gamepad section of `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/AndroidApps.md`, already linked from the AdaEngine Topics page.

Use the tutorial's player-movement example to verify that the same bindings work on the four targets. Validate DocC links and build the documentation and tutorial example. Run targeted Swift Testing coverage for mappings, action edges, reconnect, multiple devices, and input suspension. Exercise the native Windows and Linux apps, an Android export on an emulator or device with controller input, and a served WASM export in a browser. Use physical devices or platform-supported virtual input and record any unavailable runtime evidence.

### Platform references

- [Microsoft XInput overview](https://learn.microsoft.com/windows/win32/xinput/getting-started-with-xinput)
- [Linux gamepad specification](https://docs.kernel.org/input/gamepad.html)
- [Android controller input](https://developer.android.com/games/sdk/game-controller/controller-input)
- [Browser Gamepad API](https://developer.mozilla.org/en-US/docs/Web/API/Gamepad_API/Using_the_Gamepad_API)
- [Apple Game Controller directional input](https://developer.apple.com/documentation/gamecontroller/gccontrollerdirectionpad)
