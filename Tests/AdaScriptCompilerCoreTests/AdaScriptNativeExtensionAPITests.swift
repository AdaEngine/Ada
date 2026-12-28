import AdaScriptCompilerCore
import Foundation
import Testing

struct AdaScriptNativeExtensionAPITests {
    @Test func resolvesTwoNamespacedMethodsWithRequiredArgumentChecks() throws {
        let score = try declaration("ScoreTools", type: "int")
        let dialogue = try declaration("DialogueTools", type: "string")
        let source = AdaScriptCompilerSource(path: "Main.ada", source: """
            import { ScoreTools as Score } from "@example.score/api.ada";
            import { DialogueTools } from "@example.dialogue/api.ada";
            func run() {
                Score.value(5);
                DialogueTools.value("Ada");
                Score.value("wrong");
                DialogueTools.value();
            }
            """)
        let sources = try [source, score.module(packageID: "example.score"), dialogue.module(packageID: "example.dialogue")]
        let analysis = AdaScriptAnalyzer.analyze(
            sources: sources, nativeExtensions: ["example.score": score, "example.dialogue": dialogue]
        )
        let issues = analysis.enforcedTypeIssues(mode: .dynamic)
        #expect(issues.count == 2)
        #expect(issues.allSatisfy { $0.path == "Main.ada" && $0.isRequired })
        #expect(issues.contains { $0.message == "Argument 1 expects Int, got String" })
        #expect(issues.contains { $0.message == "value expects 1 arguments, got 0" })
    }

    @Test func rejectsUnsafeManifestIdentifiers() throws {
        #expect(throws: AdaScriptNativeExtensionAPI.Failure.self) {
            try declaration("Unsafe\"Export", type: "int")
        }
        #expect(!AdaScriptNativeExtensionAPI.isPackageID("example../score"))
        #expect(AdaScriptNativeExtensionAPI.isPackageID("example.score-tools"))
    }

    @Test func keepsNativeSignaturesSeparateFromAuthoredClassesWithTheSameName() throws {
        let score = try declaration("ScoreTools", type: "int")
        let main = AdaScriptCompilerSource(path: "Main.ada", source: """
            import { ScoreTools as Score } from "@example.score/api.ada";
            func run() { Score.value("wrong"); }
            """)
        let unrelated = AdaScriptCompilerSource(path: "Local.ada", source: """
            class ScoreTools {
                static func value(input: String) -> String { return input; }
            }
            """)
        let analysis = try AdaScriptAnalyzer.analyze(
            sources: [main, score.module(packageID: "example.score"), unrelated], nativeExtensions: ["example.score": score]
        )
        let issues = analysis.enforcedTypeIssues(mode: .dynamic)
        #expect(issues.map(\.message) == ["Argument 1 expects Int, got String"])
    }

    @Test func validatesNativeCallsInsideInitializers() throws {
        let score = try declaration("ScoreTools", type: "int")
        let source = AdaScriptCompilerSource(path: "Main.ada", source: """
            import { ScoreTools as Score } from "@example.score/api.ada";
            var globalValue = Score.value("wrong");
            class Character {
                var memberValue = Score.value("wrong");
                func run() {
                    var localValue = Score.value("wrong");
                }
            }
            """)
        let analysis = try AdaScriptAnalyzer.analyze(
            sources: [source, score.module(packageID: "example.score")], nativeExtensions: ["example.score": score]
        )
        let issues = analysis.enforcedTypeIssues(mode: .dynamic)
        #expect(issues.count == 3)
        #expect(issues.allSatisfy { $0.message == "Argument 1 expects Int, got String" })
    }

    private func declaration(_ namespace: String, type: String) throws -> AdaScriptNativeExtensionAPI {
        try AdaScriptNativeExtensionAPI.decode(Data("""
            { "revision": 1, "namespace": "\(namespace)", "methods": [
                { "name": "value", "parameters": [{ "name": "input", "type": "\(type)" }], "result": "\(type)" }
            ] }
            """.utf8))
    }
}
