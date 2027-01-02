#if (os(Windows) || os(macOS)) && canImport(GravityAOT)
@_spi(Scripting) import AdaECS
@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import Foundation
import Testing

@testable import AdaEditor

@Suite("AdaScript lifetime contracts in Studio", .serialized)
@MainActor
struct AdaScriptLifetimeIntegrationTests {
    private struct Step: SystemsGraphExecutor {
        let ticks: Int

        mutating func initialize(_ graph: borrowing SystemsGraph) {}

        mutating func execute(
            _ graph: borrowing SystemsGraph,
            world: World,
            scheduler: SchedulerName
        ) async {
            for _ in 0..<ticks { await world.runScheduler(.fixedUpdate, deltaTime: 0) }
            await world.runScheduler(.postUpdate, deltaTime: 0)
        }
    }

    private func play(_ artifact: EditorAdaScriptProjectBuildArtifact) async throws {
        let world = World(name: "Lifetime preview")
        world.addSchedulers(.fixedUpdate)
        let app = AppWorlds(main: world)
        TransformPlugin().setup(in: app)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.insertResource(DeltaTime(deltaTime: 0))
        navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        navigator.setSceneLoader { _ in throw SceneNavigationError.noCurrentScene }
        let plugin = try #require(try artifact.scenePlayRuntime.makeScriptPlugin())
        plugin.setup(in: app)
        defer { plugin.destroy(for: app) }
        let descriptor = try #require(world.runtimeComponentDescriptor(named: "LifetimeReport"))
        let report = RuntimeComponentPayload(
            componentID: descriptor.componentID,
            stableID: descriptor.stableID,
            values: [.int(0), .int(0), .int(0), .int(0)]
        )
        let entity = world.spawn { report }
        for (frame, sample) in [(2, 10, 10), (0, 0, 10), (1, 5, 15), (1, 5, 20), (1, 5, 5)].enumerated() {
            if frame == 3 {
                await #expect(throws: (any Error).self) { try await navigator.replaceScene(with: "missing") }
            }
            if frame == 4 { navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") } }
            let name = SchedulerName(rawValue: "preview-\(frame)")
            world.addScheduler(Scheduler(name: name, graphExecutor: Step(ticks: sample.0)))
            await world.runScheduler(name, deltaTime: 0)
            #expect(plugin.diagnostics.isEmpty)
            for (key, value) in [("damage", sample.1), ("points", sample.2), ("score", 10)] {
                let field = try #require(descriptor.fields.first { $0.key == key })
                let actual = world.readComponentField(component: descriptor.componentID, entity: entity.id, field: field)
                guard case .int(let count) = actual else { throw SceneNavigationError.noCurrentScene }
                #expect(count == value)
            }
        }
    }

    @Test("Play, project validation and native export use the same mandatory checks with optional contracts off")
    func projectClients() async throws {
        EditorComponentRegistry.registerBuiltIns()
        let sdk = try EditorBuildSDK.locate()
        let preserve = ProcessInfo.processInfo.environment["ADA_LIFETIME_EXPORT_EVIDENCE"]
        let parent = preserve.map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let root = parent.appendingPathComponent("Lifetime-" + UUID().uuidString)
        defer { if preserve == nil { try? FileManager.default.removeItem(at: root) } }
        for path in ["Sources", "Assets"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        var project = try ProjectSystem.createDefaultProject(at: root, buildSystem: .adaScript)
        project.runtime.entry.view = nil
        project.runtime.entry.scene = "Assets/Main.ascn"
        project.build.adaScriptContracts = .off
        try ProjectSystem.saveProject(project, at: root)
        try EditorSceneModel.default(projectName: "Lifetime").encodedYAML()
            .write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/AdaScriptAOTFixture/Lifetime.ada")
        let script = try String(contentsOf: fixture, encoding: .utf8) + """

        func bonus() -> Int {
            var data = DamageBuffer();
            data.values[0] = 2;
            data.values[1] = 3;
            return adjusted(data, func(n) { return n * 3; });
        }
        """
        let entry = root.appendingPathComponent("Sources/Main.ada")
        try script.write(to: entry, atomically: true, encoding: .utf8)
        let builder = EditorAdaScriptProjectBuilder()
        try await play(builder.prepare(project: project, at: root))
        let cli = try EditorCLIInvocation(arguments: ["validate", "--project", root.path, "--format", "json", "--lint", "off"])
        let valid = await EditorCLI.execute(cli)
        #expect(valid.ok, "\(valid.diagnostics)")
        let exporter = EditorAdaScriptNativeExporter()
        var options = EditorAdaScriptNativeExportOptions(
            destination: .web, gravityRoot: sdk.compilerRoot, engineRoot: sdk.engineRoot, swiftExecutable: ""
        )
        options.buildsPlayer = false
        let output = root.appendingPathComponent("Export")
        _ = try await exporter.export(project: project, at: root, to: output, options: options)
        let generated = output.appendingPathComponent("Sources/GameplayNative/ada_game.c")
        let saved = try Data(contentsOf: generated)
        let native = try #require(String(data: saved, encoding: .utf8))
        #expect(native.contains("gravity_aot_lifetime_new"))
        #expect(native.contains("GRAVITY_AOT_ABI_VERSION"))
        let invalid = script.replacingOccurrences(of: "return data.values[0] +", with: "data.values[0] = 0; return data.values[0] +")
        try invalid.write(to: entry, atomically: true, encoding: .utf8)
        let finding = try #require(AdaScriptContractReport.analyze(
            sources: [.init(path: "Sources/Main.ada", source: invalid)], mode: .off
        ).findings.first)
        #expect(finding.category == "lifetime.mutation")
        #expect(throws: AdaScriptContractReport.Failure.self) { _ = try builder.prepare(project: project, at: root) }
        let rejected = await EditorCLI.execute(cli)
        #expect(!rejected.ok)
        let diagnostic = try #require(rejected.diagnostics.first)
        #expect(diagnostic.code == finding.category)
        #expect(diagnostic.file == finding.path)
        let range = try #require(finding.range)
        #expect(diagnostic.line == range.start.line + 1)
        #expect(diagnostic.column == range.start.utf16Column + 1)
        await #expect(throws: AdaScriptContractReport.Failure.self) {
            _ = try await exporter.export(project: project, at: root, to: output, options: options)
        }
        #expect(try Data(contentsOf: generated) == saved)
        if preserve != nil { try script.write(to: entry, atomically: true, encoding: .utf8) }
    }
}
#endif
