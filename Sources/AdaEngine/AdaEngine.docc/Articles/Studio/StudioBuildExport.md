# Build & Export settings

## Install or build for a headset

For a ready APK, select a connected device in the Android destination menu and choose **Install APK…**. To build your own headset game instead, enable **Project → OpenXR**, save the choices and use **Run**. Device tools belong to this computer. The headset profile, hand tracking, hand grab and controller vibration belong to the project. Follow <doc:StudioAndroid> for both workflows.

## Choose the project build system

In standalone desktop Studio, open **Project Settings → Project** and choose
**AdaScript** or **SwiftPM** under **Build System**. **Save Project Settings**
applies the choice to the whole project and all its named build targets. SwiftPM
requires a `Package.swift` in the project root with an executable product.

For example, a SwiftPM manifest can declare
`.executableTarget(name: "MyGame", path: "Native")`. Add a Swift entry point in
`Native/`, then choose **SwiftPM** and save. In the project navigator,
**Targets** shows `MyGame` and the source files SwiftPM assigns to it, including
files in custom directories. Use **Files** to browse the full project.

On the local desktop, **Run** starts the Swift executable. A Swift AdaEngine
app can open its first window in its `@main` app code without any `.ascn` file.
If the package has several executables, choose **Executable Product** in
**Edit Build Targets…**. The optional editor scene is used for scene editing
and scene Play. AdaScript projects use the configured scene, root view, or
startup system.

## Select AdaScript code for a build

Set `"adaScriptDefines": ["DEMO"]` inside the active target's `build` object
in `.ada/project.json` to enable `#if DEMO` blocks. For projects without named
targets, use the project's `build` object. A build command's configuration
takes precedence over the target and the operation's default. Studio's own
Debug setting never turns on `DEBUG` in a Release game.

Use `#if os(iOS)` for iPhone and iPad and `#if os(Web)` for browsers. A
single-target export omits unselected code from generated sources and copies
of script assets. To verify a Release build, add a unique string inside a
`#if DEBUG` block, export, unpack the game and search the scripts and binary
for that string. It should be absent.

A portable Mirror or Community transfer leaves target decisions to the
receiving player. Public packages discard Debug code before transfer.
An editable project archive retains the source. When flags change the layout
of generated types, rebuild the game before resuming Play.

## Named build targets

The shared desktop toolbar shows a build-target picker next to the run platform.
Choose **Edit Build Targets…** to create, duplicate, rename or delete targets.
Each target stores its startup scene, Debug/Release configuration, run destination,
arguments, source inclusion/exclusion, resource roots and runtime/plugin settings.
For example, use a Debug target starting at a test scene and a Release target
starting at the game's main scene. Save selects the target open in the editor;
Cancel discards the entire draft. The last target cannot be deleted. Switching is
disabled during builds, running games, debugging, player deployment or recording.

Targets persist in `.ada/project.json` as `buildTargets` with `activeBuildTargetID`.
Existing projects retain their settings and need no migration. Opening the target
editor prepares a Main target from those settings; only Save writes it to disk.
Activating a target projects its settings onto the ordinary `build`, `run`,
`runtime`, `editor.startupScene` and `paths.resourceRoots` fields, so existing
Play/build/export/CLI consumers use the same active configuration. Ordinary
Project Settings saves update the active target. Project identity, input actions,
engine paths and AI settings remain shared. SwiftPM targets also remember the
executable product and apply file/resource selection through the manifest editor.

### Game diagnostics overlay

