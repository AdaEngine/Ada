# Feature Specification: Native extensions on Linux and Android

- **Work item** `080-native-extensions-linux-android`
- **Classification** Improvement
- **Status** Draft for approval

Allow AdaScript games to use independently built native extensions on Linux and
Android. The existing Native Extensions host remains generic. Each author ships
a package with a shared API and the binaries for its supported targets. This work
extends AdaEngine/Ada #344. Steamworks and its release stay in the separate
[plugin repository](https://github.com/AdaEngine/Steamworks).

## User Scenarios & Testing

### User Story 1 â€” Run and ship a Linux game (P1)

A developer on Linux x86_64 installs a native extension ZIP, selects any local
dependencies, reviews the Linux binaries and enables the package. The existing
Play action opens an isolated game window. The developer can export a Linux game
folder and start it on a second compatible Linux system with no Studio or
developer SDK installed.

**Independent test.** Install a generic fixture ZIP on Linux. Run its typed API
in desktop Play and in a Linux export copied to another directory and launched
from an unrelated working directory. Reopen Play and verify a fresh extension
session, a normal shutdown, and identical gameplay results after export.

### User Story 2 â€” Build an Android game with an extension (P1)

A developer uses the existing Android Run or Export action with an ARM64 target.
Studio reviews the Android payload and includes the approved shared objects and
portable settings in the signed APK. The game's AdaScript uses the same package
import on an Android device. The device needs only the APK.

**Independent test.** Export a test game with a typed fixture extension for
`arm64-v8a`, inspect its ABI-specific native libraries, install it with the
existing ADB path, trigger the game action, and observe the expected result.
Verify the extension's install data and bytes are in the signed application.
Build an extension-free Android project and confirm its existing AOT path still works.

### User Story 3 â€” Share a single multi-target package (P2)

A package author declares one identity, API and settings schema and supplies a
separate binary set for each supported target. A developer can install that same
ZIP once and review the exact Windows, Linux or Android bytes as the project
changes targets.

**Independent test.** Build a single fixture ZIP with three target payloads and
install it on a Windows or Linux authoring machine. Verify the same import and
static type checks for each available target. Approve Windows only and test that
the Android build requests its own approval. Install an existing single-target
Windows ZIP unchanged and verify it still loads.

### Edge Cases

- A missing target, incorrect CPU architecture, wrong operating-system ABI,
  incompatible entry point or unresolved native dependency produces an
  actionable diagnostic before play or export. Cancelled or failed changes
  preserve the previous project package and output.
- A disabled package contributes no native files or imported API. Replacing
  the selected binary requires a fresh approval for that target.
- Opening a project, inspecting a ZIP, checking code and selecting a target
  never execute extension code. Editor-process Play retains its existing safety
  boundary when an enabled package requires the dedicated game player.
- An Android project without native extensions keeps the existing AOT, signing
  and deployment path. An extension-enabled project uses the existing
  interpreter path for its first supported APK build.
- A copied project retains its package choice and portable settings. It
  requires local approval and any locally supplied files on the recipient's
  authoring machine.

## Requirements

- **FR-001.** A ZIP supports Windows x64, Linux x86_64 with glibc, and Android
  `arm64-v8a` targets through per-target binary declarations. A package may
  support a subset. Shared package identity, version, settings and typed API
  remain independent of the platform. Keep reading the existing `windowsX64`
  manifest format.
- **FR-002.** Studio validates selected-target metadata and binaries on the
  supported authoring hosts without loading them. Approval binds the target,
  package identity and exact assembled bytes to the project and computer.
  Dependency source paths stay local. The runtime snapshot carries only
  portable values and the validated target files.
- **FR-003.** Linux desktop Play uses the existing dedicated child-process
  protocol, including an explicit empty extension selection, project snapshots,
  error framing, reload and shutdown. A Linux export contains the isolated
  runtime, game data and enabled approved extensions in a relocatable folder.
- **FR-004.** Android Run and Export use the existing desktop APK builder and
  installer. Stage only enabled, approved target libraries under the declared
  ABI. Store settings and their inventory as application resources. The player
  loads the packaged ELF libraries within its app native library namespace.
  Reject duplicate names against other extensions and application libraries.
- **FR-005.** Preserve the public C ABI v1 and v2 callback and lifetime
  semantics. Bind the typed import to the AdaScript runtime session and
  report package-specific failures through the existing game output. Retain
  the normal game-process shutdown behavior when the platform shuts the
  runtime down normally.
- **FR-006.** Keep the extension host, ELF checks and native loaders free of
  service-specific logic. The implementation and fixtures for the new targets
  require no Steamworks SDK, account or package source.

## AdaEngine Design

### Scope and ownership

| Target | First supported path |
| --- | --- |
| Linux x86_64 | Linux Studio Window Play plus a relocatable Linux game folder |
| Android arm64 | Desktop Android Run and Export plus a signed `arm64-v8a` APK |
| Windows x64 | Existing packaged DLLs, Play, export and approvals continue to work |

Android Studio itself does not gain an editor-process extension runtime in this
scope. Android emulator x86_64, Linux ARM64, and AOT calls to native extensions
are outside this first implementation. On Android, the existing interpreter
export path is selected when a game uses an extension. Validate that the same
source, namespace and configuration reach the generated player.

### Package validation and platform loading

- Own manifest decoding, static binaries, approval and target selection in the
  generic Native Extensions host. Use target-relative directories such as
  `bin/linux-x64/` and `bin/android-arm64/`. Map Android's target key to
  `arm64-v8a` at APK packaging. Select a payload by the game build destination
  rather than the operating system of the authoring Studio.
- Add a bounded static ELF reader that distinguishes machine architecture,
  required entry point, runtime ABI requirements and declared dependencies.
  Validate target payloads even when the editor cannot execute them. The generic
  game loader uses exact approved paths and compatible system dependencies.
  The Linux loader uses local symbol scope and resolves the declared
  initialization export. [Linux dlopen reference](https://man7.org/linux/man-pages/man3/dlopen.3.html)
- On Android, integrate target inventory with the existing
  [APK builder](../../Tools/Android/android.py). Package reviewed `.so` bytes
  as native application libraries for the selected ABI. Preserve the approved
  bytes during packaging. The game reads the packaged inventory and uses its
  installed native-library location. It does not load executables from writable
  game assets. [Android ABI directory contract](https://developer.android.com/ndk/guides/abis)
- Extend the existing Native Extensions cards and review dialog to display the
  selected target using their current controls and text roles. Reuse the
  [approved settings and review layout](../079-steamworks-native-extension/separation-settings-proposal.png).
  Platform switches keep persistent project values and show each target's
  approval and dependency state.

### Documentation

Update [Native runtime extensions](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNativeRuntimeExtensions.md)
and its offline catalog. Document platform limits, target selection, Linux Play
and export, and the Android APK flow. Retain the DocC Topics and navigation links.
Add a buildable C fixture and a runnable AdaScript import with the same expected
result on all supported targets. Regenerate the offline catalog and verify the
example in an installed Linux Studio and an Android APK.

## Success Criteria

- A frozen AdaEngine build loads the fixture on Windows, Linux and Android with
  the same typed API and versioned ABI, without rebuilding the host for changes
  to a compatible fixture.
- Linux Play and a relocated executable folder produce the expected gameplay
  result. The Android APK produces the same result on a supported device.
- Invalid ELF inputs, mismatched targets, missing local dependencies and changed
  bytes fail before loading. A project can approve each target independently.
  Platform tests report the actual binary, device and launch mode exercised.
- Existing Windows ZIPs, Linux projects without extensions, and Android
  extension-free AOT export retain their behavior.
