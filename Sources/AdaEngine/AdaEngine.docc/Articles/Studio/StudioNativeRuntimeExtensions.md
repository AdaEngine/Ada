# Native runtime extensions

Install new AdaScript game APIs from a plugin ZIP in Ada Studio. One ZIP can
share an API across native libraries for Windows x64, Linux x64 and Android arm64.
Each target uses the same package identity and AdaScript import.

## Install and activate

1. Open an AdaScript game in desktop Ada Studio.
2. Open **Project → Project Settings**. Under **Native Extensions**, choose **Install Plugin ZIP**.
3. Select the target you plan to run or export. If the package shows **Configure…**, enter its project values, select the files
   or folders it requires, and save. These fields come from the package manifest.
4. Use the switch to enable the package. Review its version and runtime files,
   then choose **Approve and Enable** if you trust the publisher.
5. Add the package import to gameplay code and call a method on the imported
   namespace. Run the game with **Window Play** on Windows or Linux, or use the
   Android **Run** action with an ARM64 destination.

The installed files are stored under `extensions/<package-id>/`. The project
keeps the package version, its portable settings and activation. Local file or
folder selections stay on the author's machine. Approval binds the target and
exact library bytes to this project on this computer. Review an update or a
package from a copied project before running or exporting its native code. Native
libraries execute with the game process's permissions.

## Try the reference packages

Open an x64 Visual Studio developer shell and run this command from the AdaEngine root.

```powershell
python Tools/NativeExtensions/build_examples.py .build-tools/native-extension-examples
```

On Linux x64 with glibc, build the same score and dialogue APIs with the system C compiler.

```bash
python3 Tools/NativeExtensions/build_examples.py .build-tools/native-extension-examples --no-windows --linux-cc cc
```

To include Android in those ZIPs, also pass `--android-cc` with the path to the
NDK's `aarch64-linux-android29-clang` compiler. Pass both compilers to share the
same API across the Linux and Android libraries.

Install and approve the score-tools and dialogue-tools ZIPs. Copy `Tools/NativeExtensions/NativeExtensionExample.ada`
into the game's AdaScript sources. In code, the two packages can expose the same
method name through their separate namespaces.

```adascript
import { ScoreTools as Score } from "@example.score-tools/api.ada";
import { DialogueTools as Dialogue } from "@example.dialogue-tools/api.ada";

func testExtensions() {
    System.print("SCORE=" + Score.value(5));
    System.print("DIALOGUE=" + Dialogue.value("Ada"));
}
```

The example's startup system prints `SCORE=15` and `DIALOGUE=Hello, Ada`.
Stop the game to flush Windows script output if necessary. Studio completes
the declared methods and checks their argument types from the API descriptions.

On Windows, install `configured-tools.zip` to exercise configuration. Open **Configure…**,
and enter a bonus and initial limit from 1 to 100. Put the generated `score-support.dll` in a
`bin` folder, select that folder's parent and save. Review the dependency and approve.
Import `ConfiguredTools` from `@example.configured-tools/api.ada` and call
`ConfiguredTools.value(5)`. A configured bonus of 17 yields 22.

## Export and publish a game

Studio includes enabled and approved extensions for the selected target.

- **Windows x64.** Choose **Build → Export AdaScript to Windows** and run
  `AdaGame.exe` from the exported folder.
- **Linux x64 with glibc.** Choose **Build → Export AdaScript to Linux** from
  standalone Studio and run `ada-game` in the exported folder. Keep the entire
  folder together when moving or sharing the Windows or Linux game.
- **Android arm64.** Select an `arm64-v8a` destination and use the Android Run
  or APK Export action. Studio includes the libraries in the signed APK and
  uses the AdaScript interpreter when an extension is enabled. Install the APK
  on an ARM64 device running Android 10 (API 29) or later.

Native extensions run in the game player. They require Window Play on desktop and
an APK on Android. Disabling an extension takes effect the next time the game
starts. Remove its imports before running or exporting a build that excludes it.

[Steamworks for Ada Studio](https://github.com/AdaEngine/Steamworks) is a
separate Windows x64 package that uses the same settings, approval and export workflow.

## Build a package

Use `Tools/NativeExtensions/README.md` and the C ABI header in
`Sources/CAdaNativeExtension/include/AdaNativeExtension.h`. A package
declares its ID and version in `native-extension.json`, describes an AdaScript
namespace in a separate JSON file, and puts its native libraries in target
folders. Use `bin/windows-x64/` for DLLs, `bin/linux-x64/` for Linux ELF files,
and `bin/android-arm64/` for Android `lib*.so` files. Build Android libraries
with the NDK for API 29 or an earlier supported API. List private dependencies
in load order and give each private `.so` a SONAME matching its package filename.
A basic library exports `ada_plugin_init_v1`. A package that declares integer
settings or developer-supplied libraries exports `ada_plugin_init_v2` and receives
the validated launch context. Run `package_extension.py` to build the ZIP.
