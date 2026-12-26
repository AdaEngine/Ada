# Build an OpenXR game for Android and Windows

Run the same small throwing game on a headset or on a Windows PC. The experimental OpenXR host uses SAGA Vulkan and drives its own frame loop. It needs a headset runtime with primary stereo, opaque composition, Vulkan enable2, and transferable sRGB RGBA8 or BGRA8 images. The default engine build has no OpenXR dependency.

For a browser build of the same room and Spatial AdaUI panel, see <doc:WebXRRoom>.

## Prepare a development build

Use a matching SAGA checkout containing the external Vulkan creation provider. Set `ADAENGINE_SAGA_PACKAGE_PATH` to that directory. The standard SAGA revision currently lacks this interface. The commands below run from the AdaEngine root. Keep the two source trees beside each other.

The SDK helper retrieves Khronos OpenXR 1.1.65 release archives, verifies SHA-256 and extracts only the required headers, loader and license. To work offline, place the named archive in `.build-tools/sdk/` and omit `--download`.

## Play on Windows

Install the native Swift and MSVC tools described in <doc:EngineTooling> and the Vulkan SDK. Start an x64 developer PowerShell session with `VULKAN_SDK` pointing to the SDK root. Connect the headset to SteamVR using your existing headset connection. Check that SteamVR is the active OpenXR runtime. The application leaves that selection unchanged.

```powershell
$env:ADAENGINE_SAGA_PACKAGE_PATH = (Resolve-Path ../SAGA).Path
$env:ADAENGINE_OPENXR = "1"
python Tools/OpenXR/sdk.py windows --download
swift build --product OpenXRRoom
$bin = swift build --show-bin-path
python Tools/OpenXR/sdk.py windows --stage $bin
& "$bin/OpenXRRoom.exe"
```

The game runs locally on the PC. Keep the engine resource bundles beside the executable and the Swift runtime on PATH. The PC runtime handles headset transport. The standalone APK is unnecessary for this mode.

## Use Ada Studio

See <doc:StudioAndroid> for installing a ready APK or building an AdaScript scene or Swift game. Start with `Tools/OpenXR/StudioExample` for the Swift entry. A Studio distribution needs a compatible SAGA checkout in its build SDK or in Build & Export settings. To stage the Android loader, run `python Tools/OpenXR/sdk.py android --download` in the engine checkout before packaging Studio. The Android builder checks the archived SDK digest before extraction.

The Android builder accepts `--no-hand-tracking`, `--no-hand-grab` and `--no-haptics` with `--openxr`. A controller-only build omits hand requests and trackers. These settings apply at build time.

## Play directly on the headset

Prepare the SDK, NDK, Swift Android toolchain and debug device as described in <doc:AndroidApps>. Use an ARM64 Quest 3 or a PICO 4 with PICO OS 5.9.0 or later. Run inside the Android build environment.

```sh
export ADAENGINE_SAGA_PACKAGE_PATH="$(realpath ../SAGA)"
python3 Tools/OpenXR/sdk.py android --download
python3 Tools/Android/android.py build --package . --product OpenXRRoom \
  --application-id org.adaengine.openxr.room.quest --openxr quest --label "Ada OpenXR Room" --output .build-android/quest
adb install -r .build-android/quest/OpenXRRoom-debug.apk
```

For PICO 4 replace the three occurrences of `quest` in the build command with `pico` and install the APK from the corresponding output directory. Launch from the headset library with the PC disconnected. The two profiles share the native game and use different launcher metadata. These builds are signed for development.

## Try the room

Look for three colored cubes on a shelf in front of you. Lean sideways to see their depth. Place a controller on a cube and squeeze the grip. A short pulse confirms the grab when vibration is available. Swing and release to throw toward the striped target. Press X or A to reset loose cubes. The small markers show stick and trigger input. Try opening the system menu while holding a cube. After returning, release the grip and press again.

## Play with tracked hands

Enable hand tracking and automatic switching in the headset settings if available. Allow hand access when the system requests it. Launch **Ada OpenXR Room** and set the controllers aside. Hold both open hands where the headset can see them. Look for cyan and orange joint markers with light thumb and index fingertips. Each side can switch independently if the runtime exposes both sources.

