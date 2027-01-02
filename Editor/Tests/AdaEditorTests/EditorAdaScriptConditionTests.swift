import AdaScriptCompilerCore
import AdaScripting
import Foundation
import Testing

@testable import AdaEditor

@Suite("AdaScript build selection in Studio")
struct EditorAdaScriptConditionTests {
    private func project(
        configuration: String = "release", defines: [String] = [], destination: AdaProjectRunDestination = .iPadOS
    ) throws -> AdaProject {
        var settings = ProjectSystem.defaultProject(projectName: "Conditions", buildSystem: .adaScript)
        settings.run.destination = destination
        settings.runtime.entry = AdaProjectRuntimeEntry(startupSystem: "Boot")
        let data = try JSONSerialization.data(withJSONObject: [
            "system": settings.build.system.rawValue,
            "configuration": configuration,
            "adaScriptDefines": defines
        ] as [String: Any])
        settings.build = try JSONDecoder().decode(AdaProjectBuild.self, from: data)
        return settings
    }

    private func write(_ source: String, to root: URL) throws {
        let directory = root.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(source.utf8).write(to: directory.appendingPathComponent("Game.ada"))
    }

    @Test
    func invalidFlagsFailInTheProjectAndInactiveTargets() throws {
        for flag in ["DEBUG", "RELEASE", "os", "available", "", "2D", "DEMO-BUILD", "π"] {
            let invalid = try project(defines: [flag])
            #expect(throws: ProjectSystemError.self) { try ProjectSystem.validate(invalid) }
            var valid = try project()
            valid.buildTargets = [
                .init(id: "main", name: "Main", project: valid),
                .init(id: "broken", name: "Invalid", project: invalid)
            ]
            valid.activeBuildTargetID = "main"
            #expect(throws: ProjectSystemError.self) { try ProjectSystem.validate(valid) }
        }
        try ProjectSystem.validate(project(defines: ["_2D", "_2D", "debug"]))
    }

    @Test
    func legacyBuildConfigurationMatchesPortableTooling() throws {
        let settings = try project(configuration: "Release")
        try ProjectSystem.validate(settings)
        let data = Data(#"{"build":{"configuration":"Release"}}"#.utf8)
        let portable = try AdaScriptProjectSettings(data: data)
        #expect(settings.scriptContext().configuration == .release)
        #expect(portable.context().configuration == settings.scriptContext().configuration)
    }

    @Test
    func targetSwitchSelectsTheSameSourcesInPlayAndInTheCatalog() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try write("""
        #if DEBUG && os(Android)
        func selected() { return "private-marker"; }
        #elseif RELEASE && os(iOS) && DEMO && !available(AdaStudio, 0, *)
        func selected() { return "mobile-demo"; }
        #else
        func selected() { return "incorrect"; }
        #endif
        @system class Boot { func update(context) { selected(); } }
        """, to: root)
        var settings = try project(defines: ["DEMO", "DEMO"])
        let debug = try project(configuration: "debug", destination: .android)
        settings.buildTargets = [
            .init(id: "demo", name: "Demo", project: settings),
            .init(id: "android", name: "Android", project: debug)
        ]
        settings.activeBuildTargetID = "demo"
        try ProjectSystem.saveProject(settings, at: root)
        var effective = try ProjectSystem.loadProject(at: root)
        for id in ["demo", "android", "demo"] {
            let previous = effective
            try effective.activateBuildTarget(id: id)
            #expect(effective.hasDifferentBuildFileSelection(from: previous) == (previous.activeBuildTargetID != id))
            let artifact = try EditorAdaScriptProjectBuilder().prepare(project: effective, at: root, validatesRuntime: false)
            let catalog = try EditorScriptableObjectCatalogLoader.load(project: effective, at: root)
            let selected = try #require(artifact.sources.first?.source)
            #expect(!selected.contains("#if"))
            #expect(selected.contains("mobile-demo") == (id == "demo"))
            #expect(selected.contains("private-marker") == (id == "android"))
            #expect(!selected.contains("incorrect"))
            #expect(catalog.playRuntime.sources.first?.source == selected)
            #expect(artifact.scenePlayRuntime.sources.first?.source == selected)
        }
    }

