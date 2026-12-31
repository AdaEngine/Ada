import AdaScriptCompilerCore
import AdaScripting
import Foundation
import Testing

@Suite("Model Notes package", .serialized)
@MainActor
struct SystemPluginModelTests {
    @Test func modelAuthorCanChangeTheWireFormatWithoutChangingTheEditor() throws {
        for key in ["response", "answer"] {
            let runtime = try makeRuntime(key: key)
            defer { runtime.deactivate() }
            let ticket = try generate(runtime)
            let json = "{\"" + key + "\":\"Привет\",\"done\":false}\n{\"done\":true}\n"
            let bytes = Data(json.utf8)
            let split = try #require(bytes.firstIndex(of: 0xd0)) + 1
            for chunk in [bytes.prefix(split), bytes.dropFirst(split)] {
                try runtime.deliverSystemEvent(.init(ticket: ticket, status: .data, payload: .bytes(chunk)))
            }
            #expect(runtime.values["answer"] == .string("Привет"))
            try runtime.deliverSystemEvent(.init(ticket: ticket, status: .completed))
            _ = try runtime.perform("save", inputs: [:], scene: nil)
            let folder = try #require(runtime.takeSystemRequests().first)
            #expect(folder.operation == "files.mkdir")
            let mkdir = try #require(folder.ticket)
            try runtime.deliverSystemEvent(.init(ticket: mkdir, status: .completed))
            let write = try #require(runtime.takeSystemRequests().first)
            #expect(write.operation == "files.writeText")
            #expect(write.arguments.last == .string("Привет"))
        }
    }

    @Test func lateDataCannotReplaceANewerAnswer() throws {
        let runtime = try makeRuntime(key: "response")
        defer { runtime.deactivate() }
        let first = try generate(runtime)
        _ = try runtime.perform("cancel", inputs: [:], scene: nil)
        #expect(runtime.takeSystemRequests().first?.arguments == [.ticket(first)])
        let second = try generate(runtime)
        let old = Data("{\"response\":\"late\",\"done\":true}\n".utf8)
        try runtime.deliverSystemEvent(.init(ticket: first, status: .data, payload: .bytes(old)))
        #expect(runtime.values["answer"] == .string(""))
        try runtime.deliverSystemEvent(.init(ticket: second, status: .data, payload: .bytes(Data("{bad}\n".utf8))))
        #expect(runtime.values["status"] == .string("Invalid model response"))
        #expect(runtime.values["prompt"] == .string("Hello"))
    }

    private func generate(_ runtime: AdaScriptToolRuntime) throws -> UUID {
        _ = try runtime.perform("generate", inputs: ["model": .string("local"), "prompt": .string("Hello")], scene: nil)
        let request = try #require(runtime.takeSystemRequests().first)
        #expect(request.operation == "network.streamJSON")
        #expect(request.arguments == [
            .string("local-model"), .object(["model": .string("local"), "prompt": .string("Hello"), "stream": .bool(true)]), .null
        ])
        return try #require(request.ticket)
    }

    private func makeRuntime(key: String) throws -> AdaScriptToolRuntime {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Editor/Documentation/Examples/StudioTools/ModelNotes/Sources/ModelNotes.ada")
        let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "\"response\"", with: "\"\(key)\"")
        let source = AdaScriptSource(path: "Sources/ModelNotes.ada", source: text)
        #expect(AdaScriptAnalyzer.analyze(sources: [source]).typeIssues.isEmpty)
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [source]).first)
        let runtime = try AdaScriptToolRuntime(sources: [source], schema: schema, grantedPermissions: schema.permissions)
        try runtime.activate()
        return runtime
    }
}
