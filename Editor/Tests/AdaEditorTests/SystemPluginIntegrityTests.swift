import Foundation
import Testing

@testable import AdaEditor

@Suite("System plugin boundaries", .serialized)
@MainActor
struct SystemPluginIntegrityTests {
    @Test func brokenScriptsAreDetectedBeforePublishingTheReplacement() throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        _ = try test.install("ModelNotes")
        let before = try #require(test.host.definitions.first)
        let changes = [("1.0.0", "1.1.0"), ("var buffered;", "var file;")]
        #expect(throws: (any Error).self) { try test.install("ModelNotes", changes: changes) }
        let preserved = test.host.definitions.first?.signature == before.signature
        #expect(preserved)
        #expect(!test.host.isAuthorized(before))
        #expect(test.host.panels.isEmpty)
    }

    @Test func exactRoutesAndCredentials() throws {
        let path = SystemPluginTestProject.examples.appendingPathComponent("ServiceStatus/plugin.json")
        let source = try String(contentsOf: path, encoding: .utf8)
        let declared = try EditorStudioPluginManifest.decode(Data(source.utf8))
        #expect(declared.system?.selections == ["catalog-token"])
        for change in [
            ("models.example.invalid", "*.example.invalid"),
            ("https://models.example.invalid", "http://127.0.0.1:1234"),
            ("catalog-token", "catalog"),
            ("/v1/models", "/v1/**")
        ] {
            let text = source.replacingOccurrences(of: change.0, with: change.1)
            #expect(throws: (any Error).self) { try EditorStudioPluginManifest.decode(Data(text.utf8)) }
        }
    }

    @Test func boundedReadsEditsAndDirtyDocuments() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let folder = test.project.appendingPathComponent("Notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let manifest = """
            {"version":3,"id":"sample.lifecycle","actions":[],"system":{"entry":"Sources/Files.ada","kind":"panel",
            "roots":[{"id":"notes","kind":"workspace","path":"Notes","access":["read","write","delete"]}]}}
            """
        let source = """
            @tool(id: "sample.lifecycle", api: 5, platforms: ["windows","macos","linux"],
                  permissions: ["workspace.read","workspace.write","workspace.delete"])
            class Files {
                @export var status = "idle";
                func activate(editor) { editor.addPanel(id: "main", title: "Test", location: "right", ui: "Panel.ui"); }
                func write(editor) { editor.files.writeText("notes", "one.txt", "hello"); }
                func edit(editor) { editor.files.replace("notes", "one.txt", editor.bytes.utf8("bridge")); }
                func slice(editor) { editor.files.range("notes", "one.txt", 1, 3); }
                func copyNote(editor) { editor.files.copy("notes", "one.txt", "two.txt"); }
                func moveNote(editor) { editor.files.move("notes", "two.txt", "three.txt"); }
                func deleteNote(editor) { editor.files.remove("notes", "three.txt"); }
                func link(editor) { editor.files.writeText("notes", "other/escape", "bad"); }
                func onSystemEvent(editor, reply) {
                    status = reply["status"];
                    if (status == "failed") { status = reply["code"]; return; }
                    if (reply["operation"] == "files.range") { status = editor.bytes.text(reply["payload"]); }
                }
            }
            """
        let ui = """
            format: ada.ui
            schemaVersion: 1
            inputs:
              - {name: status, type: string, defaultValue: idle}
            actions:
              - {name: write}
              - {name: edit}
              - {name: slice}
              - {name: copyNote}
              - {name: moveNote}
              - {name: deleteNote}
              - {name: link}
            root:
              id: main
              type: Text
              arguments:
                text: {binding: status}
            """
        let id = try test.install(["plugin.json": manifest, "Sources/Files.ada": source, "Sources/Panel.ui": ui])
        let panel = try await test.enable(id)
        func act(_ name: String, _ expected: String) async throws {
            panel.session.context.set("status", to: .string(""))
            panel.session.context.perform(name)
            try await test.wait(panel, for: expected)
        }
        try await act("write", "completed")
        try await act("write", "exists")
        let file = folder.appendingPathComponent("one.txt")
        let document = EditorTextDocument(
            id: "one", title: "one.txt", relativePath: "Notes/one.txt", absolutePath: file.path, language: .ada, content: "dirty", lastSavedContent: "hello"
        )
        test.editor.workbench.open(.text(document))
        try await act("edit", "inUse")
        #expect(try String(contentsOf: file, encoding: .utf8) == "hello")
        test.editor.workbench.openDocuments = []
        var external = document
        external.relativePath = "one.txt"
        let secondWindow = EditorWorkbenchViewModel(openDocuments: [.text(external)])
        try await act("edit", "inUse")
        #expect(try String(contentsOf: file, encoding: .utf8) == "hello")
        secondWindow.openDocuments = []
        try await act("edit", "completed")
        try await act("slice", "rid")
        try await act("copyNote", "completed")
        try await act("moveNote", "completed")
        #expect(try String(contentsOf: folder.appendingPathComponent("three.txt"), encoding: .utf8) == "bridge")
        try await act("deleteNote", "completed")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["one.txt"])
        let alias = folder.appendingPathComponent("other")
        #if os(Windows)
        // Directory junctions exercise reparse-point handling even without symlink privileges.
        let junction = Process()
        junction.executableURL = SystemPluginTestProject.python
        let makeJunction = "import _winapi, os, sys; _winapi.CreateJunction(*map(os.path.normpath,sys.argv[1:]))"
        junction.arguments = ["-c", makeJunction, test.output.path, alias.path]
        try junction.run()
        junction.waitUntilExit()
        try #require(junction.terminationStatus == 0)
        #else
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: test.output)
        #endif
        try await act("link", "denied")
        #expect(try FileManager.default.contentsOfDirectory(atPath: test.output.path).isEmpty)
    }
}