    @Test
    func unsavedSourceHasOneLocatedMigrationWarning() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try write("func saved() {}", to: root)
        let draft = """
        @deprecated(message: "Use the selection API.", renamed: "inspectSelection")
        func inspect() { return "legacy"; }
        #if DEBUG
        func debugUse() { return inspect(); }
        #endif
        func adapter() { return inspect(); }
        """
        let artifact = try EditorAdaScriptProjectBuilder().prepare(
            project: project(), at: root, sourceOverrides: ["Sources/Game.ada": draft], validatesRuntime: false
        )
        let warnings = artifact.report.contractWarnings
        #expect(warnings.count == 1)
        let warning = try #require(warnings.first)
        #expect(warning.path == "Game.ada")
        #expect(warning.range?.start == .init(line: 5, utf16Column: 24))
        #expect(warning.message == "'inspect' is deprecated. Use the selection API. Renamed to 'inspectSelection'.")
        #expect(!warning.blocking)
        #expect(!artifact.sources.contains { $0.source.contains("debugUse") })
        #expect(try String(contentsOf: root.appendingPathComponent("Sources/Game.ada"), encoding: .utf8) == "func saved() {}")
    }

    #if os(macOS) || os(Windows) || os(Linux)
    @Test
    func cliReportsAnActiveWarningOrALocatedBlockingError() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets"), withIntermediateDirectories: true)
        var settings = try project(defines: ["DEMO"])
        settings.runtime.entry = .init(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "CLI").encodedYAML()
            .write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: root)
        try write("""
        #if DEBUG || !DEMO
        import { ignored } from "./Missing.ada";
        #endif
        @deprecated(renamed: "create")
        func legacy() { return 1; }
        func run() { return legacy(); }
        """, to: root)
        let request = try EditorCLIInvocation(arguments: ["validate", "--project", root.path, "--format", "json", "--lint", "off"])
        let ok = await EditorCLI.execute(request)
        #expect(ok.ok)
        #expect(ok.diagnostics.count == 1)
        let warning = try #require(ok.diagnostics.first)
        #expect(warning.file == "Sources/Game.ada")
        #expect(warning.severity == "warning")
        #expect(warning.line == 6 && warning.column == 21)
        #expect(warning.message == "'legacy' is deprecated. Renamed to 'create'.")

        try write("""
        @available(AdaEngine, 900, *)
        func create() { return 1; }
        func run() { return create(); }
        """, to: root)
        let failed = await EditorCLI.execute(request)
        #expect(!failed.ok)
        let error = try #require(failed.diagnostics.first)
        #expect(error.severity == "error")
        #expect(error.file == "Sources/Game.ada")
        #expect(error.line == 3 && error.column == 21)
        #expect(error.message.contains("#available(AdaEngine, 900.0, *)"))
    }

    #if (os(Windows) || os(Linux)) && arch(x86_64)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"] != nil))
    func cliResolvesActiveNativeExtensionImports() async throws {
        let fixtures = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"])
        let archive = URL(fileURLWithPath: fixtures, isDirectory: true).appendingPathComponent("score-tools.zip")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("conditions-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets"), withIntermediateDirectories: true)
        var settings = try project(defines: [])
        settings.runtime.entry = .init(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "NativeConditions").encodedYAML()
            .write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: root)
        let package = try EditorNativeExtensions.preview(zip: archive)
        try EditorNativeExtensions.install(package, in: root)
        let record = try #require(try EditorNativeExtensions.receipts(in: root).first)
        try EditorNativeExtensions.setEnabled(true, record: record, in: root, approveNew: true)
        try write("""
        #if RELEASE
        import { ScoreTools } from "@example.score-tools/api";
        #else
        import { Missing } from "@example.not-installed/api";
        #endif
        func run() { return 1; }
        """, to: root)
        let request = try EditorCLIInvocation(arguments: [
            "validate", "--project", root.path, "--format", "json", "--lint", "off", "--configuration", "release"
        ])
        let report = await EditorCLI.execute(request)
        #expect(report.ok, Comment(rawValue: report.diagnostics.map(\.message).joined(separator: "\n")))
    }
    #endif
    #endif

    @Test
    func testDiscoveryAndExecutionUseIdenticalProjectFlags() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = try project(defines: ["DEMO"])
        let runner = EditorAdaScriptTestRunner()
        try write("""
        #if DEBUG || available(AdaStudio, 0, *)
        @test func hidden() { fail("unexpected"); }
        #endif
        """, to: root)
        #expect(!runner.hasTests(project: settings, at: root))
        try write("""
        #if DEMO && RELEASE && os(iOS)
        @test func demo() { expect(!#available(AdaStudio, 0, *)); }
        #else
        @test func hidden() { fail("unexpected"); }
        #endif
        """, to: root)
        let names = try runner.discover(project: settings, at: root).map(\.name)
        #expect(names == ["demo"])
        #expect(try runner.run(project: settings, at: root, filter: nil).map(\.name) == names)
    }

    @Test
    func installedToolSelectsAnActiveSourceBeforeRegistration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Tools/Inspector")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = """
        #if available(AdaStudio, 4294967295, *)
        import { removed } from "./Future.ada";
        #else
        @tool(id: "example.fallback", api: 3, platforms: ["windows", "macos"], permissions: [])
        class Inspector {
            func activate(editor) {}
            func status(inputJSON) { return "fallback"; }
        }
        #endif
        """
        let location = folder.appendingPathComponent("Main.ada")
        try Data(source.utf8).write(to: location)
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        #expect(definition.schema.id == "example.fallback")
        let registered = try #require(definition.sources.first)
        #expect(!registered.source.contains("Future.ada"))
        #expect(!registered.source.contains("#if"))
        #expect(try String(contentsOf: location, encoding: .utf8) == source)
    }

    @Test @MainActor
    func studioReleaseReevaluatesTheInstalledToolInsteadOfTheGameTarget() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Tools/Inspector")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = """
        #if available(AdaStudio, 2.1, *)
        @tool(id: "example.current", api: 3, platforms: ["windows", "macos"], permissions: [])
        #else
        @tool(id: "example.fallback", api: 3, platforms: ["windows", "macos"], permissions: [])
        #endif
        class Inspector {
            func activate(editor) {}
            func status(inputJSON) {
                if #available(AdaStudio, 2.1, *) { return "current"; }
                return "fallback";
            }
        }
        """
        let location = folder.appendingPathComponent("Main.ada")
        try Data(source.utf8).write(to: location)
        let checks: [(AdaScriptVersion?, String)] = [
            (nil, "fallback"), (.init(2), "fallback"), (.init(2, 1), "current"), (.init(2, 10), "current")
        ]
        for (version, result) in checks {
            let tools = try EditorStudioToolDiscovery.discover(at: root, studioVersion: version)
            let definition = try #require(tools.first)
            #expect(tools.count == 1)
            #expect(definition.schema.id == "example." + result)
            #expect(definition.studioVersion == version)
            #expect(!definition.sources[0].source.contains("#if"))
            let runtime = try AdaScriptToolRuntime(
                sources: definition.sources,
                schema: definition.schema,
                grantedPermissions: [],
                readOnlyTool: true,
                studioVersion: definition.studioVersion
            )
            #expect(try runtime.performReadOnlyTool("status", inputJSON: "{}") == result)
        }
        #expect(try String(contentsOf: location, encoding: .utf8) == source)
    }

    @Test
    func studioReleaseParseIsIndependentOfTheEngineVersion() {
        for label in ["2.10", "v2.10.0", "editor-v2.10.0-20260101"] {
            #expect(EditorAdaScriptStudioHost.parseRelease(label) == AdaScriptVersion(2, 10))
        }
        #expect(EditorAdaScriptStudioHost.parseRelease("2.1.3") == AdaScriptVersion(2, 1, 3))
        for label in ["local", "2..1", "2.1-dev", "2.1.0.4", "4294967296.1"] {
            #expect(EditorAdaScriptStudioHost.parseRelease(label) == nil)
        }
    }

    #if os(macOS) || os(Windows) || os(Linux)
    @Test
    func cliRechecksTheExplicitSDKWithoutChangingTheProjectOrTheStudio() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        let sdk = root.appendingPathComponent("BuildSDK")
        for path in ["Assets", "BuildSDK/AdaEngine", "BuildSDK/AdaScript/tools"] {
            try manager.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        for path in ["AdaEngine/Package.swift", "AdaScript/Package.swift", "AdaScript/tools/aot_build.py"] {
            try Data().write(to: sdk.appendingPathComponent(path))
        }
        #if os(Windows)
        let system = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
        let executable = URL(fileURLWithPath: system).appendingPathComponent("System32/cmd.exe")
        try manager.copyItem(at: executable, to: sdk.appendingPathComponent("AdaScript/gravity.exe"))
        #else
        let executable = sdk.appendingPathComponent("AdaScript/gravity")
        try Data().write(to: executable)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        #endif

        var settings = try project(configuration: "debug")
        settings.runtime.entry = .init(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "SDK").encodedYAML()
            .write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: root)
        try write("""
        #if DEBUG || !os(Web) || available(AdaStudio, 0, *)
        import { ignored } from "./Missing.ada";
        #elseif available(AdaEngine, 2.1, *)
        @deprecated(message: "current SDK")
        func adapter() { return 1; }
        #else
        @deprecated(message: "earlier SDK")
        func adapter() { return 0; }
        #endif
        func run() { return adapter(); }
        """, to: root)
        let request = try EditorCLIInvocation(arguments: [
            "validate", "--project", root.path, "--format", "json", "--lint", "off",
            "--target", "web", "--configuration", "release", "--sdk", sdk.path
        ])
        for version in ["2.0.9", "2.1", "2.10.0", "local", ""] {
            var manifest: [String: Any] = ["schemaVersion": 1]
            if !version.isEmpty { manifest["engineVersion"] = version }
            try JSONSerialization.data(withJSONObject: manifest).write(to: sdk.appendingPathComponent("sdk.json"))
            let reported = await EditorCLI.execute(request)
            let expected = ["2.1", "2.10.0"].contains(version) ? "current SDK" : "earlier SDK"
            let unknown = AdaScriptVersion(version) == nil
            #expect(reported.ok)
            #expect(reported.diagnostics.count == (unknown ? 2 : 1))
            #expect(reported.diagnostics.filter { $0.message.contains(expected) }.count == 1)
            #expect(reported.diagnostics.contains { $0.message.contains("Unknown AdaEngine") } == unknown)
        }
    }
    #endif
}
