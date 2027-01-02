import AdaScriptCompilerCore
import Foundation
import Gravity
#if canImport(GravityAOT)
import GravityAOT
#endif
import Testing

@testable import AdaScripting

@Suite("AdaScript conditions in the VM", .serialized)
struct AdaScriptConditionRuntimeTests {
    @Test
    func gameplayUsesTheLoadedEngineAndHasNoStudio() throws {
        let input = AdaScriptSource(path: "Game.ada", source: """
        #if available(AdaStudio, 0, *)
        import { tool } from "./Missing.ada";
        @test func hidden() { fail("studio"); }
        #endif

        @deprecated(message: "Use a different fallback")
        func legacy() { return 7; }

        func available() { return 11; }

        func adapter() {
            if #available(AdaStudio, 0, *) { return 1; }
            else if #available(AdaEngine, 0, *) { return legacy(); }
            return 0;
        }

        @test func check() {
            expectEqual(adapter(), 7);
            expectEqual(available(), 11);
            expect(#os(\(AdaScriptPlatform.current.rawValue)));
            expect(!#available(AdaEngine, 99999, *));
        }
        """)
        let module = try GravityScriptModuleResolver.resolve([input], includeTests: true)
        #expect(!module.combinedSource.contains("#available"))
        #expect(!module.combinedSource.contains("Missing.ada"))
        let plugin = try AdaScriptPlugin(sources: [input], name: "Conditions", includeTests: true)
        let results = plugin.runTests()
        #expect(results.map(\.test.name) == ["check"])
        #expect(results.map(\.outcome) == [.passed])
    }

    @Test
    func anUnavailableIndirectMethodStopsBeforeMutatingState() throws {
        let input = AdaScriptSource(path: "Helper.ada", source: """
        var effects = 0;
        class Adapter {
            @available(AdaStudio, 2.1, *)
            func inspectSelection() { effects = 1; }
        }
        func dynamicCall(receiver) { receiver.inspectSelection(); }
        func invoke() { dynamicCall(Adapter()); }
        """)
        let module = try GravityScriptModuleResolver.resolve([input])
        try AdaScriptRuntimeCoordinator.lock.withLock {
            let delegate = AnnotatedGravityRuntimeDelegate(module: module)
            let vm = GravityVirtualMachine(settings: .init(), delegate: delegate)
            let binary = vm.loadGravityFile(from: module.entrySource)
            try #require(delegate.errors.isEmpty, Comment(rawValue: delegate.errors.joined()))
            vm.load(binary)
            _ = vm.getValue(forKey: "invoke").callConstructor(with: [])
            #expect(delegate.errors.contains { $0.contains("inspectSelection") && $0.contains("AdaStudio 2.1") })
            #expect(vm.getValue(forKey: "effects").toInteger == 0)
        }
    }

