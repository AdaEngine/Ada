# Studio plugin examples

For API 5 use the desktop build of Ada Studio on Windows, Linux or macOS. From this directory create the source archives in a new directory.

```sh
python package_sources.py dist
```

To build one, append `--only ModelNotes` or another directory name from the table. The packer writes regular file entries without a wrapper directory. No Python code or external binaries go into these packages. Alternatively, copy a complete example into `Tools/<manifest-id>/` (for example `Tools/sample.model-notes/`) in an open project. Avoid installing the same plugin twice.

Choose **Project Settings → Studio Tools → Install Plugin ZIP**, then select one archive. Read the declared endpoints, file operations and code execution rights. Cancel if they differ from what you expect. Allow the plugin for this project and open its panel in Studio Tools. Changes require a fresh review. For a ZIP update, keep the same ID, increase the `@tool` version (for example to `1.0.1`) and run `python package_sources.py dist-1.0.1 --only Note` with the name of the changed example. Leave `plugin.json` at format version `3`. Local edits under `Tools/` can be reloaded in place.

| Package | What to provide | What to do |
| --- | --- | --- |
| [Note](Note/Sources/Note.ada) | Empty writable folder | Click **Run Plugin**. Inspect `note.txt`. A second run leaves existing content alone. |
| [Model Notes](ModelNotes/Sources/ModelNotes.ada) | A folder and an Ollama-compatible service listening at `http://127.0.0.1:11434/api/generate` | Choose a model already installed there. Generate, cancel, generate again, save to a new name, then open and list files in `Model Notes/`. |
| [Chat Notes](ModelNotesChat/Sources/Chat.ada) | A folder and a chat completions server at `http://127.0.0.1:1234/v1/chat/completions` | Enter its model ID, ask for a bridge name, save to a fresh filename and reopen it. |
| [Service Status](ServiceStatus/Sources/Status.ada) | Replace the reserved `.invalid` URL in `plugin.json` with your exact HTTPS endpoint and rebuild the ZIP. Select a local ASCII file containing only the bearer token. | Run the request. The script only receives the result. Revoke access to detach the credential. |
| [Download](Download/Sources/Download.ada) | A new destination folder and the optional loopback service below, or your own HTTPS endpoint. | Start a transfer, pause and resume. Check the completed file. Cancel a second transfer under a new name. |
| [System Probe](SystemProbe/Sources/SystemProbe.ada) | Select your own build of [probe.c](SystemFixtures/probe.c). For sockets start the local peers below. | Compare the Unicode argument and echo, test the three clients, then send to a listener and cancel. |

## Work without a model

If port 11434 is free, run `python SystemFixtures/model_server.py` in another terminal. It accepts the same local POST as Model Notes. Enter any prompt and use the default model to receive `Привет!` in fragments. Use `stall` as the model to cancel during a five-second wait or `error` to try the error state. This is a fixed reply. Stop the fixture before running a real server.

The same server offers a slow 256-byte response at `/transfer` for Download. Its panel requests only creation rights in the selected folder. Pause and resume while data is arriving. The file appears at its final name only after the transfer completes. The bytes run from 0 to 255 in order. To use your own service, change the exact URL in [Download/plugin.json](Download/plugin.json), then package and review it again. Resuming requires a consistent range and strong ETag.

## Exercise a program and sockets

Compile the optional CLI outside the package with `cc SystemFixtures/probe.c -o probe` on Linux or macOS. On Windows use `clang SystemFixtures/probe.c -o probe.exe` in an x64 developer prompt. Review the source before choosing it. A selected program has your operating system rights. Select this exact file, even if a different command has the same name on your PATH.

Run `python SystemFixtures/peers.py` on loopback. Click **Test TCP**, **Test UDP** and **Test WebSocket** in turn. For incoming connections click **Listen on TCP** and run `python SystemFixtures/peers.py --send tcp`. Try **Bind UDP** with `--send udp`. Ports 39051–39055 must be free. Use Ctrl+C to stop the peers.

## Other contracts

[Native Buffer](NativeBuffer/README.md) builds a signed C++ extension. [TinyASR](https://github.com/AdaEngine/TinyASR-Plugin) owns its speech provider script and packaged recognizer. These signed packages require Windows x64 or Linux x64 and use **File → Install Extension from File…**.

For editor document operations, copy [Level Helper](LevelHelper) or [Animation Helper](AnimationHelper) into the project’s `Tools/` directory. For read-only Ada AI actions see [AI Example](AIExample). The [system plugin guide](../../../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md) describes the boundaries between these hosts.
