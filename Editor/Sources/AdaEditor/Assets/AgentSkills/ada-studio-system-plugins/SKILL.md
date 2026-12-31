---
name: ada-studio-system-plugins
description: Build desktop Studio API 5 tools and services in AdaScript. Use for folders, local files, downloads, JSON, HTTP model calls, raw bytes, TCP, UDP, WebSockets, selected programs, streaming and cancellation.
---

# Build a desktop system plugin

Start from [the Studio examples](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools) in `Editor/Documentation/Examples/StudioTools/`. Choose `ModelNotes` for split JSON lines, `ModelNotesChat` for a single JSON response, `ServiceStatus` for a named HTTPS credential or `SystemProbe` for programs and sockets. Copy one directory, choose a unique ID and remove unused resources, permissions, actions and fields. Keep provider decisions in AdaScript.

## Declare the exact resources

Place `plugin.json` at the ZIP root and scripts and UI under `Sources/`. For a service with one selected folder use this manifest.

```json
{
  "version": 3, "id": "sample.note", "actions": [],
  "system": {
    "entry": "Sources/Note.ada", "kind": "service",
    "roots": [{"id": "notes", "kind": "folder", "access": ["write"]}]
  }
}
```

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

For an interactive tool set `kind` to `panel`, register the panel in `activate(editor)` and show status or errors there. Follow `ada-studio-panels` for bindings. Keep the two permission lists consistent. No AI or game handler can inherit these capabilities.

- **Files.** Use slot IDs plus relative paths. Writes create new files. Request `workspace.delete` separately for destructive operations. Read binary data with `read`, `range` or `stream`. Handle `list` cursors until empty.
- **Network.** Declare method, operation and exact URL. Use HTTPS or explicit literal loopback HTTP. Pass `null` for no credential. Use the reviewed credential name for a protected HTTPS endpoint. Keep secrets out of the script, logs and ZIP. A download also needs a writable root.
- **Programs.** List exact argument vectors in `programs`. A source package omits `file` so the user chooses the executable. Use `editor.process.run` or `spawn`, track stdout and stderr separately, close stdin and check the exit result. Programs run with the user's OS rights. For a bundled worker use `ada-studio-native-extensions`.
- **Sockets.** Specify the peer, transport, direction and port. Use `connect` for a client or loopback `listen` for TCP and `bind` for UDP. Wait for `ready` before sending. Frame TCP by bytes and process datagrams separately.

## Handle jobs and verify

Save each ticket. In `onSystemEvent(editor, reply)` check the ticket before reading `status`, `payload` and `code`. Buffer stream fragments with `editor.bytes` until a full record arrives. Check `editor.json.parse(text)["ok"]` before using `value`. End work on `completed`, `failed` or `cancelled`. Cancel with `editor.system.cancel(ticket)` and ignore stale replies.

Install via **Project Settings → Studio Tools → Install Plugin ZIP**. For a changed ZIP, increase the `@tool` version, keep the same ID and manifest format, and pack to a new directory. For local development, edit the source under `Tools/<manifest-id>/` and reload the project. Decline once, then bind an empty test directory, enable and click **Run Plugin**. For Note verify that `note.txt` contains `Hello` and an existing file survives another run. For Model Notes generate, cancel, generate again, save and reopen the same answer. Revoke during a pending job. Report actual OS and endpoint used, any unavailable capability, and whether the model was live or simulated.
