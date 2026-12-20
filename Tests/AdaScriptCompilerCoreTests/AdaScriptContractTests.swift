import AdaScriptCompilerCore
import Testing

@Suite("Portable AdaScript contracts")
struct AdaScriptContractTests {
    private let rule = """
    @contracts
    @requires(health >= 0)
    @ensures(result >= 0)
    @ensures(result <= health)
    @pure
    @noAlloc
    func damage(health: Int, amount: Int) -> Int {
        if (amount <= 0) { return health; }
        if (amount >= health) { return 0; }
        return health - amount;
    }
    """

    @Test func verifiesCallsAndErasesConditions() async throws {
        let calls = """
        func hit(h: Int) -> Int {
            damage(-1, 2);
            damage(h, 2);
            if (h < 0) { return 0; }
            return damage(h, 2);
        }
        """
        let sources = [AdaScriptCompilerSource(path: "Hit.ada", source: rule + "\n" + calls)]
        let result = try await AdaScriptDraftAnalysis.analyze(sources: sources, mode: .dynamic)
        let findings = result.findings.filter { $0.category.hasPrefix("contract.") }
        #expect(findings.map(\.blocking) == [true, false])
        #expect(findings.map { $0.range?.start.line } == [12, 13])
        #expect(throws: (any Error).self) { try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:]) }
        let valid = try AdaScriptNativeSourceBuilder.prepare(sources: [.init(path: "Rules.ada", source: rule)], constructors: [:])
        #expect(valid.first?.source.contains("@") == false)
    }

    @Test func initializersLocalValuesAndNestedExits() {
        let source = rule + """

        var initial = damage(-1, 2);
        @ensures(result >= 0)
        func nested(flag: Bool) -> Int {
            while (flag) { return -1; }
            var invalid = -2;
            damage(invalid, 2);
            var valid = 3;
            damage(valid, 1);
            valid -= 5;
            damage(valid, 1);
            return 0;
        }
        """
        let findings = AdaScriptContractReport.analyze(sources: [.init(path: "Hit.ada", source: source)]).findings
        #expect(findings.filter(\.blocking).count == 3)
        #expect(findings.filter { !$0.blocking }.count == 1)
    }

    @Test func policyAndEffects() async throws {
        let source = rule.replacingOccurrences(of: "return health - amount;", with: "return -1;")
        let sources = [AdaScriptCompilerSource(path: "Hit.ada", source: source)]
        let report = AdaScriptContractReport.analyze(sources: sources)
        #expect(report.findings.contains { $0.blocking && $0.message.contains("@ensures") })
        #expect(AdaScriptContractReport.analyze(sources: sources, mode: .off).findings.isEmpty)
        let plain = source.replacingOccurrences(of: "@contracts", with: "")
        let project = AdaScriptContractReport.analyze(sources: [.init(path: "Rule.ada", source: plain)], mode: .project)
        #expect(project.findings.contains { $0.message.contains("@ensures") })
        let effects = """
        @contracts
        func allocate(n: Int) -> Int { var scratch = [n]; return n; }
        @noAlloc
        @pure
        func outer(n: Int) -> Int { global += n; return allocate(n); }
        @pure
        func recurse(n: Int) -> Int { return recurse(n); }
        """
        let facts = AdaScriptContractReport.analyze(sources: [.init(path: "Effects.ada", source: effects)])
        #expect(facts.findings.contains { $0.blocking && $0.message.contains("outer -> allocate") })
        #expect(facts.findings.contains { $0.blocking && $0.message.contains("global") })
        #expect(facts.findings.contains { !$0.blocking && $0.message.contains("recursive") })
    }

    @Test func importedRuleWithAliasAndUncertainOverflow() {
        let input = [
            AdaScriptCompilerSource(path: "Rules.ada", source: rule),
            AdaScriptCompilerSource(path: "Caller.ada", source: """
            @contracts
            import { damage as hurt } from "./Rules.ada";
            func call() -> Int { return hurt(9223372036854775807 + 1, 2); }
            """)
        ]
        let report = AdaScriptContractReport.analyze(sources: input)
        #expect(report.findings.map(\.category) == ["contract.unverified"])
        #expect(report.findings.first?.path == "Caller.ada")
    }
}
