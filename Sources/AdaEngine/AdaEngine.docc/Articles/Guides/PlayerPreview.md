# Playtest on another device with Ada Mirror

Ada Mirror receives an AdaScript project from Ada Studio and runs the game on
the target device. Test touch on iPhone, iPad and Android, play with a Siri Remote
on Apple TV, or preview a spatial scene on Apple Vision Pro. The companion installs
alongside Ada Studio Mobile on supported devices. Older versions of Studio call this destination AdaPlayer.

Use a **trusted local network**. The project and logs travel over an unencrypted
connection. Keep the port private and enter the code only on your computer.

## Install the companion

On Android, use the development APK built for your device. For a source build
follow the SDK and portable package prerequisites in <doc:StudioAndroidMobile>.
From the engine root on Linux, WSL or macOS run

```sh
python3 Editor/Platforms/Android/studio.py build --product AdaMirror --abi arm64-v8a
adb install --no-incremental -r .build-android-mirror/apk/AdaMirror-debug.apk
```

Use `--abi x86_64` for an Intel emulator or `--abi all` for both architectures.
On Windows run ADB from the host with the path to the built APK. Selecting the
ordinary Android destination in Studio builds your game directly. Choose
**Ada Mirror** to use an installed companion.

On iPhone or iPad, run `xcodegen generate` in `Editor/` and install the
`AdaPlayer-iOS` scheme with an Apple development profile. The scheme and
`org.adaengine.player` identifier remain unchanged.

For **Apple TV** (tvOS 18 or later), choose `AdaMirror-tvOS`. For **Apple Vision Pro**
(visionOS 26 or later), choose `AdaMirror-visionOS`. Pair the device with Xcode, choose
it as the run destination, and install with an Apple development profile. On Apple TV,
open **Settings → Remotes and Devices → Remote App and Devices** to make it visible
for pairing. Open Ada Mirror after installation. On Vision Pro, allow local network access.

## Run a game

1. Connect the computer and device to the same local network. Open Ada Mirror, allow
   local network access when prompted and keep the app in the foreground.
2. In Ada Studio on Windows or macOS open an AdaScript project. Choose
   **Ada Mirror** beside **Run**, then press **Run**.
3. Type the six digits on the computer and choose **Connect and Run** for your
   device. If the device is missing, enter its local address and port in
   **Direct address** and choose **Connect to address**.
4. Try a scene with a button that changes a label and writes a message. Activate
   the button on a touch device and check the new label and Studio's **Output**.
   Change the label in the project, save and press **Run** again to replace
   the current game with the new version.
5. Press **Stop** to return to the connected screen. Press **Run** to play again
   without a code. **Disconnect**, closing Studio or leaving the companion
   ends the session.

## Play with Siri Remote

The clickpad selects actions in the Mirror screens. During gameplay, its directions send
gamepad D-pad buttons, the center sends **A**, and Play/Pause sends **X** on profiles that
expose it. Press **Back** (or **Menu** on an older remote) to pause and open the Mirror
menu. **Resume** continues the current game. **Stop game** leaves the editor paired.
An extended gamepad keeps its regular button and stick mappings.

In **Project Settings → Input Bindings**, bind `MoveLeft`, `MoveRight`, `MoveUp`
and `MoveDown` to the four D-pad buttons. Bind `Activate` to the gamepad A button.
In an AdaScript system, read the input resource and use the same action names. For
example, add this logic to a scene that starts the system, run it on the TV,
and press the center once. Look for one `Activated` line in Studio's **Output**.

```adascript
@system(scheduler: "update", id: "mirror.input")
class MirrorInput {
    @res var input: Input;

    func update(context) {
        if (input.isActionJustPressed("Activate")) {
            System.print("Activated");
        }
    }
}
```

Use `isActionPressed` for sustained movement while the player holds a direction.
For games that require touch or additional buttons, add equivalent controls to the project.

## Play in Immersive Space

Start with a portable AdaScript project containing a 3D startup scene. Place two visible
objects at different depths and, for pinch interaction, give an authored AdaUI panel
its world-space placement and an action. Run from Studio and select **Enter Immersive Space**
on the headset. Move your head to see the relative motion of the objects. Look at the panel
and pinch its action to test the scene response and Studio output. Direct hand tracking
uses the system permission. System indirect pinch can work without that permission.

While a space is open, a compatible Run replaces the game in that space. Select
**Exit Immersive Space** in the Mirror window, or use the system controls, to return to
windowed play. Switching presentations starts a fresh game world from the current snapshot
and keeps Studio paired. Ordinary 2D games and native AdaScript entry views
written as `struct Name: View` use the window. Immersive mode renders both
eye views on the headset, so measure performance there. See <doc:VisionOSImmersive> for
spatial scene conventions and immersion behavior.

## Restore a connection

**Refresh code** invalidates the previous code. If a pairing attempt times
out, use the current code. Check the local network and choose **Try again** if the device
is offline. On Vision Pro, check the app’s Local Network permission in Settings. If the game fails to load, read the error in Studio's **Output**,
correct the project and run it again.

For emulator testing, use `adb forward tcp:51881 tcp:DEVICE_PORT` with the
port shown by Mirror. Connect to `127.0.0.1:51881` and enter the code. Remove
the mapping with `adb forward --remove tcp:51881` when finished.

For desktop diagnostics the shared executable also accepts `--ada-player`.
Windows Studio and Mirror use WinSock and Windows DNS-SD discovery.

## Limits

- DNS-SD (`_adaplayer._tcp`) discovers devices on the local network.
- TCP carries versioned length-prefixed JSON. Pairing is required before deploy
  or stop, has a 15-second deadline, and permits one editor at a time.
- Every deployment contains the metadata, resolved AdaScript sources, assets,
  declared resource folders and startup scene. Git history, build caches and
  the editor's local configuration are not copied. Imported scripts are bundled
  as numbered source files; device source paths therefore differ from originals.
- Maximum payload: 64 MB of files, 4096 files, 96 MB encoded message. Paths,
  filesystem aliases and file/directory conflicts are checked before installation.
- Native Swift sources/custom native runtime layouts require a separately built
  app. No Swift compiler runs on the device.
- No incremental transfer, breakpoints, remote inspector or live property editing.
- Logs are bounded; overflow is reported. Connection loss stops the game.

## Focused validation

`swift test --package-path PlayerConnect --scratch-path /tmp/ada-player-connect-build`
tests real loopback pairing, deploy/redeploy, log return, stop, disconnect,
unauthorized commands and installation validation. `EditorPlayerProjectTests`
in the editor package additionally covers packaging and loading through the real
AdaScript project builder. These tests do not replace a physical-device playtest.
