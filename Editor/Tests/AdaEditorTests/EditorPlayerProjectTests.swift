import AdaPlayerConnect
import AdaScriptCompilerCore
import Foundation
import Testing

@testable import AdaEditor

@Suite("Ada Mirror project packaging")
struct EditorPlayerProjectTests {
    @Test
    func portableConditionsPreserveImportsAndChooseOnTheReceiver() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: project) }
        for folder in ["Sources/Helpers", "Assets"] {
            try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let text = """
        #if DEBUG && os(Android)
        func label() { return "private-marker"; }
        #elseif os(iOS) && RELEASE
        func label() { return "touch-apple"; }
        #elseif DEBUG
        func label() { return "private-marker"; }
        #elseif os(Android)
        func label() { return "touch-android"; }
        #else
        func label() { return "other"; }
        #endif
        """
        for file in ["Sources/Helpers/Device.ada", "Assets/Copy.ada"] {
            try Data(text.utf8).write(to: project.appendingPathComponent(file))
        }
        let main = """
        import { label } from "./Helpers/Device.ada";
        @system class DevicePreviewSystem { func update(context) { label(); } }
        """
        try Data(main.utf8).write(to: project.appendingPathComponent("Sources/Main.ada"))
        var settings = ProjectSystem.defaultProject(projectName: "Mirror", buildSystem: .adaScript)
        settings.build.configuration = "release"
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "Device preview").encodedYAML()
            .write(to: project.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: project)
        let snapshot = try await EditorPlayerProjectPackager.prepare(at: project)
        let scripts = snapshot.files.filter {
            $0.path.hasSuffix(".ada")
        }
        #expect(scripts.count == 3)
        let marker = Data("private-marker".utf8)
        #expect(!scripts.contains { $0.data.range(of: marker) != nil })
        let source = try #require(scripts.first { $0.path == "PlayerSources/Helpers/Device.ada" })
        let payload = try #require(String(data: source.data, encoding: .utf8))
        let helper = AdaScriptCompilerSource(path: "Helpers/Device.ada", source: payload)
        for platform in [AdaScriptPlatform.iOS, .android] {
            let context = AdaScriptBuildContext(configuration: .debug, target: .init(platform: platform))
            let selection = try AdaScriptConditionalCompilation(sources: [helper], context: context)
            let code = selection.sources[0].source
            #expect(code.contains("touch-apple") == (platform == .iOS))
            #expect(code.contains("touch-android") == (platform == .android))
            #expect(!code.contains("private-marker"))
            #expect(!code.contains("#if"))
        }
    }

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
        settings.build.adaScriptDefines = ["DEVICE_PREVIEW"]
        settings.buildTargets = [AdaProjectBuildTarget(name: "Main", project: settings),
                                 AdaProjectBuildTarget(name: "Other", project: settings)]
        settings.activeBuildTargetID = settings.buildTargets[0].id
        settings.buildTargets[1].run.environment["OTHER_RUN_VALUE"] = "local-only"
        settings.buildTargets[1].build.adaScriptDefines = ["OTHER_TARGET_ONLY"]
        try ProjectSystem.saveProject(settings, at: project)
        let snapshot = try await EditorPlayerProjectPackager.prepare(at: project)
        let metadata = try #require(snapshot.files.first { $0.path == ".ada/project.json" })
        let projectJSON = try #require(String(data: metadata.data, encoding: .utf8))
        #expect(!projectJSON.contains("local-only"))
        #expect(!projectJSON.contains("OTHER_TARGET_ONLY"))
        #expect(snapshot.files.contains { $0.path == "Assets/example.bin" })
        let installed = try snapshot.install(in: root.appendingPathComponent("Device"))
        let received = try ProjectSystem.loadProject(at: installed)
        try EditorPlayerProjectPackager.validate(received, at: installed, destination: .android)
        #expect(received.ai.agent.target.environment.isEmpty)
        #expect(received.run.environment.isEmpty)
        #expect(received.build.adaScriptDefines == ["DEVICE_PREVIEW"])
        #expect(received.buildTargets.isEmpty)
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

    @Test
    func publicArchiveDropsDebugWhileMirrorKeepsTheProjectsConfiguration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for directory in ["Assets", "Sources"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        let source = """
        #if available(AdaStudio, 0, *)
        import { tool } from "./Missing.ada";
        #endif
        #if !RELEASE
        func marker() { return "private-mirror-marker"; }
        #elseif os(Android) || os(iOS)
        func marker() { return "public-mobile-marker"; }
        #else
        func marker() { return "public-desktop-marker"; }
        #endif
        @system class Session { func update(context) {} }
        """
        try Data(source.utf8).write(to: root.appendingPathComponent("Sources/Game.ada"))
        var settings = ProjectSystem.defaultProject(projectName: "Public", buildSystem: .adaScript)
        settings.build.configuration = "debug"
        settings.runtime.plugins.preset = .ui
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "Public").encodedYAML()
            .write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: root)

        let preview = try await EditorPlayerProjectPackager.prepare(at: root)
        let marker = Data("private-mirror-marker".utf8)
        #expect(preview.files.contains { $0.data.range(of: marker) != nil })
        let archive = try await EditorCommunityProjectPackager.archive(projectURL: root)
        #expect(archive.range(of: marker) == nil)
        #expect(archive.range(of: Data("Missing.ada".utf8)) == nil)
        #expect(archive.range(of: Data("public-mobile-marker".utf8)) != nil)
        #expect(archive.range(of: Data("public-desktop-marker".utf8)) != nil)
        #expect(try ProjectSystem.loadProject(at: root).build.configuration == "debug")
    }

    @Test
    func portableGameRebuildsTheLockedLibraryOnEachReceiver() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let game = root.appendingPathComponent("Game")
        let folder = UUID().uuidString
        for path in ["Sources", "Assets", ".ada/libraries/\(folder)"] {
            try FileManager.default.createDirectory(at: game.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        let adapter = """
        #if DEBUG || available(AdaStudio, 0, *)
        func label() { return "private-adapter"; }
        #elseif !DEMO
        func label() { return "public-adapter"; }
        #elseif os(Android)
        func label() { return "android-adapter"; }
        #elseif os(iOS)
        func label() { return "ios-adapter"; }
        #else
        import { ignored } from "./OtherHost.ada";
        #endif
        """
        let location = game.appendingPathComponent(".ada/libraries/\(folder)/Kit.ada")
        try Data(adapter.utf8).write(to: location)
        let lock = AdaScriptLibraryLock(roots: ["test.compat"], libraries: [
            .init(
                manifest: .init(id: "test.compat", version: "1.0.0", sources: ["Kit.ada"]),
                source: .init(provider: "fixture", location: "test/compat", revision: "fixed"),
                directory: folder
            )
        ])
        let pin = game.appendingPathComponent(AdaScriptLibraryLock.relativePath)
        let bytes = try JSONEncoder().encode(lock)
        try bytes.write(to: pin)
        let main = """
        import { label as activeLabel } from "@test.compat/Kit";
        @system class Session { func update(context) { activeLabel(); } }
        """
        try Data(main.utf8).write(to: game.appendingPathComponent("Sources/Game.ada"))
        var settings = ProjectSystem.defaultProject(projectName: "Mirror", buildSystem: .adaScript)
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        settings.build.configuration = "debug"
        settings.build.adaScriptDefines = ["DEMO"]
        try EditorSceneModel.default(projectName: "Mirror").encodedYAML()
            .write(to: game.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: game)
        for configuration in [AdaScriptBuildContext.Configuration.debug, .release, .debug] {
            let snapshot = try await EditorPlayerProjectPackager.prepare(at: game, configuration: configuration)
            let marker = Data("private-adapter".utf8)
            #expect(snapshot.files.contains { $0.data.range(of: marker) != nil } == (configuration == .debug))
            let installed = try snapshot.install(in: root.appendingPathComponent("Device"))
            let received = try ProjectSystem.loadProject(at: installed)
            for device in [AdaScriptPlatform.android, .iOS] {
                let context = received.scriptContext(platform: device)
                let artifact = try EditorAdaScriptProjectBuilder().prepare(project: received, at: installed, context: context)
                let code = artifact.sources.map(\.source).joined()
                #expect(code.contains("private-adapter") == (configuration == .debug))
                #expect(code.contains("android-adapter") == (configuration == .release && device == .android))
                #expect(code.contains("ios-adapter") == (configuration == .release && device == .iOS))
                #expect(!code.contains("OtherHost.ada"))
            }
        }
        #expect(try Data(contentsOf: pin) == bytes)
        #expect(try String(contentsOf: location, encoding: .utf8) == adapter)
    }

    private func portableGame(at game: URL) throws -> AdaProject {
        for directory in ["Sources", "Assets"] {
            try FileManager.default.createDirectory(at: game.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        var settings = ProjectSystem.defaultProject(projectName: "Mirror", buildSystem: .adaScript)
        settings.run.destination = .macOS
        settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
        try EditorSceneModel.default(projectName: "Mirror").encodedYAML()
            .write(to: game.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(settings, at: game)
        return settings
    }

    @Test
    func senderDoesNotCertifyTheReceiversOSOrEngine() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let game = root.appendingPathComponent("Game")
        _ = try portableGame(at: game)
        let file = game.appendingPathComponent("Sources/Game.ada")
        let cache = root.appendingPathComponent("Device")
        let builder = EditorAdaScriptProjectBuilder()
        let suffix = "\n#if os(iOS)\nfunc touchOnly() {}\n#endif\n"
        for condition in ["", suffix] {
            for (subject, minimum) in [("macOS", "27"), ("AdaEngine", "2.1")] {
                let script = """
                @available(\(subject), \(minimum), *)
                func modern() { return 1; }
                @system class Session { func update(context) { modern(); } }
                """ + condition
                try Data(script.utf8).write(to: file)
                let snapshot = try? await EditorPlayerProjectPackager.prepare(at: game)
                #expect(snapshot != nil, Comment(rawValue: script))
                guard let snapshot else { continue }
                let installed = try snapshot.install(in: cache)
                let receiver = try ProjectSystem.loadProject(at: installed)
                for platform in [AdaScriptPlatform.iOS, .android] {
                    let context = receiver.scriptContext(platform: platform, engineVersion: .init(2, 1))
                    let output = try builder.prepare(project: receiver, at: installed, context: context)
                    #expect(output.sources.first?.source.contains("@available") == true)
                }
                let incompatible = receiver.scriptContext(platform: .macOS, engineVersion: .init(2))
                #expect(throws: AdaScriptConditionDiagnostic.self) {
                    try builder.prepare(project: receiver, at: installed, context: incompatible)
                }
                #expect(try String(contentsOf: file, encoding: .utf8) == script)
            }
        }
    }

    @Test
    func portableValidationKeepsUnconditionalChecksAndThePreviousGame() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let game = root.appendingPathComponent("Game")
        var settings = try portableGame(at: game)
        let file = game.appendingPathComponent("Sources/Game.ada")
        let valid = "@system class Session { func update(context) {} }"
        try Data(valid.utf8).write(to: file)
        let previous = try await EditorPlayerProjectPackager.prepare(at: game)
        let installed = try previous.install(in: root.appendingPathComponent("Device"))
        for suffix in ["", "\n#if os(iOS)\nfunc touchOnly() {}\n#endif\n"] {
            for invalid in [
                "@available(AdaStudio, 0, *) func changed() {}\n@system class Session { func update(context) { changed(); } }",
                "import { missing } from \"./Missing.ada\";\n" + valid,
                "@available(AdaEngine, 2..1, *) func changed() {}\n" + valid
            ] {
                try Data((invalid + suffix).utf8).write(to: file)
                await #expect(throws: (any Error).self) { try await EditorPlayerProjectPackager.prepare(at: game) }
            }
            settings.runtime.entry = AdaProjectRuntimeEntry(view: "HUD")
            try ProjectSystem.saveProject(settings, at: game)
            try Data((valid + suffix).utf8).write(to: file)
            let context = settings.scriptContext(platform: .android)
            let transfer = try AdaScriptConditionalCompilation.transfer(
                sources: [.init(path: "Game.ada", source: valid + suffix)], context: context
            )
            #expect(throws: EditorAdaScriptProjectBuildError.uiViewsUnavailable) {
                try EditorAdaScriptProjectBuilder().validateTransfer(transfer, project: settings, at: game, context: context)
            }
            settings.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Main.ascn")
            try ProjectSystem.saveProject(settings, at: game)
        }
        let original = installed.appendingPathComponent("PlayerSources/Game.ada")
        #expect(try String(contentsOf: original, encoding: .utf8) == valid)
        let receiver = try ProjectSystem.loadProject(at: installed)
        let output = try EditorAdaScriptProjectBuilder().prepare(project: receiver, at: installed, context: receiver.scriptContext(platform: .android))
        #expect(output.report.systemCount == 1)
    }
}