1. Move the thumb and index finger near a cube, pinch and lift. Separate them to let go. To use the whole hand, close a fist around the cube and open it to release. Move the palm through release to throw.
2. To reset loose cubes, extend your index finger and curl the other fingers. Aim at the small panel of three colors to the right of the target. When it enlarges, pinch with a free hand. A direct pinch near the panel also works.
3. Hide a hand or open the system menu while holding a cube. The grip cancels. Show an open hand before grabbing again. Pick up a controller and move it or press a button to return to controller input. Vibration is reserved for controllers.

Hand tracking requires the runtime to supply [OpenXR hand joints](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_hand_tracking.html). The Quest profile requests optional hand tracking. The PICO profile declares hand tracking separately. A PC connection may provide only controller poses. With no valid hand data the room continues to support controllers. If markers are missing, check permission, lighting, headset settings and whether the active runtime supports hand joints. Restart after changing permissions if necessary.

## Put a button in the room

OpenXRRoom places **Reset cubes** just left of centre. Aim either controller at the button, press the trigger and release over the button. With tracked hands, bring your fingertips to the panel, pinch and release. Moving away before release cancels the click. Squeeze still picks up cubes. The other hand stays available while a button is held.

Set the host’s spatial view before calling `run`. Positions and sizes are in metres, with positive Z forward and positive Y up. The button layout uses AdaUI points.

```swift
let host = OpenXRHost()
host.spatialView = SpatialView { _ in
} attachments: {
    Attachment(id: "ready") {
        Button("Ready") { print("Ready") }
            .frame(width: 156, height: 56)
    }
    .frame(width: 0.18, height: 0.08)
    .position(x: 0, y: 1.4, z: 0.6)
    .billboard(.camera)
}
try await host.run()
```

For seated or standing play, attach the panel to an entity with `.parent(anchor)` and position that entity from the first head pose, as in OpenXRRoom. Both eyes see the same layout. A moving viewer changes the projection without creating another button.

In Studio select **World Space** on the UI Component, assign the view and bind its actions. See <doc:StudioUIScenes> for scene authoring. The host mounts scene panels alongside Swift attachments. Keep depth testing on to let opaque objects hide the panel. Disabling interaction makes it display-only. After focus or tracking loss release the trigger or open the hand before trying again.

## Use the host in your game

Add the optional `AdaOpenXR` product alongside AdaEngine and enable the same build environment. Create the host on the main actor before any regular window or render plugin initializes. The following code runs inside an asynchronous throwing main-actor function.

```swift
import AdaEngine
import AdaOpenXR

let host = OpenXRHost()
try await host.run { world in
    world.spawn {
        DirectionalLightComponent(intensity: 3, castShadows: false)
        Transform()
    }
} update: { world, input in
    if input.right.primary == true {
        // Use the current pose in game coordinates, in meters.
        _ = input.right.aim
    }
    if let hand = input.leftInteractor.hand, let tip = hand[.indexTip] {
        _ = tip.pose.origin
        _ = hand.isPointing
        _ = hand.pinchStrength
    }
}
```

Use the complete example in `Sources/OpenXRRoom/OpenXRRoom.swift` for the Android entry point, scene setup, grip selection, release velocity and feedback. The host supplies two eye cameras and updates the world once per focused frame. Keep the default eye camera settings for this preview. Set `host.origin` to a rigid transform to place tracking space in the game world. Missing controls and untracked poses return nil. Treat a reset as a break in motion history. Use the head pose to place reachable objects when there is no floor reference.

Read `leftInteractor` and `rightInteractor` for the selected source, active grab, grip pose and release velocity. Each hand has 26 optional joint slots. Invalid samples are nil. Use `SpatialTrackingFrame` for palm poses and `SpatialInput` for direct grabs. Use `host.onInputLost` to hide your markers while simulation is paused. Avoid saving hand samples.

## Diagnose startup and performance

Read the Windows console or run `adb logcat -s AdaEngine AndroidRuntime`. For a loader error, stage the verified loader again. If headset discovery fails, check runtime selection and the PC connection or the installed headset profile. For Vulkan errors, verify the graphics driver and runtime support. After a lost session, reconnect and restart. The game exits if immersive startup fails.

Sequential eye rendering and two GPU transfers add cost. Measure the release build with the headset runtime's frame statistics. Do not count synthetic frames. Quest 3 is the primary validation target, with PICO 4 as a secondary compatibility check. Physical hand tracking, controller behavior, visual alignment and performance remain unverified. Optical glasses, a spectator window and store submission are outside this preview.