    @Test
    func selectionPrecedesRestrictedSourceValidation() throws {
        let hidden = AdaScriptSource(path: "Safe.ada", source: """
        #if OFF
        func unsafeCode() { System.exit(0); }
        #endif
        @system class Tick { func update(context) {} }
        """)
        _ = try AdaScriptPlugin(sources: [hidden], name: "Safe", communityPolicy: .init())
        let active = AdaScriptSource(path: "Blocked.ada", source: """
        func unsafeCode() { if #available(AdaEngine, 0, *) { System.exit(0); } }
        """)
        #expect(throws: (any Error).self) {
            _ = try AdaScriptPlugin(sources: [active], name: "Unsafe", communityPolicy: .init())
        }
    }

    @Test @MainActor
    func studioServicesValidateOnlyTheSelectedCode() throws {
        let input = AdaScriptSource(path: "Tool.ada", source: """
        #if available(AdaStudio, 99999, *)
        func inactive() { System.exit(0); }
        #endif
        @tool(id: "test.condition", api: 3, platforms: ["windows", "macos"], permissions: [])
        class InspectorTool {
            func activate(editor) {}
            func status(inputJSON) { return "legacy"; }
        }
        """)
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [input]).first)
        let tool = try? AdaScriptToolRuntime(sources: [input], schema: schema, grantedPermissions: [], readOnlyTool: true)
        #expect(try tool?.performReadOnlyTool("status", inputJSON: "{}") == "legacy")

        let generator = """
        #if available(AdaStudio, 99999, *)
        func impossible() { System.exit(0); }
        #endif
        func build(model) { model.size(2, 2, 2); model.voxel(0, 0, 0, 1); }
        """
        let output = try? AdaScriptVoxelGenerator.generate(source: generator)
        #expect(output?.model.voxels.count == 1)

        let command = AdaScriptSource(path: "Command.ada", source: """
        #if available(AdaStudio, 99999, *)
        @command(group: "demo", name: "unreachable", description: "Unused")
        func unreachable() { System.exit(0); }
        #endif
        @deprecated
        @command(group: "demo", name: "adapter", description: "Read a label")
        func adapter() { return "legacy"; }
        """)
        let available = try? AdaScriptCommandSchema.discover(in: command)
        #expect(available?.map(\.name) == ["adapter"])
        let description = try #require(available?.first)
        let result = try AdaScriptCommandRuntime.run(description, sources: [command], inputs: [], scene: nil)
        #expect(try JSONDecoder().decode(String.self, from: #require(result.result)) == "legacy")
    }

    private func example(_ file: String, matching anchor: String) throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let article = try String(contentsOf: url.appendingPathComponent("Sources/" + file + ".md"), encoding: .utf8)
        let blocks = article.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "```ada\n").dropFirst()
        return try #require(blocks.map { $0.components(separatedBy: "\n```")[0] }.first { $0.contains(anchor) })
    }

    private func evaluate(
        _ input: AdaScriptSource, function: String, context: AdaScriptBuildContext, device: AdaScriptEnvironment
    ) throws -> String {
        let module = try GravityScriptModuleResolver.resolve([input], context: context, runtime: device)
        return try AdaScriptRuntimeCoordinator.lock.withLock {
            let delegate = AnnotatedGravityRuntimeDelegate(module: module)
            let vm = GravityVirtualMachine(settings: .init(), delegate: delegate)
            let binary = vm.loadGravityFile(from: module.entrySource)
            try #require(delegate.errors.isEmpty, Comment(rawValue: delegate.errors.joined()))
            vm.load(binary)
            let result = try #require(vm.getValue(forKey: function).callConstructor(with: []))
            try #require(delegate.errors.isEmpty, Comment(rawValue: delegate.errors.joined()))
            return result.toString
        }
    }

    @Test
    func publishedDeviceAndLibraryExamplesUseDifferentVersionSources() throws {
        let article = "AdaScripting/AdaScripting.docc/AdaScriptConditionalCompilation"
        let mode = try example(article, matching: "func inputMode")
        let input = AdaScriptSource(path: "Input.ada", source: mode)
        let target = AdaScriptBuildContext(configuration: .release, target: .init(platform: .iOS, osVersion: .init(18)))
        for (os, version, expected) in [
            (AdaScriptPlatform.iOS, AdaScriptVersion(26, 9), "standard"),
            (.iOS, .init(27), "new touch"), (.android, .init(27), "standard"), (.macOS, .init(15), "desktop")
        ] {
            let actual = try evaluate(input, function: "inputMode", context: target, device: .init(platform: os, osVersion: version))
            #expect(actual == expected)
        }
        let source = try example(article, matching: "func adapter")
        let library = AdaScriptSource(path: "Library.ada", source: source)
        for (version, expected) in [(AdaScriptVersion(2), "legacy"), (.init(2, 1), "new"), (.init(2, 10), "new")] {
            let build = AdaScriptBuildContext(target: .init(engineVersion: version))
            let actual = try evaluate(library, function: "adapter", context: build, device: .init(engineVersion: .init(1)))
            #expect(actual == expected)
        }
    }

    @Test
    func publishedDebugExampleShipsOnlyInDebug() throws {
        let article = "AdaScripting/AdaScripting.docc/AdaScriptConditionalCompilation"
        let spawn = try example(article, matching: "func spawnLabel")
        let trial = try example(article, matching: "func levelLimit")
        let input = AdaScriptSource(path: "Main.ada", source: spawn + "\n" + trial + """

        @test func check() { expectEqual(spawnLabel(), "Other"); expectEqual(levelLimit(), 3); }
        """)
        for value in [AdaScriptBuildContext.Configuration.debug, .release, .debug] {
            let context = AdaScriptBuildContext(configuration: value, defines: ["DEMO"], target: .init(platform: .web))
            let module = try GravityScriptModuleResolver.resolve([input], includeTests: true, context: context)
            #expect(module.combinedSource.contains("spawn-debug-only") == (value == .debug))
            let plugin = try AdaScriptPlugin(sources: [input], name: "Guide", includeTests: true, context: context)
            #expect(plugin.runTests().map(\.outcome) == [.passed])
        }
    }

    @Test
    func publishedDeprecationWarningStillAllowsTheFallback() throws {
        let article = "AdaScripting/AdaScripting.docc/AdaScriptAnnotations"
        let inspector = try example(article, matching: "class Inspector")
        let input = AdaScriptSource(path: "Inspector.ada", source: inspector)
        let target = AdaScriptEnvironment(host: .studio(version: .init(2)))
        let context = AdaScriptBuildContext(target: target)
        let warnings = AdaScriptAvailability.diagnostics(for: [input], target: target)
        #expect(warnings.map(\.message) == ["'inspect' is deprecated. Use the selection API. Renamed to 'inspectSelection'."])
        #expect(try evaluate(input, function: "label", context: context, device: target) == "legacy")
        let newer = AdaScriptEnvironment(host: .studio(version: .init(2, 1)))
        #expect(try evaluate(input, function: "label", context: context, device: newer) == "selection")
        let broken = try example(article, matching: "func brokenLabel")
        let invalid = AdaScriptSource(path: "Inspector.ada", source: inspector + "\n" + broken)
        #expect(AdaScriptAvailability.diagnostics(for: [invalid], target: target).contains { $0.severity == .error })
    }

    @Test @MainActor
    func studioReleasesDriveRealToolsCommandsAndGenerators() throws {
        let article = "AdaEngine/AdaEngine.docc/Articles/Studio/StudioTools"
        let exampleSource = try example(article, matching: "func panelLabel")
        let helper = AdaScriptSource(path: "Helper.ada", source: exampleSource)
        let tool = AdaScriptSource(path: "Tool.ada", source: """
        import { panelLabel } from "./Helper.ada";
        @tool(id: "test.releases", api: 3, platforms: ["windows", "macos"], permissions: [])
        class InspectorTool {
            func activate(editor) {}
            func status(inputJSON) { return panelLabel(); }
            @available(AdaStudio, 2.1, *)
            func modern(inputJSON) { return "new"; }
        }
        """)
        let command = AdaScriptSource(path: "Command.ada", source: """
        import { panelLabel } from "./Helper.ada";
        @command(group: "demo", name: "check", description: "Read a label")
        func check() { return panelLabel(); }
        """)
        let generator = """
        #if available(AdaStudio, 2.1, *)
        func dimension() { return 3; }
        #else
        func dimension() { return 2; }
        #endif
        func build(model) {
            var height = 2;
            if #available(AdaStudio, 2.1, *) { height = 3; }
            model.size(dimension(), height, 2);
            model.voxel(0, 0, 0, 1);
        }
        """
        let checks: [(AdaScriptVersion?, Bool)] = [(nil, false), (.init(2, 0, 9), false), (.init(2, 1), true), (.init(2, 10), true)]
        for (version, modern) in checks {
            let context = AdaScriptBuildContext.studio(version: version)
            let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [tool, helper], context: context).first)
            let runtime = try AdaScriptToolRuntime(
                sources: [tool, helper], schema: schema, grantedPermissions: [], readOnlyTool: true, studioVersion: version
            )
            let label = modern ? "selection" : "legacy"
            #expect(try runtime.performReadOnlyTool("status", inputJSON: "{}") == label)
            if modern {
                #expect(try runtime.performReadOnlyTool("modern", inputJSON: "{}") == "new")
            } else {
                #expect(throws: AdaScriptError.self) { try runtime.performReadOnlyTool("modern", inputJSON: "{}") }
            }
            let description = try #require(AdaScriptCommandSchema.discover(in: command, context: context).first)
            let result = try AdaScriptCommandRuntime.run(description, sources: [helper, command], inputs: [], scene: nil, studioVersion: version)
            #expect(try JSONDecoder().decode(String.self, from: #require(result.result)) == label)
            let model = try AdaScriptVoxelGenerator.generate(source: generator, studioVersion: version).model
            #expect(model.sizeX == (modern ? 3 : 2))
            #expect(model.sizeY == (modern ? 3 : 2))
        }
    }

    @Test
    func aGamePluginCannotInheritTheEditorsRelease() throws {
        let source = AdaScriptSource(path: "Test.ada", source: """
        #if available(AdaStudio, 2.1, *)
        import { forbidden } from "./NewStudioOnly.ada";
        #endif
        @test func game() { expect(!#available(AdaStudio, 2.1, *)); }
        """)
        let tests = try AdaScriptTestProject.run(sources: [source], name: "Play", context: .studio(version: .init(2, 10)))
        #expect(tests.map(\.outcome) == [.passed])
    }

    #if canImport(GravityAOT)
    @Test
    func nativePlayerGlobalsCheckTheLoadedReleasesBeforeAllowingEntry() throws {
        let device = AdaScriptEnvironment(platform: .iOS, osVersion: .init(27), engineVersion: .init(2, 10))
        let player = NativeConditions(environment: device)
        func boolean(_ symbol: String, _ arguments: [NativeValue]) throws -> Bool? {
            guard case let .boolean(result) = try player.call(symbol, arguments: arguments) else {
                return nil
            }
            return result
        }
        let minimum: [NativeValue] = [.integer(2), .integer(10), .integer(0)]
        #expect(try boolean("__adaOS", [.string("iOS")]) == true)
        #expect(try boolean("__adaOS", [.string("macOS")]) == false)
        #expect(try boolean("__adaAvailable", [.string("AdaEngine")] + minimum) == true)
        #expect(try boolean("__adaAvailable", [.string("AdaStudio")] + minimum) == false)
        #expect(try boolean("__adaAvailable", [.string("iOS"), .integer(27), .integer(0), .integer(1)]) == false)
        #expect(try boolean("__adaAvailable", [.string("macOS"), .integer(99), .integer(0), .integer(0)]) == true)
        #expect(throws: AdaScriptError.self) {
            _ = try player.call("__adaRequireAvailable", arguments: [.string("AdaStudio")] + minimum + [.string("inspectSelection")])
        }
    }
    #endif

    @Test
    func directoryRunnerProjectsTheActiveTargetAndSkipsToolsAndExcludedScripts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = """
        {
          "paths":{"sources":"Game"},
          "build":{"system":"adascript", "configuration":"debug"},
          "activeBuildTargetID":"demo",
          "buildTargets":[
            {"id":"demo", "run":{"destination":"ipados"},
             "build":{"system":"adascript", "configuration":"release",
                      "adaScriptDefines":["DEMO"], "excludedFiles":["Game/Unused"]}}
          ]
        }
        """
        let sources = [
            ".ada/project.json": project,
            "Game/Main.ada": """
            #if DEMO && RELEASE && os(iOS) && available(iOS, 18, *)
            @test func selected() { expect(!#available(AdaStudio, 0, *)); }
            #else
            @test func fallback() { fail("unexpected"); }
            #endif
            """,
            "Game/Unused/Inactive.ada": "@test func excluded() { fail(\"excluded\"); }",
            "Tools/Author/Tool.ada": "@test func tools() { fail(\"tool\"); }",
            "Tests/Checks.ada": "@test func checks() { expect(true); }"
        ]
        for (path, text) in sources {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let results = try AdaScriptTestProject.run(directory: root)
        #expect(Set(results.map(\.test.name)) == ["selected", "checks"])
        #expect(results.allSatisfy { $0.outcome == .passed })
        let debug = try AdaScriptTestProject.run(directory: root, context: .init(configuration: .debug))
        #expect(Set(debug.map(\.test.name)) == ["fallback", "checks"])
    }

    @Test
    func interpolatedPredicatesUseTheRunningDevice() throws {
        let source = AdaScriptSource(path: "Probe.ada", source: #"""
        @available(iOS, 27, *)
        func label() { return "new"; }
        func probe() {
            if #available(iOS, 27, *) { return "\(label()) \(#os(iOS))"; }
            return "old \(#available(iOS, 27, *))";
        }
        """#)
        let context = AdaScriptBuildContext(target: .init(platform: .iOS, osVersion: .init(18)))
        for (version, expected) in [(26, "old false"), (27, "new true")] {
            let device = AdaScriptEnvironment(platform: .iOS, osVersion: .init(UInt32(version)))
            #expect(try evaluate(source, function: "probe", context: context, device: device) == expected)
        }
    }
}
