# Ada native extension examples

These are two independent Windows x64 C DLLs for one prebuilt Ada Studio player.
Open an x64 Visual Studio developer shell at the repository root.

```powershell
python Tools/NativeExtensions/build_examples.py .build-tools/native-extension-examples
```

In a Windows x64 AdaScript project, open **Project → Project Settings**,
install both ZIPs under **Native Extensions**, then enable and approve each package. Copy
`NativeExtensionExample.ada` to the project's script sources. Window Play
prints `SCORE=15` and `DIALOGUE=Hello, Ada`. Stop the game to flush Windows
script output if necessary. Export to Windows, move the entire output folder
and run `AdaGame.exe` to check that the packaged extensions initialize.

To package your own DLL, build it against
`Sources/CAdaNativeExtension/include/AdaNativeExtension.h`.
Place the compiled library and its optional private dependencies under
`bin/windows-x64/` in a staging folder. Add `native-extension.json` and the API
JSON file. The examples generate manifest and API data in `build_examples.py`.

```powershell
python Tools/NativeExtensions/package_extension.py path/to/staging path/to/extension.zip
```

Keep the ABI's exported symbol and declared identity in sync with the metadata.
Use UTF-8 bytes and the host-provided output buffer for strings. Release native
resources on shutdown and keep that function safe for a failed game startup.
