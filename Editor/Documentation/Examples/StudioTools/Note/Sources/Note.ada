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
