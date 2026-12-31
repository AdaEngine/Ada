# Desktop system plugins in AdaScript

Create a project tool that calls a language model, writes a note or talks to another program. The plugin supplies its own AdaScript code. Studio checks the package, asks the user to approve specific resources and delivers the result to the same script instance.

## Choose a package

| Goal | API and package | Where to run it |
| --- | --- | --- |
| Make a [panel that edits a scene](doc:StudioTools) | Document tool API 1 or animation API 2 | Project tools on the declared desktops |
| Use files, HTTP, JSON, sockets or a program already on the machine | Tool API 5, source ZIP with `plugin.json` version 3 | Windows, Linux and macOS, subject to OS access |
| Include an executable or link to a C or C++ library | Tool API 5, signed extension protocol 5 | Windows x64 and Linux x64 |
| Provide [offline dictation](doc:StudioAgentInterface#Dictate-a-prompt-offline) | Signed protocol 5 speech provider from a reviewed publisher | Windows x64 and Linux x64 |

A **panel** registers a Designer form with buttons and status. A **service** exposes a Run action in Studio Tools without a panel. A **speech** provider responds to the user's recording controls. Exported games, generators, mobile hosts and read-only Ada AI actions have no access to the desktop system API. A Swift engine `Plugin` belongs in the consuming app's build when the feature must run in that app.

## Write your first file

Create a folder named `Note` outside the game source tree. Put these two files inside it. The manifest declares a folder slot. It contains no local path.

### plugin.json

```json
{
  "version": 3, "id": "sample.note", "actions": [],
  "system": {
    "entry": "Sources/Note.ada", "kind": "service",
    "roots": [{"id": "notes", "kind": "folder", "access": ["write"]}]
  }
}
```

### Sources/Note.ada

```adascript
@tool(id: "sample.note", name: "Note", version: "1.0.0", api: 5,
      platforms: ["windows", "linux", "macos"], permissions: ["workspace.write"])
class Note {
    var pending;
    func activate(editor) {}
    func run(editor) {
        if (pending == null) { pending = editor.files.writeText("notes", "note.txt", "Hello"); }
    }
    func onSystemEvent(editor, reply) {
        if (reply["ticket"] == pending) { pending = null; }
    }
}
```

The same ID appears in both files. Declare exactly one `@tool`, an explicit desktop platform list and permissions matching the slots. `activate(editor)` registers the tool. A click on **Run Plugin** calls `run(editor)`. The write starts once that callback succeeds.

1. Copy the complete directory into your project's `Tools/sample.note/` or make a ZIP containing `plugin.json` and `Sources/Note.ada` at the paths shown. Omit wrapper folders and ZIP directory entries. The [examples and packer](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools) provide ready-to-package sources. From that directory run `python package_sources.py dist --only Note`.
2. For a ZIP, open **Project Settings → Studio Tools → Install Plugin ZIP**. Select `Note.zip`. Installation checks the source without running it. Selecting **Not Now** leaves it disabled.
3. Review the request for write access. Select an empty folder, then choose **Allow and Enable**. The project keeps no absolute user selection in the package.
4. Choose **Run Plugin**. The new `note.txt` contains `Hello`. Run again after editing the file in another app. Your edit remains because creating a file fails if the name exists. The minimal service ignores this result. A panel can show the error code.
5. Choose **Revoke Access** and change the message in the source. For local development, reload the project after editing `Tools/sample.note/Sources/Note.ada` in place. For a ZIP update, change the `@tool` version to `1.0.1`, keep the manifest format at `3`, run `python package_sources.py dist-1.0.1 --only Note` in the examples directory and install that new ZIP. A changed archive with the previous tool version is rejected.
6. Review access again. Choose a fresh folder and run the tool to see the new message. The Studio binary stays the same.

For a panel, set `kind` to `panel`. Place `Panel.ui` beside the entry script and register it in `activate(editor)` with `editor.addPanel(id: "main", title: "Notes", location: "right", ui: "Panel.ui")`. Bind scalar `@export` fields and named synchronous actions as in [Studio tools](doc:StudioTools#Lifecycle-and-UI-contract). Keep bytes, tickets and handles in private fields.

## Talk to a language model

Start with [Model Notes](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/ModelNotes). It requests a folder with read and write access and one local endpoint. The script sets the request body and interprets each response.

```json
{
  "id": "local-model",
  "method": "POST",
  "operation": "streamJSON",
  "url": "http://127.0.0.1:11434/api/generate"
}
```

Put this object in `system.endpoints`. Add `network` to the tool permissions. To start the job in a panel action use two exported strings, `model` and `prompt`, and a private field named `pending`.

```adascript
func generate(editor) {
    if (pending != null) { editor.system.cancel(pending); }
    var body = ["model": model, "prompt": prompt, "stream": true];
    pending = editor.network.streamJSON("local-model", body, null);
}
```

Run a local server with the model you enter. To practice without inference, stop any other server using that port and run `python SystemFixtures/model_server.py` from the examples directory. The fixture returns `Привет!` across multiple reads. Enter `stall` as the model to try **Cancel**. Enter a different model and generate again. Save to a fresh filename, open it and list the files in the chosen folder's `Model Notes` directory. Stop the fixture with Ctrl+C.

[Chat Notes](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/ModelNotesChat) instead uses `postJSON` and a single response from `http://127.0.0.1:1234/v1/chat/completions`. Set the model field to an ID loaded in your local server. To adapt a provider, edit the endpoint and its request and response handling in the package. Keep model assets outside a source ZIP.

## Handle responses and cancellation

External operations return opaque tickets. Each successful action or callback commits its queued requests. If a callback fails, Studio abandons the new requests. Job events arrive in `onSystemEvent(editor, reply)`. Match `reply["ticket"]` to your saved ticket before changing the panel.

| Reply field | Use |
| --- | --- |
| `operation` | Identify the call such as `files.list` or `network.streamJSON`. |
| `status` | React to `ready`, `data`, `progress` or `paused` when supported. Clear the ticket on `completed`, `failed` or `cancelled`. |
| `payload` | Read the returned data, record or handle for that operation. |
| `httpStatus` and `headers` | Read the numeric HTTP status and allowed response headers, including on an HTTP error. Before a response, the status is null. The host can return lowercase `content-type` (media type), `content-length` and numeric `retry-after`. Cookies and authorization headers stay private. |
| `message` | Show a localized description of a failure. Use the stable code in program logic. |
| `code` | Handle failures such as `denied`, `exists`, `inUse`, `transport`, `malformed`, `timeout` or `expired`. |

A network read can end in the middle of a character or contain several records. Accumulate `editor.bytes.concat` results. Find each newline with `editor.bytes.find(buffer, 10, 0)` and extract a complete line with `editor.bytes.slice`. Decode it with `editor.bytes.text`. Inspect the `ok` flag from `editor.json.parse(text)` before using `value`. A valid JSON null is a successful parse. `editor.json.encode(value)` uses the same result shape and rejects opaque handles.

Cancel outstanding work with `editor.system.cancel(ticket)`. Ignore replies for replaced requests. A cancelled prompt should remain editable. Do not mark an answer ready to save until its protocol finishes. A session can have 32 active tickets and stage 16 operations per callback. Stream or page large inputs.

## Select the smallest useful grant

Choose distinct IDs for roots, programs, endpoints, credentials, peers and modules. Use `editor.system.api()`, `os()`, `architecture()` and `supports("files.read")` on the system object for availability. An available method still requires the declared rights. Grants are local to the project, machine and reviewed revision. Replacing a program, updating a plugin or losing access to a folder can require review again.

### Files and folders

Declare `system.roots`. Use `package` for read-only package files, `storage` for private per-project plugin data, `workspace` with a relative `path` for a project subdirectory, or `folder` and `file` for user selections. Pass a root ID and a relative path using `/`. Use an empty path for a selected file or when listing the root itself. Avoid links and parent traversal.

| Root access | Matching permission | Methods under `editor.files` |
| --- | --- | --- |
| `read` | `workspace.read` | `list`, `stat`, `readText`, `read`, `range` and `stream` |
| `write` | `workspace.write` | `mkdir`, `writeText` and `write`. Copying also needs read access. |
| `delete` | `workspace.delete` | `remove`. Moving and replacing require both write and delete. |

For a directory call `editor.files.list("notes", "", "", 30)`. Use the returned `names` and pass `cursor` to the next call until it is empty. A page contains up to 256 names. Use `range` or `stream` for files larger than 2 MiB. Offsets and counts represent bytes. Build binary values with `editor.bytes.of([0, 128, 255])` or `utf8`. For fixed widths use `pack` and `read` with 1, 2, 4 or 8 bytes and `"le"` or `"be"` order.

Create, copy and download to a new name. Work is staged before publication. If a write reports `inUse`, save your changes and close the document in every Studio window. This also applies to files inside a folder being moved or removed. File writes and program effects have no scene Undo.

### HTTP and credentials

Give each operation its own endpoint ID, method and exact URL. Use `getText`, `getJSON`, `getBytes` or `download` for GET and `postJSON` or `streamJSON` for POST. A streaming response delivers bytes. An ordinary JSON request returns the parsed value. Redirects fail. Cleartext HTTP is limited to `127.0.0.1` or `[::1]` with an explicit port.

For a protected HTTPS endpoint, see [Service Status](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/ServiceStatus). Replace the sample's reserved host before packaging. Declare a `credential` ID and pass the same ID as the final argument. Select a local ASCII file containing only the token. Studio supplies the bearer header for that endpoint. The script receives no credential file path or token from the binding. Pass `null` for public or loopback endpoints.

For a binary transfer call `editor.network.download("asset", "notes", "scene.bin", null)` with a writable destination. Track `received` and optional `total` on progress events. Pass the original ticket to `pause` and `resume`. Resuming a partial file requires a consistent range and strong ETag. Cancel and restart if the remote file changes.

### Programs and sockets

[System Probe](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/SystemProbe) includes a complete manifest. For a selected CLI use `process` and declare a `system.programs` entry such as the following.

```json
{
  "id": "probe",
  "arguments": [["--describe"], ["--echo"]],
  "timeoutSeconds": 10,
  "maximumInputBytes": 16384
}
```

The user picks the exact executable. Studio verifies its identity and accepts only a listed argument vector. There is no shell expansion or PATH search. **A program or library can use your OS account's rights, including access beyond the script's grants.** Review the actual executable before enabling it.

- `editor.process.run("probe", ["--describe"], null)` completes with `stdout` and `stderr` bytes and an `exitCode`. A nonzero exit is a program result.
- `editor.process.spawn("probe", ["--echo"])` starts a supervised child. Wait for `ready`, then call `write(child, bytes)` and `closeInput(child)` on `editor.process`. Read `channel` and `data` from each data payload. Use `running` or `stop` with that child's ticket.
- To use `sockets`, declare each `system.peers` entry with `id`, `transport`, `direction`, `host` and `port`. A WebSocket also needs a `path`. Connect using `tcp`, `tls`, `udp`, loopback `ws` or `wss`. Only loopback TCP listening and loopback UDP binding are available for inbound traffic.
- Use `editor.sockets.connect("tcp")`, `listen` or `bind` and wait for `ready`. `send` accepts bytes. `sendText` sends a WebSocket text message. Handle TCP fragmentation, preserve datagram boundaries and `close` the socket on completion.

## Ship a C++ dependency

Build [Native Buffer](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/NativeBuffer) on Windows or Linux x64. From its folder run `python build.py --key <private-seed-path> --output NativeBuffer.zip` with a C++17 compiler and Python's `cryptography` package. Keep the signing seed outside the project. Users only need the signed ZIP and a compatible Studio.

The archive contains a flat `manifest.json`, a detached Ed25519 `manifest.sig` and the inventoried payload files. The manifest covers every file digest, target, entry, dependency, module and callable signature. An ordinary worker or library uses `studio.system`. A program packaged in a signed archive names its verified `file` in the program declaration. A library supplies a version 1 C function table through `ada_studio_v1`. Adapt C++ objects and exceptions inside the library using [AdaStudioNative.h](https://github.com/AdaEngine/Ada/blob/main/Editor/Sources/CStudioSystem/include/AdaStudioNative.h).

Choose **File → Install Extension from File…**. Verify the publisher fingerprint and platform. Choose **Trust Publisher and Install** only for code you trust. Enable the package in **Studio Tools**. Click **Verify native buffer**. Every row below starts after the previous ticket completes.

| Step | AdaScript call |
| --- | --- |
| Load the verified module into its helper | `editor.native.open("clip")` |
| Save the returned handle as `owner` | `editor.native.call("clip", "allocate", [8])` |
| Write four bytes at offset four | `editor.native.write(owner, 4, editor.bytes.of([0, 128, 254, 255]))` |
| Save a read-only window as `window` | `editor.native.subview(owner, 4, 4, false)` |
| Read relative to the window | `editor.native.read(window, 0, 4)` |
| Check the original pointer in C++ | `editor.native.call("clip", "verifyBuffer", [owner])` |
| Invoke the declared destructor and expire all views | `editor.native.release(owner)` |

The script sees a typed handle. The helper keeps the address. An unsized pointer can only be passed to a compatible function or released. A sized view cannot grow, acquire write access or free its owner. On normal closure Studio releases outstanding owners. A helper crash or timeout expires its handles. Discard them and reopen the module. Destructors cannot be guaranteed after a crash.

## Provide a service and update it

The independent [TinyASR source](https://github.com/AdaEngine/TinyASR-Plugin) illustrates a service registered for offline dictation. Its `TinyASR.ada` declares languages, starts the bundled worker, frames samples, handles partial replies and completes or cancels the take. Studio owns microphone controls, per-take capture and draft insertion. A reviewed speech publisher and explicit project choice are required. The script receives the active stream and its own worker, with no external file or network grants. A self-signed package cannot receive audio.

Give a new release a matching script and manifest version, use the same publisher and review the new access. Existing protocol 4 speech and animation extensions retain their compatibility paths. Installing an API 5 plugin does not migrate an older package automatically.

## Troubleshoot a plugin

- If the package is rejected, check the ZIP root, case-sensitive entry path, ID, platform, permissions and synchronous callbacks. A source ZIP can contain at most 12 regular files and 512 KiB. A signed binary requires the extension installer.
- When a grant is suspended, reopen Studio Tools. Check the revision and reselect any moved or replaced files or programs. Revoke if you no longer trust them.
- For `transport` check the listening address, port and server. For `malformed` inspect the data format. For a model error check the model ID. Never log the prompt or credential to diagnose an authorization problem.
- If the adapter fails to load, compare target, dependency digests, ABI version and the complete function table. For `bounds` check the view length. For `expired` obtain a new owner instead of retrying an old handle.

Use `adastudio skill list` and `adastudio skill show ada-studio-system-plugins` to find the packaged authoring instructions. See [Agent Interface](doc:StudioAgentInterface) for the other plugin skills.