In **Edit Build Targets…**, turn on **Diagnostics overlay** for a local desktop
target, save, and run that target. In a Studio AdaScript game window, this opens
[Stats](doc:StudioPlaytesting#Open-Stats) automatically. You can dismiss and
reopen it from the toolbar. Compatible Swift apps use a pass-through readout
of update cadence and mean time between updates, including stalls.

The flag defaults to off. Duplicate a target to copy its value. You can keep one
target for everyday play and enable diagnostics on a separate performance
target. The setting applies to local AdaScript and compatible Swift product
runs on Windows, macOS, and Linux, in Debug and Release. Swift apps need a
version of AdaEngine with overlay support and a standard `DefaultAppWindow`
or `WindowGroup`. Other destinations keep the saved flag for future desktop
runs.

AdaScript source inclusion/exclusion applies to project sources in local builds
and native exports; library dependencies remain included. Paths are relative to
the project. This does not prune assets or scenes from the exported asset folder.
Native macOS/Web/Android toolbar exports use a stable per-target subdirectory
under `Exports/<platform>/` so targets do not replace each other's output. Toolchain
requirements and supported export platforms are unchanged. The browser shell and
dedicated phone screens do not yet expose the target editor.

AdaScript export validates the project assets before building the player. If
it finds GLSL shader sources, including GLSL embedded in a `.mat` or `.shader`
file, it reports the asset path. Port the shader to WESL or WGSL and export
again.

### Agent workflow

Load the bundled `ada-build-run` skill for target configuration. Inspect the open
project with `editor.project.context`, then read its `.ada/project.json`. Named
targets are not platform destinations or SwiftPM executable products. To verify
the selected target use `editor.play.start` with `mode: "product"`; scene mode
instead runs the active scene document.

There is no dedicated desktop MCP tool for creating or selecting named targets.
Use the target editor, or available project file tools with the following rules:

- Preserve the schema version, unknown fields, unrelated targets and stable IDs.
  When adding the first target, copy the existing effective project settings.
- Before switching externally, capture the outgoing top-level settings in its
  current target. Set the new `activeBuildTargetID` and project the selected
  target's fields together: `build` → `build`, `run` → `run`, `runtime` → `runtime`,
  `startupScene` → `editor.startupScene`, and `resourceRoots` → `paths.resourceRoots`.
  Updating only an ID does not activate that target's scene or build settings.
- When changing a scene entry, update both the target's `runtime.entry.scene`
  and `startupScene`, plus the active projection. Keep `product` on its target;
  it selects a SwiftPM executable product, not a new package target.
- Target names must be nonempty and unique ignoring case; IDs must be nonempty
  and unique. All targets use the project's build system. Configuration is
  `debug` or `release`. Validation checks inactive targets too.
- Include/exclude paths match files or directory prefixes relative to the project,
  not wildcard patterns. Empty includes mean all project sources; exclusions win.
  Include the project sources imported by the entry code.
- Stop active project tasks and save dirty documents before external edits.
  Reload the project afterwards so the toolbar and workspace agree with disk.

Run `adastudio validate --project <path> --format json` using the installed CLI,
or build through the editor and read its diagnostics. The CLI `--target` flag is
an export platform selector, not a named-target selector. Finally run the product
and verify its startup scene; metadata/build validation alone is not runtime proof.

## Choose a run destination

Open **Run Destination** beside **Play**. In a narrow desktop window, open the
toolbar's **More Toolbar Actions** menu to reach it. Choose a destination,
then press **Play** to run the selected build target. The toolbar shows the
selected device. **Stop** ends that run.

- Windows can discover Android phones and emulators using the native Android
  tools. The configured WSL worker compiles the game.
- Linux offers local Play and can discover Android devices with the native
  tools. The Studio-to-device Linux build and launch path still needs
  end-to-end verification.
- Standalone macOS can also discover Apple devices and simulators for AdaScript
  projects using Xcode. A row labeled **Build only** is available for building.
- iPhone, iPad and Android Studio Mobile offer **This device** for a local
  project preview. On visionOS, the local option opens the Play window.
- Ada Studio Web offers **This browser** for the embedded preview.
- Choose **Ada Mirror** to send an AdaScript game to the companion app on
  Android, iPhone or iPad. See <doc:PlayerPreview> for installation and pairing.

Connect a device or start its simulator tools, then choose **Refresh** in the
picker. If a selected device goes away, reconnect it or explicitly choose a
different destination. Studio labels devices that are unavailable.

On Windows, try a runnable AdaScript sample with an Android virtual device
created in Android Studio. After [Android setup](doc:StudioAndroid), open
**Run Destination**, select the emulator under **Android**, then press
**Play**. The first run may boot the emulator and compile an APK. Confirm the
sample appears in the emulator, then press **Stop** in Studio.

## Run on Apple devices from a Mac

In standalone Studio on macOS, open an AdaScript game and use the destination
beside Play. **My Mac** runs locally. The iOS and visionOS groups use the
devices and simulators known to Xcode. You can use the project's default scene
or switch to a named build target first. The destination and recent choices
stay on your Mac. Use the toolbar Play button or Project → Run to launch the
game on that destination. Scene Play in the viewport runs the open scene
inside Studio and remains independent of the destination.

1. Install Xcode with the desired SDK and simulator runtime. Install XcodeGen
   with `brew install xcodegen`. In **Build & Export**, use **iOS** or
   **VR / XR** to select a different Xcode developer directory if needed.
2. Open the picker and type part of a name and a version, for example
   `Vision Pro 26`. Select a simulator in **visionOS Simulators** and press
   **Play**. Studio saves documents, builds the app, boots the simulator,
   installs the app and launches it. The first build can take several minutes
   and may need network access to resolve dependencies.
3. Press **Stop** to cancel the build or end the running game. Edit the
   scene and press **Play** again to try the saved changes. For a phone or
   tablet, choose a simulator under **iOS Simulators** instead.
4. For hardware, pair the device in Xcode under **Window → Devices and
   Simulators**. Enable Developer Mode on the device, configure signing in
   Xcode, and enter your development team ID in the platform's Studio settings.
   Choose a unique bundle identifier in Project Settings. Select the connected
   device and press **Play**. If it disappears, reconnect it and use **Refresh**.
   Check Output for build, signing and installation errors.

The generated apps require iOS or iPadOS 18 or later, or visionOS 26 or later.
A simulator needs no team. Items under **Build** produce an app without
launching it. Use **Build** to export to `Exports/<sdk>/StudioGame.app`
(for example, `Exports/xrsimulator/StudioGame.app`). A named target can add a
subdirectory under the SDK. A generic hardware build without a team is unsigned.

Studio generates the native host in temporary storage. Ordinary scenes open
in a window. A project can opt into a spatial presentation by placing a
sibling file such as `Scenes/Valley.spatial.json` beside `Scenes/Valley.ascn`.
Its `plugin` names a Swift module under `Plugins`, `entry` names an AdaScript
file relative to the assets directory, and `roots` lists script entry points
relative to Sources. Provide `handTracking` and `worldSensing` explanations
for system permission prompts. The Swift files implement
`@MainActor func spatialScene(_ presentation: Presentation) -> some ImmersiveScene`.
The SDK launcher owns the window and calls that function. The plugin chooses
the AdaScript frame function by name when calling `spatial_create`. Its frame
function receives elapsed time, an action number, two coordinates and lift,
and returns a list of game values. Only build plugins from projects you trust.

This workflow uses the standalone Mac build SDK. SwiftPM projects, the
App Store edition and Studio running on a headset retain their existing
run modes.

## Host tools

Open **Settings → Build & Export** to configure tools for the current computer.
These preferences apply across projects; paths are not written into `.adaproject`.
Use **Browse…** for files/directories and **Save Build Settings** to persist edits.
Empty fields use automatic discovery. Path labels check availability, not compiler
versions or successful game builds. External tools require standalone desktop Studio.

Each page has **Rescan** and scans once when first opened. Discovery fills empty
or unavailable paths; working overrides and edits made during a scan are kept.
Use **Save Build Settings** to apply the results. On Windows the scan rereads the
user and system environment from the registry, so tools installed after Studio
started can be found without restarting it. It also checks standard versioned
Swift installations, Android SDK locations, Android Studio's JDK, SDK build-tools
and side-by-side NDKs, CMake, Ninja and Visual Studio build tools. A directory alone
does not establish availability: Android SDK needs adb, JDK needs javac, and NDK
needs its installation metadata. Discovery does not validate compiler versions.
Saving on Windows explicitly writes the preferences to disk, including Android
paths, so closing Studio immediately after Save retains the configuration.

**Install Swift…** on the host platform page opens the official Swift installation
instructions for this OS. **Install Android SDK…** on Android opens Google's
Android Studio setup page. These are guided browser flows, not unattended
installers. Finish installation there, then return to **Rescan** and save.
In Android Studio's SDK Manager, install Platform-Tools, Build-Tools, Emulator and
NDK (Side by side) as needed. An Android emulator still needs an AVD created in
Android Studio. Rescan does not download packages or accept license agreements.

Windows Web and Android builds run through WSL Ubuntu. Run
`script/setup_windows_build_tools.ps1` once to install the managed Linux cross
toolchains. Keep Web's Swift override empty to use the matching managed compiler;
an explicit override must be a Linux executable path. Android discovery and
deployment use the native Windows SDK, while the worker supplies Linux Swift,
SDK/NDK and JDK. Native host compiler settings continue to select Windows Swift.

| Page | Tools and current use |
| --- | --- |
| Android | SDK, NDK, JDK, optional Gradle, build-tools version, emulator data, matching Swift toolchain and Swift SDK for Android, and an optional local SAGA checkout. APK export and device or emulator runs consume these settings. |
| iOS | Xcode developer directory, iOS SDK and development team for device signing. |
| Web | Swift WASM compiler and Swift SDK identifier. Web Run and Export resolve SAGA through SwiftPM. |
| Windows | Swift, CMake, Ninja, Windows SDK and MSVC tools. Native host build commands consume the profile on Windows. Packaging Windows games from macOS is not available. |
| Linux | Swift, CMake, Ninja and C compiler. Native host build commands consume the profile on Linux. Packaging Linux games from macOS is not available. |
| macOS | Swift, Xcode Developer directory, SDK, CMake and Ninja. Native SwiftPM builds/runs/tests and macOS AdaScript export consume these settings. |
| VR / XR | Xcode developer directory, visionOS SDK and development team for device signing. Other XR runtimes are unavailable. |

Android retains the existing `AdaStudio.Android.Tools` preference key. JDK home
affects Java/signing tools; Gradle is optional because the built-in APK exporter
uses Android tools directly. See [Android setup](doc:StudioAndroid).

Changing a native Swift compiler also uses its sibling SourceKit-LSP when present
on subsequent toolchain discovery. Reopen the project to refresh an already-running
language server. Web and Android tools have separate profiles and do not override
the native project compiler.
