import AdaScriptCompilerCore
import Foundation
import Testing

@Suite("AdaScript draft analysis")
struct AdaScriptDraftTests {
    @Test func ambiguousSourceIdentityMustNotProduceAgentFacts() {
        let sources = [
            AdaScriptCompilerSource(path: "Rules.ada", source: "func rule() { return 1; }"),
            AdaScriptCompilerSource(path: "./Rules.ada", source: "func rule() { return 2; }"),
        ]
        #expect(throws: AdaScriptModuleError.duplicateSourcePath("Rules.ada")) {
            try AdaScriptAgentSchemaCatalog.encoded(sources: sources)
        }
    }

    @Test func reportsCrossFileTypesAndRechecksDependencies() async throws {
        let call = AdaScriptCompilerSource(path: "Use.ada", source: """
            import { damage } from "./Rules.ada";
            func check() { return damage(5, "two"); }
            """)
        let rule = AdaScriptCompilerSource(path: "Rules.ada", source: "func damage(h: Int, n: Int) -> Int { return h - n; }")
        let baseline = try await AdaScriptDraftAnalysis.analyze(sources: [call, rule], mode: .dynamic)
        let issue = try #require(baseline.findings.first { $0.category == "type.argumentType" })
        #expect(issue.path == "Use.ada")
        #expect(issue.range?.start.line == 1)
        #expect(!issue.blocking)
        let strict = try await AdaScriptDraftAnalysis.analyze(sources: [rule, call], mode: .strict, previous: baseline)
        #expect(strict.findings.contains { $0.blocking && $0.category == issue.category })
        let fixed = AdaScriptCompilerSource(path: call.path, source: call.source.replacingOccurrences(of: "\"two\"", with: "2"))
        let repaired = try await AdaScriptDraftAnalysis.analyze(sources: [rule, fixed], mode: .strict, previous: strict)
        #expect(repaired.findings.isEmpty)
        let missing = try await AdaScriptDraftAnalysis.analyze(sources: [fixed], mode: .strict, previous: repaired)
        #expect(missing.findings.contains { $0.category == "import" && $0.blocking && $0.range != nil })
    }

    @Test func validateDuplicateSchemaAndOrder() throws {
        let sources = ["Zed", "Alpha"].map { name in
            AdaScriptCompilerSource(path: "\(name).ada", source: "@component(id: \"game.\(name)\") struct \(name) { @export var hp = 5; }")
        }
        let facts = try AdaScriptSchemaParser.runtimeMetadata(sources: sources)
        #expect(facts.schemas.map(\.name) == ["Alpha", "Zed"])
        #expect(try facts.schemas == AdaScriptSchemaParser.parse(sources: sources))
        #expect(throws: AdaScriptSchemaError.duplicateID("game.Alpha")) {
            try AdaScriptSchemaParser.runtimeMetadata(sources: sources + [sources[1]])
        }
    }

    @Test func parallelResultsMatchForOneHundredEdits() async throws {
        var previous: AdaScriptDraftAnalysis?
        for index in 0..<100 {
            let inputs = [
                AdaScriptCompilerSource(path: "Rules.ada", source: "func score() { return \(index); }"),
                AdaScriptCompilerSource(path: "Test.ada", source: "var x=\(index);"),
                AdaScriptCompilerSource(path: "Broken.ada", source: "func start() {"),
            ]
            let serial = try await AdaScriptDraftAnalysis.analyze(sources: inputs, mode: .dynamic, parallel: false)
            let current = try await AdaScriptDraftAnalysis.analyze(sources: inputs.reversed(), mode: .dynamic, previous: previous)
            #expect(serial.findings == current.findings)
            #expect(current.findings.contains { $0.category == "syntax" })
            previous = current
        }
    }

    @Test func incompleteSourcesAndImportsAreActionable() async throws {
        for text in ["/* /* */", "var title = \"unfinished", ""] {
            let input = AdaScriptCompilerSource(path: "Incomplete.ada", source: text)
            let result = try await AdaScriptDraftAnalysis.analyze(sources: [input], mode: .dynamic)
            #expect(result.findings.contains { $0.category == "syntax" })
        }
        let imports = AdaScriptCompilerSource(path: "Bad.ada", source: """
            import { a } from "wrong";
            import { b } from "./Missing.ada";
            """)
        let result = try await AdaScriptDraftAnalysis.analyze(sources: [imports], mode: .dynamic)
        let lines = result.findings.filter { $0.category == "import" }.compactMap { $0.range?.start.line }
        #expect(lines == [0, 1])
    }
}
