import Foundation
import Testing

@testable import AdaEditor

@Suite("Desktop plugin networking", .serialized)
@MainActor
struct SystemPluginNetworkTests {
    private func localPort(_ project: SystemPluginTestProject) throws -> String {
        let line = try project.fixture("model_server.py", arguments: ["--port", "0"])
        return try #require(line.split(separator: ":").last.map(String.init))
    }

    @Test func installStreamSaveReopenCancelAndUpdate() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let port = try localPort(test)
        let changes = [("11434", port)]
        let id = try test.install("ModelNotes", changes: changes)
        test.host.enable(id)
        let first = try #require(test.host.permissionRequest)
        test.host.approve(first.id)
        #expect(test.host.panels.isEmpty)
        test.host.cancelPermissionRequest(first.id)
        let original = try await test.enable(id, selecting: ["notes": test.output])
        let context = original.session.context
        context.set("model", to: .string("fixture"))
        context.set("prompt", to: .string("Как дела?"))
        context.perform("generate")
        try await test.wait(original, for: "Ready to save")
        #expect(context.value("answer")?.string == "Привет!")
        context.perform("save")
        try await test.wait(original, for: "Saved")
        let answer = test.output.appendingPathComponent("Model Notes/answer.txt")
        #expect(try String(contentsOf: answer, encoding: .utf8) == "Привет!")
        context.set("answer", to: .string(""))
        context.perform("openNote")
        try await test.wait(original, for: "Opened")
        #expect(context.value("answer")?.string == "Привет!")
        context.perform("listNotes")
        try await test.wait(original, for: "Files in Model Notes")
        #expect(context.value("notes")?.string == "answer.txt\n")
        context.set("model", to: .string("stall"))
        context.perform("generate")
        try await test.wait(original, for: "Generating…")
        try await Task.sleep(for: .milliseconds(150))
        context.perform("cancel")
        try await test.wait(original, for: "Cancelled", seconds: 1)
        #expect(context.value("prompt")?.string == "Как дела?")
        for (model, expected) in [("malformed", "Invalid model response"), ("error", "Model error"), ("fixture", "Ready to save")] {
            context.set("model", to: .string(model))
            context.perform("generate")
            try await test.wait(original, for: expected)
        }
        let updated = try test.install("ModelNotes", changes: changes + [("1.0.0", "1.1.0"), ("\"response\"", "\"answer\"")])
        #expect(updated == id)
        #expect(original.isRetired)
        #expect(test.host.panels.isEmpty)
        let next = try await test.enable(id, selecting: ["notes": test.output])
        next.session.context.set("model", to: .string("alternate"))
        next.session.context.set("prompt", to: .string("Again"))
        next.session.context.perform("generate")
        try await test.wait(next, for: "Ready to save")
        #expect(next.session.context.value("answer")?.string == "Привет!")
    }

    @Test func downloadRangeRevalidationAndPolicy() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let port = try localPort(test)
        let manifest = """
            {"version":3,"id":"sample.download","actions":[],"system":{"entry":"Sources/Download.ada","kind":"panel",
            "roots":[{"id":"out","kind":"folder","access":["read","write"]}],
            "endpoints":[
            {"id":"slow","method":"GET","operation":"download","url":"http://127.0.0.1:\(port)/slow"},
            {"id":"changed","method":"GET","operation":"download","url":"http://127.0.0.1:\(port)/changed"},
            {"id":"redirect","method":"GET","operation":"getText","url":"http://127.0.0.1:\(port)/redirect"}]}}
            """
        let source = """
            @tool(id: "sample.download", api: 5, platforms: ["windows","macos","linux"],
                  permissions: ["network","workspace.read","workspace.write"])
            class Download {
                @export var status = "idle";
                var target;
                var paused = false;
                func activate(editor) { editor.addPanel(id: "main", title: "Test", location: "right", ui: "Panel.ui"); }
                func fetch(editor) { paused = false; target = editor.network.download("slow", "out", "all.bin", null); }
                func different(editor) { paused = false; target = editor.network.download("changed", "out", "bad.bin", null); }
                func redirect(editor) { target = editor.network.getText("redirect", null); }
                func invalid(editor) { target = editor.network.getBytes("redirect", null); }
                func onSystemEvent(editor, reply) {
                    if (reply["ticket"] != target) { return; }
                    var state = reply["status"];
                    if (state == "progress" && !paused) {
                        paused = true;
                        editor.network.pause(target);
                    } else if (state == "paused") {
                        status = "paused";
                        editor.network.resume(target);
                    } else if (state == "failed") {
                        status = reply["code"];
                    } else if (state == "completed") {
                        if (reply["operation"] == "network.download") {
                            target = editor.files.read("out", "all.bin");
                        } else {
                            var data = reply["payload"];
                            var i = 0;
                            while (i < 256) {
                                if (editor.bytes.read(data, i, 1, "le") != i) { status = "corrupt"; return; }
                                i += 1;
                            }
                            status = "verified";
                        }
                    }
                }
            }
            """
        let panel = Self.panel(["fetch", "different", "redirect", "invalid"])
        let id = try test.install(["plugin.json": manifest, "Sources/Download.ada": source, "Sources/Panel.ui": panel])
        let tool = try await test.enable(id, selecting: ["out": test.output])
        for (command, result) in [("fetch", "verified"), ("different", "mismatch"), ("redirect", "denied"), ("invalid", "denied")] {
            tool.session.context.set("status", to: .string(""))
            tool.session.context.perform(command)
            try await test.wait(tool, for: result)
        }
        #expect(try Data(contentsOf: test.output.appendingPathComponent("all.bin")) == Data((0...255).map(UInt8.init)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: test.output.path) == ["all.bin"])
    }

    private static func panel(_ actions: [String]) -> String {
        """
        format: ada.ui
        schemaVersion: 1
        inputs:
          - {name: status, type: string, defaultValue: idle}
        actions:
        \(actions.map { "  - {name: " + $0 + "}" }.joined(separator: "\n"))
        root:
          id: main
          type: Text
          arguments:
            text: {binding: status}
        """
    }
}
