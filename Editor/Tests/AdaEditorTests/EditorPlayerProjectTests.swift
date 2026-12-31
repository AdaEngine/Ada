import AdaPlayerConnect
import Foundation
import Testing

@testable import AdaEditor

@Suite("Ada Mirror project packaging")
struct EditorPlayerProjectTests {
    @Test @MainActor func legacySelectionShowsMirror() throws {
        let selection = try #require(EditorRunDestination(rawValue: "AdaPlayer"))
        #expect(selection == .player)
        #expect(selection.pickerLabel == "Ada Mirror")
    }

    @Test func portableProjectBuildsThroughTheRealRuntime() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent("Game")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Assets"), withIntermediateDirectories: true)
        try "@system class DevicePreviewSystem { func update(context) {} }"
            .write(
                to: project.appendingPathComponent("Sources/Main.ada"),
                atomically: true,
                encoding: .utf8
            )
        try Data([1, 2, 3]).write(to: project.appendingPathComponent("Assets/example.bin"))
        var settings = ProjectSystem.defaultProject(projectName: "Game", buildSystem: .adaScript)
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "Device preview").encodedYAML()
            .write(to: project.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        settings.ai.agent.target.environment = ["PRIVATE_TEST_VALUE": "local-only"]
        settings.run.environment = ["PRIVATE_RUN_VALUE": "local-only"]
        settings.build.includedFiles = ["Sources/Main.ada"]
        settings.buildTargets = [AdaProjectBuildTarget(name: "Main", project: settings),
                                 AdaProjectBuildTarget(name: "Other", project: settings)]
        settings.activeBuildTargetID = settings.buildTargets[0].id
        settings.buildTargets[1].run.environment["OTHER_SECRET"] = "local-only"
        try ProjectSystem.saveProject(settings, at: project)
        let snapshot = try await EditorPlayerProjectPackager.prepare(at: project)
        let metadata = try #require(snapshot.files.first { $0.path == ".ada/project.json" })
        #expect(!String(decoding: metadata.data, as: UTF8.self).contains("local-only"))
        #expect(snapshot.files.contains { $0.path == "Assets/example.bin" })
        let installed = try snapshot.install(in: root.appendingPathComponent("Device"))
        let received = try ProjectSystem.loadProject(at: installed)
        try EditorPlayerProjectPackager.validate(received, at: installed, destination: .android)
        #expect(received.ai.agent.target.environment.isEmpty)
        #expect(received.run.environment.isEmpty)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: received, at: installed)
        #expect(artifact.entry.view == nil)
        #expect(artifact.entry.scene == "Assets/Main.ascn")
        #expect(artifact.sceneModel != nil)
        #expect(artifact.sources.count == 1)
        #expect(try Data(contentsOf: artifact.assetsDirectory.appendingPathComponent("example.bin")) == Data([1, 2, 3]))
    }

    @Test @MainActor func mirrorPackagesAndMountsStandaloneNativeScriptView() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent("Game")
        for folder in ["Sources", "Assets"] {
            try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let source = #"""
            struct MainScreen: View {
                var body: some View { Text("Mirror window") }
            }
            """#
        try source.write(to: project.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
        var settings = ProjectSystem.defaultProject(projectName: "Mirror view", buildSystem: .adaScript)
        settings.runtime.entry = AdaProjectRuntimeEntry(view: "MainScreen")
        try ProjectSystem.saveProject(settings, at: project)

        let snapshot = try await EditorPlayerProjectPackager.prepare(at: project)
        let installed = try snapshot.install(in: root.appendingPathComponent("Device"))
        let received = try ProjectSystem.loadProject(at: installed)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(
            project: received, at: installed, allowsNativeEntryView: true
        )
        #expect(artifact.sceneModel == nil)
        #expect(artifact.entry.view == "MainScreen")
        _ = try EditorAdaScriptProjectRuntimeView(artifact: artifact)
    }

    #if os(Windows) || canImport(Network)
    @Test @MainActor func stopDuringDeploymentPreservesPairing() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: project) }
        for folder in ["Sources", "Assets"] {
            try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try "@system class GameSystem { func update(context) {} }"
            .write(to: project.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
        var settings = ProjectSystem.defaultProject(projectName: "Mirror", buildSystem: .adaScript)
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "Mirror").encodedYAML()
            .write(to: project.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: project)

        let host = PlayerHost()
        let editor = EditorPlayerSession()
        defer { editor.disconnect(); host.shutdown() }
        var launches = 0
        host.onDeploy = { _ in
            launches += 1
            if launches == 1 { editor.stop() }
        }
        try host.start(name: "Mirror test")
        for _ in 0..<200 where host.port == nil { try await Task.sleep(for: .milliseconds(10)) }
        let port = try #require(host.port)
        editor.code = host.code
        editor.connect(to: PlayerEndpoint(host: "127.0.0.1", port: port), project: project)
        for _ in 0..<500 where editor.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        let pairing = try #require(host.pairingID)
        #expect(editor.connected && !editor.isRunning)
        #expect(host.phase == .connected)
        editor.deploy(project)
        for _ in 0..<500 where editor.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        #expect(launches == 2)
        #expect(editor.isRunning)
        #expect(host.pairingID == pairing)
    }
    #endif

    @Test func rejectsNativeSwiftProject() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Native", buildSystem: .swiftpm), at: root)
        let received = try ProjectSystem.loadProject(at: root)
        #expect(throws: ProjectSystemError.self) {
            try EditorPlayerProjectPackager.validate(received, at: root, destination: .android)
        }
        await #expect(throws: ProjectSystemError.self) {
            try await EditorPlayerProjectPackager.prepare(at: root)
        }
    }
}
