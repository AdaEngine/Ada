@testable import AdaScriptCompilerCore
import Testing

@Suite
struct AdaScriptAvailabilityTests {
    private let older = AdaScriptBuildContext(
        target: .init(platform: .iOS, osVersion: .init(18), engineVersion: .init(2), host: .studio(version: .init(2)))
    )

    private func analyze(_ text: String, context: AdaScriptBuildContext? = nil) -> AdaScriptModuleAnalysis {
        AdaScriptAnalyzer.analyze(sources: [.init(path: "Caller.ada", source: text)], context: context ?? older)
    }

    @Test
    func minimumIsEnforcedIndependentlyOfStrictness() throws {
        let code = """
        @available(AdaEngine, 2.1, *)
        func newAPI() { return 1; }

        func call() { return newAPI(); }
        """
        let result = analyze(code)
        let issue = try #require(result.conditionDiagnostics.first)
        #expect(issue.path == "Caller.ada")
        #expect(issue.range.start == .init(line: 3, utf16Column: 21))
        #expect(issue.severity == .error)
        #expect(issue.message.contains("newAPI"))
        #expect(issue.message.contains("#available(AdaEngine, 2.1, *)"))
        for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
            #expect(throws: AdaScriptConditionDiagnostic.self) { try result.requireValidTypes(mode: mode) }
        }
        let current = AdaScriptBuildContext(target: .init(engineVersion: .init(2, 1)))
        #expect(analyze(code, context: current).conditionDiagnostics.isEmpty)
    }

    @Test
    func resolvedImportsAndTypedReceiversOnly() throws {
        let methods = AdaScriptCompilerSource(path: "Libraries/demo/API.ada", source: """
        @deprecated(message: "Try newAPI instead", renamed: "newAPI")
        func oldAPI() { return 1; }
        class Adapter {
            @available(AdaStudio, 2.1, *)
            func inspectSelection() { return 2; }
            @deprecated
            func inspect() { return 1; }
            @deprecated(renamed: "create")
            static func make() { return Adapter(); }
        }
        """)
        let caller = AdaScriptCompilerSource(path: "Caller.ada", source: """
        import { Adapter, oldAPI as legacy } from "@demo/API.ada";
        import * as API from "@demo/API.ada";
        class Another { func inspect() { return 4; } }
        func inspectWith(adapter: Adapter, other: Another, untyped) {
            if #available(AdaStudio, 2.1, *) { return adapter.inspectSelection(); }
            other.inspect();
            untyped.inspect();
            Adapter.make();
            legacy();
            API.oldAPI();
            // legacy();
            #if OFF
            adapter.inspect();
            #endif
            return adapter.inspect();
        }
        func local(legacy) { return legacy(); }
        """)
        let result = AdaScriptAnalyzer.analyze(sources: [caller, methods], context: older)
        let issues = result.conditionDiagnostics.sorted { $0.range.start.line < $1.range.start.line }
        #expect(issues.map(\.range.start.line) == [7, 8, 9, 14])
        #expect(issues.allSatisfy { $0.severity == .warning && $0.path == caller.path })
        let issue = try #require(issues.first { $0.range.start.line == 8 })
        #expect(issue.range.start.utf16Column == 4)
        #expect(issue.message.contains("oldAPI"))
        #expect(issue.message.contains("Try newAPI instead"))
        #expect(issue.message.contains("newAPI"))
        #expect(issues.first?.message.contains("create") == true)
        try result.requireValidTypes(mode: .strict)
    }

    @Test
    func pathMustGuaranteeTheMinimum() {
        let definition = """
        @available(AdaStudio, 2.1, *)
        func changed() { return 1; }

        """
        let guardText = "#available(AdaStudio, 2.1, *)"
        for good in [
            "if \(guardText) { return changed(); }",
            "if (flag && #available(AdaStudio, 2.10, *)) { return changed(); }",
            "if (flag and \(guardText)) { return changed(); }",
            "if (not \(guardText) or !flag) { return 0; } return changed();",
            "if (flag && \(guardText) or #available(AdaStudio, 3, *)) { return changed(); }",
            "if (!\(guardText)) { return 0; } return changed();",
            "if (!\(guardText)) return 0; return changed();",
            "if (!!\(guardText)) { return changed(); }",
            "if (!\(guardText)) { return 0; } else { return changed(); }"
        ] {
            let code = definition + "func use(flag) { \(good) }"
            #expect(analyze(code).conditionDiagnostics.isEmpty, Comment(rawValue: good))
        }
        for bad in [
            "return changed();",
            "if (#available(AdaStudio, 2, *)) { return changed(); }",
            "if (#available(AdaEngine, 2.1, *)) { return changed(); }",
            "if (flag || \(guardText)) { return changed(); }",
            "if (flag or true && \(guardText)) { return changed(); }",
            "if (\(guardText) && true or flag) { return changed(); }",
            "if (!\(guardText) and flag || false) { return 0; } return changed();",
            "if (\(guardText)) { return 0; } else { return changed(); }",
            "if (!\(guardText)) { if (flag) { return 0; } } return changed();",
            "if (\(guardText) && changed()) { return 1; }",
            "if (!\(guardText) && flag) { return 0; } return changed();",
            "if (flag) { if (!\(guardText)) { return 0; } } return changed();"
        ] {
            let code = definition + "func use(flag) { \(bad) }"
            #expect(analyze(code).conditionDiagnostics.filter { $0.severity == .error }.count == 1, Comment(rawValue: bad))
        }
        let caller = "func wrapper() { return changed(); }"
        #expect(analyze(definition + "@available(AdaStudio, 2.1.1, *)\n" + caller).conditionDiagnostics.isEmpty)
        #expect(analyze(definition + "@available(AdaStudio, 2.0, *)\n" + caller).conditionDiagnostics.count == 1)
    }

    @Test
    func conjunctionOfRequirementsAndDeprecation() throws {
        let code = """
        @available(iOS, 27, *)
        @available(AdaEngine, 2.1, *)
        @deprecated(message: "Use latest")
        func previous() { return 1; }
        func call() { if #available(iOS, 27, *) { return previous(); } }
        """
        let issues = analyze(code).conditionDiagnostics
        #expect(issues.first?.severity == .error)
        #expect(issues.first?.message.contains("AdaEngine") == true)
        let other = AdaScriptBuildContext(target: .init(platform: .android, engineVersion: .init(2, 1)))
        #expect(analyze(code, context: other).conditionDiagnostics.map(\.severity) == [.warning])
        let draft = try AdaScriptDraftAnalysis.analyzeSerial(sources: [.init(path: "Caller.ada", source: code)], mode: .strict, context: other)
        #expect(draft.findings.filter { $0.message.contains("Use latest") && !$0.blocking }.count == 1)
        #expect(!draft.findings.contains { $0.blocking })
    }

    @Test
    func invalidAttributesFailAtTheirDeclaration() {
        for code in [
            "@available(AdaEngine, 2.1) func f() {}",
            "@available(AdaEngine, 1, *) @available(AdaEngine, 2, *) func f() {}",
            "@available(Windows, 2, *) func f() {}",
            "@available(AdaStudio, 2..1, *) func f() {}",
            "@available(AdaEngine, 2, *) class X {}",
            "@deprecated var x = 1;",
            "@deprecated @deprecated func f() {}",
            "@deprecated() func f() {}",
            "@deprecated(message: \"\") func f() {}",
            "@deprecated(message: \"a\", message: \"b\") func f() {}",
            "@deprecated(reason: \"a\") func f() {}",
            "@deprecated(\"a\") func f() {}",
            "@deprecated(renamed: 4) func f() {}",
            "@deprecated(message: true) func f() {}"
        ] {
            let issues = analyze("\n  " + code).conditionDiagnostics
            #expect(issues.contains { $0.severity == .error && $0.range.start.line == 1 }, Comment(rawValue: code))
        }
    }

    @Test
    func invalidRuntimePredicatesArePositioned() {
        for predicate in ["#os(Mac)", "#available(iOS, 27)", "#available(AdaStudio)", "#available(Web, 2, *)"] {
            let issues = analyze("func f() { var x = \"🧩\"; if " + predicate + " { return x; } }").conditionDiagnostics
            #expect(issues.contains { $0.severity == .error && $0.range.start.utf16Column >= 28 }, Comment(rawValue: predicate))
        }
    }

    @Test
    func onlyUnconditionalExitsProveTheGuardInTheRestOfTheBlock() {
        let header = """
        @available(AdaStudio, 2.1, *)
        func changed() { return 1; }
        func trace() {}

        """
        let predicate = "#available(AdaStudio, 2.1, *)"
        for valid in [
            "if (!\(predicate)) { trace(); return 0; } return changed();",
            "if (!\(predicate)) { if (flag) { trace(); } return 0; } return changed();",
            "if (!\(predicate)) { return 0; } else if (flag) { return changed(); } return changed();",
            "if (!\(predicate)) { trace(); } else if (flag) { return changed(); } return 0;",
            "if \(predicate) { trace(); } else { return 0; } return changed();",
            "if (!\(predicate) || !flag) { trace(); return 0; } return changed();"
        ] {
            let code = header + "func use(flag) { \(valid) }"
            #expect(analyze(code).conditionDiagnostics.isEmpty, Comment(rawValue: valid))
        }
        for unsafe in [
            "if (!\(predicate)) { trace(); if (flag) return 0; } return changed();",
            "if (!\(predicate)) { trace(); if (flag) { return 0; } } return changed();",
            "if (flag) if (!\(predicate)) return 0; return changed();",
            "if (flag) { trace(); } else if (!\(predicate)) { return 0; } return changed();",
            "if (flag ? true : flag && \(predicate)) { return changed(); } return 0;",
            "if (!\(predicate)) { trace(); } else if (flag) { trace(); } return changed();"
        ] {
            let code = header + "func use(flag) { \(unsafe) }"
            #expect(analyze(code).conditionDiagnostics.filter { $0.severity == .error }.count == 1, Comment(rawValue: unsafe))
        }
    }

    @Test
    func explicitAndGroupedReceiversKeepTheirCallableContracts() throws {
        let header = """
        class Adapter {
            @available(AdaEngine, 2.1, *) @deprecated(renamed: "current")
            func inspect() { return 1; }
            @deprecated static func old() { return 2; }
        }
        class Other { func inspect() { return 3; } }
        func other(value: Adapter) -> Other { return Other(); }

        """
        for body in [
            "var a: Adapter = Adapter(); a = Adapter(); return a.inspect();",
            "return (input).inspect();",
            "return ((input)).inspect();",
            "return (Adapter()).inspect();",
            "var a = (input); return a.inspect();"
        ] {
            let code = header + "func run(input: Adapter) { \(body) }"
            let analysis = analyze(code)
            let issues = analysis.conditionDiagnostics
            #expect(issues.map(\.severity) == [.error, .warning], Comment(rawValue: body))
            #expect(issues.last?.message.contains("current") == true, Comment(rawValue: body))
            #expect(issues.first?.range == issues.last?.range)
            for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                #expect(throws: AdaScriptConditionDiagnostic.self) { try analysis.requireValidTypes(mode: mode) }
            }
        }
        let scoped = header + """
        func check(input: Adapter, unknown, flag) {
            var a = Adapter(); a = unknown;
            a.inspect();
            (unknown).inspect();
            (other(input)).inspect();
            (flag ? unknown : input).inspect();
            (Adapter).old();
            if #available(AdaEngine, 2.1, *) { return (input).inspect(); }
        }
        """
        let findings = analyze(scoped).conditionDiagnostics
        #expect(findings.map(\.severity) == [.warning, .warning])
        #expect(findings.map(\.range.start.line) == [13, 14])
    }

    @Test
    func interpolationChecksResolvedUsesAndKeepsLiteralText() throws {
        let header = #"""
        class Adapter {
            @available(AdaEngine, 2.1, *) @deprecated(renamed: "current")
            func inspect() { return 1; }
        }
        func run(adapter: Adapter) {

        """#
        let body = #"""
            var text = "📦 \(adapter.inspect())";
            return "\\(adapter.inspect()) #os(NoSuchOS) \(adapter.inspect())";
        }
        """#
        let analysis = analyze(header + body)
        let issues = analysis.conditionDiagnostics
        #expect(issues.map(\.severity) == [.error, .warning, .error, .warning])
        #expect(issues.map(\.range.start.line) == [5, 5, 6, 6])
        #expect(issues.first?.range.start.utf16Column == #"    var text = "📦 \(adapter."#.utf16.count)
        #expect(issues.last?.range.start.utf16Column == #"    return "\\(adapter.inspect()) #os(NoSuchOS) \(adapter."#.utf16.count)
        for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
            #expect(throws: AdaScriptConditionDiagnostic.self) { try analysis.requireValidTypes(mode: mode) }
        }
        let guarded = header + #"""
            if #available(AdaEngine, 2.1, *) { return '📦 \(adapter.inspect())'; }
            return "text \(1 + (1 + 1))";
        }
        """#
        #expect(analyze(guarded).conditionDiagnostics.map(\.severity) == [.warning])
        let invalid = analyze(#"func test() { return "📦 \(#os(NoSuchOS))"; }"#)
        #expect(invalid.conditionDiagnostics.first?.range.start.utf16Column == #"func test() { return "📦 \(#os("#.utf16.count)
    }

    @Test
    func onlyExecutableInterpolationRequiresTheVM() throws {
        let text = #"""
        func label() { return "plain #os(Web) \\(#os(Invalid)) \(#os(iOS)) \(#available(AdaEngine, 2.1, *))"; }
        """#
        let literal = #"func label() { return "plain #os(Web) \\(#os(Invalid))"; }"#
        func needsVM(_ source: String) -> Bool {
            AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: [.init(path: "Label.ada", source: source)], context: older)
        }
        #expect(needsVM(text))
        #expect(!needsVM(literal))
        #expect(!needsVM("#if INACTIVE\n" + text + "\n#endif\n" + literal))
        let lowered = try AdaScriptAvailability.lower(source: text, path: "Label.ada", execution: .interpreted(older.target))
        #expect(lowered.contains(#"plain #os(Web) \\(#os(Invalid))"#))
        #expect(!lowered.contains("#os(iOS)"))
        #expect(!lowered.contains("#available"))
    }

    @Test
    func interpolationChecksAndRewritesImportedAliases() throws {
        let api = AdaScriptCompilerSource(path: "API.ada", source: """
        @available(AdaEngine, 2.1, *) @deprecated func inspect() { return 1; }
        """)
        let caller = AdaScriptCompilerSource(path: "Caller.ada", source: #"""
        import { inspect as old } from "./API";
        import * as Kit from "./API";
        func probe() {
            if #available(AdaEngine, 2.1, *) { return "🐣 \(old()) \(Kit.inspect())"; }
            return "old() Kit.inspect() \\(old())";
        }
        """#)
        let result = AdaScriptAnalyzer.analyze(sources: [caller, api], context: older)
        #expect(result.conditionDiagnostics.map(\.severity) == [.warning, .warning])
        #expect(result.conditionDiagnostics.allSatisfy { $0.path == caller.path && $0.range.start.line == 3 })
        let tree = AdaScriptSyntax.parse(source: caller.source, path: caller.path, context: older)
        let output = AdaScriptImportLowering.lower(source: caller.source, tree: tree)
        #expect(output.contains(#""🐣 \(inspect()) \(inspect())""#))
        #expect(output.contains(#""old() Kit.inspect() \\(old())""#))
    }

    @Test
    func aConflictingAssignmentDoesNotDiagnoseAnUnrelatedAPI() {
        let code = """
        class Old { @available(AdaStudio, 2.1, *) @deprecated func inspect() {} }
        class Other { func inspect() {} }
        func run() {
            var a: Old = Old();
            a = Other();
            a.inspect();
        }
        """
        #expect(analyze(code).conditionDiagnostics.isEmpty)
    }

    @Test
    func conflictingWritesKeepEarlierLocalAndParameterUses() {
        let definitions = """
        class Old { @available(AdaEngine, 2.1, *) func inspect() {} }
        class Other { func inspect() {} }
        class Legacy { @deprecated func inspect() {} }
        """ + "\n"
        let older = AdaScriptBuildContext(target: .init(engineVersion: .init(2)))
        for body in [
            "func run() { var value: Old = Old(); var result = value.inspect(); value = Other(); return result; }",
            "func run(value: Old) { value.inspect(); value = Other(); value.inspect(); }"
        ] {
            #expect(analyze(definitions + body, context: older).conditionDiagnostics.map(\.severity) == [.error], Comment(rawValue: body))
        }
        let deprecated = "func run(value: Legacy) { value.inspect(); value = Other(); value.inspect(); }"
        #expect(analyze(definitions + deprecated, context: older).conditionDiagnostics.map(\.severity) == [.warning])
        for body in [
            "func run(value: Old) { value = Other(); value.inspect(); }",
            "func run(value: Old) { func later() { value.inspect(); } value = Other(); later(); }",
            "func run(value: Old, flag) { while (flag) { value.inspect(); value = Other(); } }",
            "func run(value: Old, flag) { if (flag) value = Other(); value.inspect(); }",
            "func run(a: Old, b: Old) { a = Other(); b = a; b.inspect(); }"
        ] {
            #expect(analyze(definitions + body, context: older).conditionDiagnostics.isEmpty, Comment(rawValue: body))
        }
    }
}
