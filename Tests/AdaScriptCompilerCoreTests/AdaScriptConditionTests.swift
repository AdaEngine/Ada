@testable import AdaScriptCompilerCore
import Testing

@Suite
struct AdaScriptConditionTests {
    private func selection(_ text: String, _ context: AdaScriptBuildContext = .init()) throws -> AdaScriptConditionalCompilation {
        try AdaScriptConditionalCompilation(sources: [.init(path: "Scripts/Identity.ada", source: text)], context: context)
    }

    @Test
    func disabledDeclarationsAreInvisibleToDraftAndSchemaConsumers() async throws {
        let sources = [
            AdaScriptCompilerSource(path: "Types.ada", source: """
            #if INACTIVE
            @contracts
            @component(id: "game.Debug") struct Trace { @export var hp = 5; }
            @test func hidden() { fail("unexpected"); }
            func wrong() -> Int { return "type mismatch"; }
            func messy() { var x=1; }
            #endif
            func visible() { return 1; }
            """)
        ]
        let draft = try await AdaScriptDraftAnalysis.analyze(sources: sources, mode: .strict)
        #expect(draft.findings.isEmpty)
        #expect(draft.functions.map(\.name) == ["visible"])
        #expect(draft.metadata?.schemas.isEmpty == true)
        #expect(try AdaScriptSchemaParser.parse(sources: sources).isEmpty)
        #expect(AdaScriptContractReport.analyze(sources: sources).enabledPaths.isEmpty)
        #expect(AdaScriptAnalyzer.analyze(sources: sources).typeIssues.isEmpty)
        #expect(AdaScriptLinter.lint(source: sources[0].source).isEmpty)
        let graph = try AdaScriptModuleGraph(sources: sources)
        #expect(graph.modules["Types.ada"]?.tree.tests.isEmpty == true)
    }

    @Test
    func debugReleaseDebugAndIndependentFlags() throws {
        let text = """
        #if DEBUG || DEMO && (!OFF && !MISSING)
        trace
            #if DEMO // selection survives indentation
            trial
            #elseif DEBUG
            dev
            #endif
        #elseif RELEASE
        shipped
        #else
        never
        #endif
        #if !RELEASE && !DEBUG
        impossible
        #endif
        """
        for (configuration, defines, expected) in [
            (AdaScriptBuildContext.Configuration.debug, [], ["trace", "dev"]),
            (.release, [], ["shipped"]),
            (.release, ["DEMO", "DEMO"], ["trace", "trial"]),
            (.release, ["DEMO", "OFF"], ["shipped"]),
            (.debug, ["demo", "OFF"], ["trace", "dev"])
        ] {
            let code = try selection(text, .init(configuration: configuration, defines: defines)).sources[0].source
            #expect(code.split(whereSeparator: \.isWhitespace).map(String.init) == expected)
            #expect(code.count == text.count)
        }
        for name in ["", "9", "9TEST", "my.flag", "É", "DEBUG", "RELEASE", "os", "available"] {
            #expect(throws: AdaScriptConditionDiagnostic.self) { try self.selection("func a() {}", .init(defines: [name])) }
        }
    }

    @Test
    func everyDestinationUsesItsOwnIdentity() throws {
        let text = AdaScriptPlatform.allCases.map { "#if os(\($0.rawValue))\n\($0.rawValue)\n#endif" }.joined(separator: "\n")
        for os in AdaScriptPlatform.allCases {
            let code = try selection(text, .init(target: .init(platform: os))).sources[0].source
            #expect(code.split(whereSeparator: \.isWhitespace).map(String.init) == [os.rawValue])
        }
    }

    @Test
    func productReleasesStayIndependentAndTheStarOnlyAdmitsOtherPlatforms() throws {
        let text = """
        #if available(AdaEngine, 2.10, *)
        engine
        #endif
        #if available(AdaStudio, 2.1.0, *)
        studio
        #endif
        #if available(iOS, 27, *)
        modern
        #endif
        """
        let facts: [(AdaScriptEnvironment, [String], Int)] = [
            (.init(platform: .iOS, osVersion: .init(18), engineVersion: .init(2, 9), host: .studio(version: .init(2, 1))), ["studio"], 0),
            (.init(platform: .iOS, osVersion: .init(27), engineVersion: .init(2, 10)), ["engine", "modern"], 0),
            (.init(platform: .web, engineVersion: .init(3), host: .studio(version: .init(2, 0, 9))), ["engine", "modern"], 0),
            (.init(platform: .android, engineVersion: nil), ["modern"], 1),
            (.init(platform: .iOS, engineVersion: nil, host: .studio(version: nil)), [], 3)
        ]
        for (target, expected, warningCount) in facts {
            let result = try selection(text, .init(target: target))
            #expect(result.sources[0].source.split(whereSeparator: \.isWhitespace).map(String.init) == expected)
            #expect(result.warnings.count == warningCount)
            #expect(result.warnings.allSatisfy { $0.severity == .warning })
        }
    }

