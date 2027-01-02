import Foundation
import Testing

@testable import AdaEditor

@Suite("Chat Notes local inference", .serialized)
@MainActor
struct SystemPluginChatLiveTests {
    /// Opt in with an already running local server. No user prompt or project data.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_STUDIO_TEST_CHAT_PORT"] != nil))
    func installPromptSaveAndReopen() async throws {
        let options = ProcessInfo.processInfo.environment
        let port = try #require(options["ADA_STUDIO_TEST_CHAT_PORT"].flatMap(UInt16.init))
        let model = options["ADA_STUDIO_TEST_CHAT_MODEL"] ?? "local-writer"
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let id = try test.install("ModelNotesChat", changes: [(":1234/", ":\(port)/")])
        let panel = try await test.enable(id, selecting: ["notes": test.output])
        let context = panel.session.context
        context.set("model", to: .string(model))
        context.set("prompt", to: .string("Give a two-word name for a small bridge lit by fireflies. Return only the name."))
        context.perform("generate")
        try await test.wait(panel, for: "Ready to save", seconds: 100)
        let answer = try #require(context.value("answer")?.string)
        try #require(!answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        context.perform("save")
        try await test.wait(panel, for: "Saved")
        context.set("answer", to: .string(""))
        context.perform("openNote")
        try await test.wait(panel, for: "Opened")
        #expect(context.value("answer")?.string == answer)
        let bytes = try Data(contentsOf: test.output.appendingPathComponent("answer.txt"))
        #expect(bytes == Data(answer.utf8))
        if let location = options["ADA_STUDIO_TEST_CHAT_OUTPUT"] {
            try bytes.write(to: URL(fileURLWithPath: location), options: .withoutOverwriting)
        }
    }
}
