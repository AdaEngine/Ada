# Gamepad Compatibility

Use the same gamepad bindings in native AdaEngine games and browser exports.

## Connect a controller

Connect a USB gamepad or pair a Bluetooth gamepad in your device settings. Start the game or connect the pad during play. The game receives input as soon as the platform makes the controller available.

| Target | Supported controller input |
| --- | --- |
| Windows | Up to four XInput-compatible controllers. |
| Linux | Gamepads exposed through the Linux input system. Your user session needs read access to the relevant `/dev/input/event*` device. If a pad is missing, check its driver and your desktop's device permissions. |
| Android | Gamepads Android recognizes as gamepad or joystick devices. Some controllers need to switch to their Android mode. |
| Browser | Controllers reported with the standard mapping by the browser. Focus the game page and press a controller button if the pad is missing. In an embedded game, the page must allow the gamepad permission. |

Compatibility also depends on the controller, OS and browser. Desktop and browser games sample the pad once per input frame, so a press and release between samples may go unseen. Vibration on these targets currently has no effect.

## Bind a gamepad button

Add a gamepad binding alongside your existing bindings. This example lets players jump with Space or the bottom face button.

```swift
InputAction(name: "Jump", bindings: [.key(.space), .gamepadButton(.a)])
```

Check `input.isActionJustPressed("Jump")` in your update system. For local multiplayer, read `input.getConnectedGamepads()` and assign each player a connected device ID. IDs stay stable while connected. Allow players to choose a new controller after disconnecting.

The face buttons `.a`, `.b`, `.x`, and `.y` refer to positions on the pad, regardless of the labels printed on it. The left and right sticks report values from −1 to 1. Right and up are positive. Analog triggers report values from 0 to 1.

Follow the [Gamepad Input tutorial](https://docs.adaengine.org/tutorials/adaengine/gamepadinput/) to move a player with the left stick. For APK setup, see <doc:AndroidApps>.
