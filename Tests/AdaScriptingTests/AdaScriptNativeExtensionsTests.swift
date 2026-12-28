#if os(Windows) && arch(x86_64)
import AdaScriptCompilerCore
import AdaScripting
import Foundation
import Testing

@Suite("Native extension Windows DLLs")
struct AdaScriptNativeExtensionsTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"] != nil))
    func twoDLLsExecuteThroughTheSameGravityVM() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"])
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let score = try api("ScoreTools", type: "int")
        let dialogue = try api("DialogueTools", type: "string")
        let session = try AdaScriptNativeExtensionSession.start([
            .init(id: "example.score-tools", api: score, library: root.appendingPathComponent("score-tools.dll")),
            .init(id: "example.dialogue-tools", api: dialogue, library: root.appendingPathComponent("dialogue-tools.dll"))
        ])
        defer { session.shutdown() }
        let script = AdaScriptSource(path: "Main.ada", source: """
            import { ScoreTools as Score } from "@example.score-tools/api.ada";
            import { DialogueTools } from "@example.dialogue-tools/api.ada";
            @test func nativeExtensions() {
                expectEqual(Score.value(5), 15);
                expectEqual(DialogueTools.value("Ada"), "Hello, Ada");
            }
            """)
        let plugin = try AdaScriptPlugin(
            sources: [script, score.module(packageID: "example.score-tools"), dialogue.module(packageID: "example.dialogue-tools")],
            name: "NativeExtensionFixture",
            includeTests: true,
            nativeExtensions: session
        )
        let results = plugin.runTests()
        #expect(results.count == 1)
        #expect(results.first?.outcome == .passed, "\(results.first?.diagnostics ?? [])")
    }

    private func api(_ name: String, type: String) throws -> AdaScriptNativeExtensionAPI {
        try AdaScriptNativeExtensionAPI.decode(Data("""
            { "revision": 1, "namespace": "\(name)", "methods": [
                { "name": "value", "parameters": [{ "name": "value", "type": "\(type)" }], "result": "\(type)" }
            ] }
            """.utf8))
    }
}
#endif
