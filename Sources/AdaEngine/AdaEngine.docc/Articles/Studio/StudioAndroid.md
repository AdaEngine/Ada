# Android export and run

Android builds are available in **standalone Ada Studio on macOS and Windows**. Projects run
as native Swift applications using SAGA Vulkan, with Android
NativeActivity and Swift Concurrency. Android API 29 or newer is required.

## Setup

On Windows, install the native Android SDK with platform-tools and emulator
(Android Studio provides these), enable WSL with Ubuntu, then run
`./script/setup_windows_build_tools.ps1 -AndroidOnly` from the engine root.
The worker prepares Linux Swift 6.4, the matching Android Swift SDK, NDK r28c,
and JDK 17 for ARM64 and x86_64. Existing Android SDK licenses
are copied from the Windows SDK. The Windows SDK setting selects native
adb/emulator; compilation uses the managed Linux tools. APKs are written back
to the project's export folder. Use an emulator with Vulkan support.

For an API 35 x86_64 image installed through Android Studio,
`./script/create_windows_android_emulator.ps1` creates the optional
`AdaStudio_API35` AVD without changing existing AVDs.

Open **Settings → Build & Export → Android** and configure:

- Android SDK (including `platform-tools`, platform 36, build-tools 36.0.0 and `emulator`).
- Android NDK 27 or newer; the validated development setup uses r28c.
- JDK home (Android Studio's bundled JDK is detected automatically), and optionally a Gradle executable for external tooling.
- Android build-tools version, if different from the default 36.0.0.
- Swift 6.4 executable and the matching official Swift SDK for Android.
- Optional path to a local SAGA checkout. An empty field selects the published revision through SwiftPM.

Use **Browse…** to choose paths, then **Save Build Settings**. Settings apply to this
computer across all projects. The built-in APK exporter uses Android tools directly
and does not require Gradle. The neighboring platform pages configure Web and native
host tools and identify export paths that Studio does not yet provide.

Swift and the Android SDK/NDK stay external to the Studio build SDK. See
[engine Android setup](doc:AndroidApps) for installing those tools.

Create an AVD in Android Studio to use an emulator. For a physical device, enable
USB debugging, connect it, and authorize the computer on the device.

## Install an existing APK

Open a project in standalone Studio. Connect the headset or phone and authorize USB debugging. Select **Android** in Run Destination, select the connected device and reopen the menu. Choose **Install APK…** and select a local APK that you trust. Check the destination in the file picker before accepting. Installation uses the Android platform tools only. You can install a build from a different project, such as OpenXR Room.

Studio updates the selected package in place and leaves it closed. Check Output for success. For an authorization error, approve debugging in the headset and refresh the device list. If the signatures differ, get a build signed with the original key. Studio never removes the installed application to resolve an update error.

## Build a headset game

1. Open **Settings → Project → OpenXR**. Enable **VR on Android**, choose **Meta Quest 3 / 3S** or **PICO 4**, and save the project settings. These settings are shared by all build targets of this project. The Android SDK location is still a per-computer setting.
2. For AdaScript, select the 3D runtime profile and a startup scene with an active 3D camera. Put a visible object in front of that camera and add a script that moves it. The initial head position corresponds to the entry camera. The two eyes share one simulation.
3. For Swift, open the package in `Tools/OpenXR/StudioExample` in a checkout with the OpenXR SDK prepared. Choose the VRGame executable. Its Android entry calls `AndroidRuntime.startImmersive` and creates an `OpenXRHost`. Expect a small cyan cube within reach. An ordinary windowed Swift App needs an immersive entry before VR export.
4. Choose Android and a connected ARM64 headset, then **Run**. Studio builds, installs and starts your game. Wait for the first stereo frame. Use **Stop** to end this run. To build without a headset, use Android APK export instead. A phone emulator cannot validate headset rendering.

**Hand tracking** enables optional finger and palm data. Enable tracking on the headset too. If the runtime cannot supply it, use controllers. Turn off **Hand grab** to keep joint poses without automatically picking up objects with a pinch or fist. **Controller vibration** permits feedback requested by game code. Turning it off leaves buttons and controller grabs available. Switching off VR disables these settings and keeps your choices for later.

Save changes and rebuild after changing a switch. Selecting an existing APK installs its original settings. The Android switches leave the separate Windows SteamVR build unchanged. See <doc:OpenXRVR> for runtime dependencies, sample controls and troubleshooting.

## Run

Linux Studio can discover Android devices and emulators with the native
platform-tools. The Linux build and launch path still needs end-to-end
verification. It uses the standalone Studio build SDK, Android SDK/NDK, JDK
and matching Swift Android SDK configured under **Settings → Build & Export → Android**.

1. Open the project and save changes.
2. Open **Run Destination** beside **Play** and wait for device discovery.
3. Select a connected device or an available AVD under **Android**. Use
   **Refresh** to rescan or **Android Settings…** to fix a missing tool path.
4. Press **Run**. Studio boots a stopped AVD if needed, chooses the device ABI,
   exports an APK, installs it, and waits for the engine to start.
5. **Stop** stops that project's Android package. It leaves the emulator running.
   If the connection drops during Stop, reconnect the same device and try again.
   You can also choose **Forget Android run** in the picker to clear the session
   from Studio. A disconnected device may still have the game open.

Unauthorized and offline devices cannot be selected for Run. Errors and build
output appear in Studio's existing Build Output/activity panels.

## Export

**Build → Export to Android…** writes `Exports/Android/android/<product>-debug.apk`.
The default export is ARM64. Run automatically selects ARM64 or x86_64 for the
chosen destination.

AdaScript uses the existing AOT compiler, metadata validation, scene conversion
and asset staging. Disabled AdaScript view entry points remain unavailable.
Swift projects need an executable AdaEngine `App` target with literal manifest
product/target declarations, or a pre-existing Android native entry point.
Studio prepares the Android shared-library entry point and resource lookup in an
unpublished project copy; it preserves the original Swift sources and manifest.
Unsupported manifest shapes produce an actionable export error.

Keep startup code platform-independent:

```swift
import AdaEngine

@main
struct Garden: App {
    var body: some AppScene {
        DefaultAppWindow(assetBundle: .module)
    }
}
```

Studio removes `@main` in the export copy and generates `ada_android_start`,
which starts that app through `AndroidRuntime`. No Android startup function or
separate desktop `main` wrapper is needed in the project. Top-level, nongeneric
`struct`, `class` and `enum` App types are supported, including private types.
The bridge stays in the app's file, so explicit target `sources` lists work.
An existing `ada_android_start` is preserved; Studio still adapts resource lookup.
The GUI and CLI use the same generation path.

Exports publish atomically only after packaging succeeds. A failed export leaves
the previous APK intact. Per-project development signing keys live under
`.ada/android-signing/`; preserve them to update an already-installed debug app.
These are **development APKs**. Play Store signing and AAB packaging are separate.

## CLI

The same services are available from the bundled `adastudio` CLI:

```sh
adastudio export --project /path/to/game --target android --configuration debug
adastudio export --project /path/to/game --target android --device emulator-5556
adastudio export --project /path/to/game --target android --emulator Pixel_9
```

Swift projects can select `--product Game`. Tool overrides include `--swift`,
`--swift-sdk`, `--swift-sdks`, `--android-sdk`, `--ndk` and `--saga`.
`--abi arm64-v8a|x86_64|all` controls export-only builds. Release optimization still
uses development signing. `--format json` returns the APK path and diagnostics.

## Validation boundary

Earlier Swift and AdaScript export checks covered compilation, signing, alignment,
installation and launch on an ARM64 emulator. Check Vulkan rendering and surface
recreation on the intended device or emulator. Studio toolbar selection,
export, run/stop and AVD boot have separate checks from CLI/service tests.
