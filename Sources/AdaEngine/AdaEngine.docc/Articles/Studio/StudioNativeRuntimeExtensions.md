# Native runtime extensions

Install new AdaScript game APIs from a Windows x64 plugin ZIP in Ada Studio.
The ZIP supplies a separately built DLL and a description of its functions.
The same game player can load independently built packages.

## Install and activate

1. Open a Windows x64 AdaScript game in Ada Studio.
2. Open **Project → Project Settings**. Under **Native Extensions**, choose **Install Plugin ZIP**.
3. Use the switch to enable the package. Review its name, version and DLL, then
   choose **Approve and Enable** if you trust the publisher.
4. Start **Window Play**. Add the package import to gameplay code, then call a
   method on the imported namespace.

The installed files are stored under `extensions/<package-id>/`. The project
keeps the selected package version and activation. Approval belongs to this project
on this computer. Review an update or a package from a copied project before running
or exporting its native code. Native DLLs execute with the game process's permissions.

## Try the reference packages

Open an x64 Visual Studio developer shell and run this command from the AdaEngine root.

```powershell
python Tools/NativeExtensions/build_examples.py .build-tools/native-extension-examples
```

Install and approve both ZIPs. Copy `Tools/NativeExtensions/NativeExtensionExample.ada`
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

## Export and publish a game

Use **Build → Export AdaScript to Windows**. Studio includes only enabled,
approved extensions and their Windows payloads. Move the entire distribution
folder together when sharing or testing the game. A game built on another
computer can run with its packaged extensions and does not need the authoring SDK.

Use Window Play for projects with enabled native extensions. In-editor scene
preview, SwiftPM and AOT game builds, and non-Windows game targets are outside
the first version. Disabling an extension takes effect the next time the game
starts. Remove its imports before running or exporting a build that excludes it.

Steamworks 1.0 uses this installation and review flow. For SDK setup,
achievements and Windows exports, see <doc:StudioSteamworks>.

## Build a package

Use `Tools/NativeExtensions/README.md` and the C ABI header in
`Sources/CAdaNativeExtension/include/AdaNativeExtension.h`. A package
declares its ID and version in `native-extension.json`, describes an AdaScript
namespace and its functions in a separate JSON file, and supplies its Windows
DLL and declared private dependencies in `bin/windows-x64/`. List any further
private DLLs those dependencies use in the same manifest.
Build the DLL with the `ada_plugin_init_v1` export, then run `package_extension.py`
to build the ZIP.