    @Test
    func stringsNestedCommentsAndOtherHashSyntaxKeepTheirPositions() throws {
        let original = "#!/bin/ada\r\n#include \"file\"\r\n/* outer /* inner */\r\n#if DEBUG\r\n*/\r\nvar s = \"#endif\";\r\n// #else\r\n"
        let text = original + "  #if OFF\r\n🧩\r\n  #endif\r\nfunc live() {}\r\n"
        let code = try selection(text).sources[0].source
        #expect(code.hasPrefix(original))
        #expect(code.hasSuffix("func live() {}\r\n"))
        #expect(code.filter(\.isNewline) == text.filter(\.isNewline))
        #expect(!code.contains("🧩"))
        let invalid = "// 🧩\r\n  #if os(iphone)\r\n#endif"
        do {
            _ = try selection(invalid)
            Issue.record("Expected an unknown platform")
        } catch let error as AdaScriptConditionDiagnostic {
            #expect(error.path == "Scripts/Identity.ada")
            #expect(error.range.start == .init(line: 1, utf16Column: 9))
        }
    }

    @Test
    func malformedGroupsEvenInDeadBranchesFailAtomically() {
        let samples = [
            "#else", "#endif", "#if A", "#if\n#endif", "#if A\n#else\n#else\n#endif",
            "#if A\n#else\n#elseif B\n#endif", "#if A\n#endif extra", "#if DEBUG & & RELEASE\n#endif",
            "#if OFF\n#if os(Unknown)\n#endif\n#endif", "#if A\n\"unterminated\n#endif",
            "#if A\n/* unterminated\n#endif", "#if available(iOS, 27)\n#endif",
            "#if available(Android, 14, *)\n#endif", "#if DEBUG || \n#endif",
            String(repeating: "#if OFF\n", count: 65) + String(repeating: "#endif\n", count: 65),
            "#if " + String(repeating: "!", count: 40) + "OFF\n#endif",
            "#if " + String(repeating: "X || ", count: 130) + "OFF\n#endif"
        ] + ["", "1.2.3.4", "2..1", "3.", "-1", "2e3", "2_0", "9999999999999999999999"].map {
            "#if available(AdaEngine, \($0), *)\n#endif"
        }
        for sample in samples {
            #expect(throws: AdaScriptConditionDiagnostic.self) { try self.selection(sample) }
        }
    }
    @Test
    func disabledImportsAndClassStateNeverReachTheBackend() throws {
        let sources = [
            AdaScriptCompilerSource(path: "Main.ada", source: """
            #if OPTIONAL_TRACE
            import { trace } from "./Missing.ada";
            class DebugMarker { static var value = "secret-marker"; }
            #else
            func label() { return "present"; }
            #endif
            """)
        ]
        #expect(!AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: sources))
        let graph = try AdaScriptModuleGraph(sources: sources)
        #expect(graph.modules["Main.ada"]?.tree.imports.isEmpty == true)
        let native = try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:])
        let source = try #require(native.first { $0.path == "Main.ada" }?.source)
        #expect(source.contains("present"))
        #expect(!source.contains("secret-marker"))
        #expect(!source.contains("DebugMarker"))
        #expect(!source.contains("#if"))
    }

    @Test
    func portableSelectionMatchesDirectCompilationAndCannotRegainDebug() throws {
        let input = AdaScriptCompilerSource(path: "Portable.ada", source: """
        #if DEBUG || available(AdaStudio, 0, *)
        privateOnly
        #elseif (os(iOS) && DEMO) || (DEBUG && os(Web))
            #if available(iOS, 27, *) || !DEMO
            modern
            #else
            old
            #endif
        #elseif !os(Web) && !available(AdaEngine, 2.10, *)
        compatibility
        #elseif os(Android) || RELEASE
        shipped
        #else
        never
        #endif
        """)
        let sender = AdaScriptBuildContext(configuration: .release, defines: ["DEMO"])
        let transfer = try AdaScriptConditionalCompilation.transfer(sources: [input], context: sender).sources
        for hidden in ["DEBUG", "RELEASE", "DEMO", "AdaStudio", "privateOnly", "never"] {
            #expect(!transfer[0].source.contains(hidden))
        }
        for platform in AdaScriptPlatform.allCases {
            for version in [AdaScriptVersion(1), .init(2, 10), .init(27)] {
                let target = AdaScriptEnvironment(platform: platform, osVersion: version, engineVersion: version)
                let direct = try selection(input.source, .init(configuration: .release, defines: ["DEMO"], target: target))
                let received = try selection(transfer[0].source, .init(configuration: .debug, target: target))
                #expect(received.sources[0].source.split(whereSeparator: \.isWhitespace) == direct.sources[0].source.split(whereSeparator: \.isWhitespace))
                #expect(received.sources[0].source.filter(\.isNewline) == input.source.filter(\.isNewline))
            }
        }
    }

    @Test
    func sharedTransferChecksIgnoreReceiverSpecificImportsAndKeepSharedErrors() throws {
        let library = AdaScriptCompilerSource(path: "Device.ada", source: """
        #if os(iOS)
        @available(iOS, 27, *) func adapter() { return 1; }
        #elseif os(Android)
        func adapter() { return 2; }
        #else
        import { desktop } from "./DesktopOnly";
        #endif
        @available(AdaStudio, 2.1, *) func toolOnly() { return 3; }
        """)
        func transfer(_ body: String, withLibrary: Bool = true) throws -> AdaScriptConditionalCompilation.Transfer {
            let code = AdaScriptCompilerSource(path: "Main.ada", source: body)
            return try AdaScriptConditionalCompilation.transfer(
                sources: withLibrary ? [library, code] : [code],
                context: .init(configuration: .release, target: .init(platform: .macOS, osVersion: .init(15)))
            )
        }
        let call = """
        import { adapter, toolOnly } from "./Device";
        func run() {
            if #available(AdaStudio, 2.1, *) { return toolOnly(); }
            if #available(iOS, 27, *) { return adapter(); }
            return 0;
        }
        """
        let portable = try transfer(call)
        #expect(portable.requiresDestination)
        try portable.validateSharedCode(contracts: .auto, typeChecking: .strict)
        #expect(portable.sources.first?.source.contains("DesktopOnly") == true)
        let invalid = try transfer(call + "\nfunc broken() { return toolOnly(); }")
        #expect(throws: AdaScriptConditionDiagnostic.self) {
            try invalid.validateSharedCode(contracts: .auto, typeChecking: .dynamic)
        }
        let requirement = "@available(AdaEngine, 2.1, *) func changed() { return 1; }"
        let receiver = try transfer(requirement, withLibrary: false)
        #expect(receiver.requiresDestination)
        try receiver.validateSharedCode(contracts: .auto, typeChecking: .strict)
        for conditional in [true, false] {
            let broken = try transfer(requirement + "\nfunc bad() -> Int { return \"wrong\"; }", withLibrary: conditional)
            #expect(throws: AdaScriptTypeCheckingError.self) {
                try broken.validateSharedCode(contracts: .auto, typeChecking: .strict)
            }
        }
    }
    @Test
    func transferChecksStableImportsAlongsideReceiverSpecificModules() throws {
        let sources: [AdaScriptCompilerSource] = [
            .init(path: "Device.ada", source: "#if os(iOS)\nfunc chosen() { return 1; }\n#else\nfunc chosen() { return 2; }\n#endif"),
            .init(path: "Stable.ada", source: "func exists() {} private func internalOnly() {}")
        ]
        let subject = "import { chosen } from \"./Device\";"
        let variants = [
            ("import { missing } from \"./Stable\";", "does not export 'missing'"),
            ("import { internalOnly } from \"./Stable\";", "is private"),
            ("import * as stable from \"./Stable\"; func run() { stable.missing(); }", "does not export 'missing'"),
            ("import { exists as chosen } from \"./Stable\";", "is already declared or imported")
        ]
        for (invalid, message) in variants {
            let input = AdaScriptCompilerSource(path: "Main.ada", source: subject + "\n" + invalid)
            let portable = try AdaScriptConditionalCompilation.transfer(sources: sources + [input], context: .init())
            #expect(throws: AdaScriptConditionDiagnostic.self) {
                do {
                    try portable.validateSharedCode(contracts: .auto, typeChecking: .dynamic)
                } catch let issue as AdaScriptConditionDiagnostic {
                    #expect(issue.path == "Main.ada")
                    #expect(issue.message.contains(message))
                    throw issue
                }
            }
        }
    }
}
