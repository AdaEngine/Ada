#if os(macOS) && canImport(GravityAOT)
import Foundation
import Testing

@testable import AdaEditor

@Suite struct EditorAppleBuildTests {
    @Test @MainActor func identitiesAndFiltering() throws {
        let json = """
        {"devices":{"com.apple.CoreSimulator.SimRuntime.xrOS-26-5":[
          {"udid":"a","name":"Apple Vision Pro","isAvailable":true},
          {"udid":"b","name":"Apple Vision Pro","isAvailable":true},
          {"udid":"c","name":"Old","isAvailable":false}],
          "com.apple.CoreSimulator.SimRuntime.iOS-18-0":[{"udid":"d","name":"iPad","isAvailable":true}]}}
        """
        let choices = try EditorAppleDestination.parseSimulators(Data(json.utf8), platform: .visionOS)
        #expect(choices.count == 2)
        #expect(Set(choices.map(\.id)).count == 2)
        #expect(choices.allSatisfy { $0.matches("vision pro 26") })
        #expect(!choices.contains { $0.matches("iPhone") })
        let hardware = """
        [{"identifier":"a","name":"Apple Vision Pro","platform":"com.apple.platform.xros","simulator":false,"available":true,"interface":"network","operatingSystemVersion":"26.5 (23A)"}]
        """
        let device = try #require(EditorAppleDestination.parseHardware(Data(hardware.utf8), platform: .visionOS).first)
        #expect(device.wireless)
        #expect(device.matches("vision 26.5"))
        #expect(!EditorAppleDestination.Platform.visionOS.supports("2.5"))
        #expect(!EditorAppleDestination.Platform.iOS.supports("17.4"))
        #expect(device.id != choices.first?.id)
    }

    @Test @MainActor func workspaceHistory() throws {
        let key = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let store = EditorAppleDestinations(defaults: defaults)
        store.restore(project: "/Game", configuration: nil)
        for index in 1...7 {
            store.choose(.init(platform: .iOS, kind: .simulator, udid: String(index), name: "iPhone"))
        }
        let restored = EditorAppleDestinations(defaults: defaults)
        restored.restore(project: "/Game", configuration: nil)
        #expect(restored.recent.count == 5)
        #expect(restored.selected?.udid == "7")
        restored.clearRecent()
        #expect(restored.recent.isEmpty)
        #expect(restored.selected?.udid == "7")
        restored.restore(project: "/Game", configuration: "alternate")
        #expect(restored.selected == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_APPLE_TEST_PROJECT"] != nil))
    func prepareActualGame() async throws {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(environment["ADA_APPLE_TEST_PROJECT"])).standardizedFileURL
        let stage = URL(fileURLWithPath: try #require(environment["ADA_APPLE_TEST_STAGE"]))
        let engine = try #require(EditorEngineSource.locate())
        let tools = EditorAppleTools(runner: EditorProcessRunner(), environment: [:])
        let settings = try ProjectSystem.loadProject(at: root)
        for platform in [EditorAppleDestination.Platform.visionOS, .iOS] {
            let folder = stage.appendingPathComponent(platform.rawValue + "-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            print("Preparing game at " + folder.path)
            let target = try #require(try await tools.discover(platform, devices: false).first)
            let build = EditorAppleBuild(tools: tools, target: target, root: root, project: settings, engine: engine)
            try await build.prepare(at: folder)
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("StudioGame.xcodeproj/project.pbxproj").path))
        }
    }
}
#endif

#if os(macOS) && canImport(SAGAMetal) && canImport(GravityAOT)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Math

@Suite struct ApplePickerSnapshotTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_APPLE_SNAPSHOT"] != nil))
    func capturePicker() async throws {
        let renderer = try EditorUISnapshotRenderer()
        let root = try #require(ProcessInfo.processInfo.environment["ADA_APPLE_SNAPSHOT"])
        let model = EditorViewModel(project: EditorProjectReference(name: "Example", path: root))
        model.appleDestinations.restore(project: UUID().uuidString, configuration: nil)
        model.appleDestinations.refresh()
        while model.appleDestinations.pending > 0 { try await Task.sleep(for: .milliseconds(100)) }
        let target = try #require(model.appleDestinations.targets.first { $0.platform == .visionOS && $0.kind == .simulator })
        model.appleDestinations.choose(target)
        model.selectedRunDestination = .visionOS
        let size = Size(width: 404, height: 720)
        let container = UIContainerView(
            rootView: EditorAppleDestinationMenu(model: model, dismiss: {})
                .environment(\.metrics, AdaEngineStyleLayoutMetrics(size: size)).theme(.adaEditor)
        )
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Destination.Filter"))
        try await renderer.render(container).writePNG(to: URL(fileURLWithPath: root).appendingPathComponent("picker.png"))
    }
}
#endif

#if os(macOS) && canImport(GravityAOT)
@Suite struct AppleSimulatorPlayTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_STUDIO_SIMULATOR_TEST_ID"] != nil))
    func playAndStop() async throws {
        let env = ProcessInfo.processInfo.environment
        let udid = try #require(env["ADA_STUDIO_SIMULATOR_TEST_ID"])
        let path = try #require(env["ADA_APPLE_TEST_PROJECT"])
        let original = URL(fileURLWithPath: path).standardizedFileURL
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent(".ada"), withIntermediateDirectories: true)
        for file in [".ada/project.json", "Assets", "Sources", "Plugins"] where fm.fileExists(atPath: original.appendingPathComponent(file).path) {
            try fm.copyItem(at: original.appendingPathComponent(file), to: root.appendingPathComponent(file))
        }
        let model = EditorViewModel(project: EditorProjectReference(name: "Game", path: root.path))
        let tools = EditorAppleTools(runner: EditorProcessRunner(), environment: [:])
        let platform: EditorAppleDestination.Platform = env["ADA_TEST_PLATFORM"] == "iOS" ? .iOS : .visionOS
        let available = try await tools.discover(platform, devices: false)
        let target = try #require(available.first { $0.udid == udid })
        let metadata = root.appendingPathComponent(".ada/project.json")
        let before = try Data(contentsOf: metadata)
        model.selectAppleDestination(target)
        let savedDestination = try ProjectSystem.loadProject(at: root).run.destination
        #expect(model.canRunFromToolbar)
        model.runFromToolbar()
        defer { if model.appleBuildActive { model.stopFromToolbar() } }
        for _ in 0..<900 {
            if case let .running(title) = model.workspaceStatus, title.hasPrefix(L10n.tr("Running")) { break }
            if !model.appleBuildActive { break }
            try await Task.sleep(for: .seconds(1))
        }
        print("Studio Play status", model.workspaceStatus)
        try #require(model.workspaceStatus == .running(L10n.tr("Running") + " · " + target.title))
        try #require(model.appleBuildActive)
        try await Task.sleep(for: .seconds(8))
        #expect(model.appleBuildActive)
        model.stopFromToolbar()
        await model.workspaceTask?.value
        #expect(!model.isProjectRunning)
        #expect(model.workspaceStatus == .cancelled)
        #expect(try Data(contentsOf: metadata) == before)
        model.saveProjectSettings()
        #expect(try ProjectSystem.loadProject(at: root).run.destination == savedDestination)
    }
}
#endif
