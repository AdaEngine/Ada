import Foundation
import Testing

@testable import AdaEditor

@Suite("Steamworks addon ZIP installation")
struct EditorSteamworksAddonTests {
    #if os(Windows) && arch(x86_64)
    @Test @MainActor func installsTheStoreZIPIntoTheSelectedProject() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = try project(in: directory, named: "Chosen Game")
        let otherGame = try project(in: directory, named: "Other Game")
        let zip = try archive(in: directory, version: "1.0.0")

        do {
            let id = try EditorStudioPluginInstaller.install(zip, in: game, expectedVersion: "1.0.0")
            #expect(id == "steamworks")
        } catch {
            Issue.record("The valid Steamworks Store ZIP must install: \(error)")
        }
        #expect(try EditorSteamworksAddon.installed(in: game)?.version == "1.0.0")
        #expect(try EditorSteamworksAddon.installed(in: otherGame) == nil)
        #expect(try !ProjectSystem.loadProject(at: game).runtime.plugins.settings.steamworks.enabled)
        #expect(!FileManager.default.fileExists(atPath: game.appendingPathComponent("Sources/AchievementExample.ada").path))
    }

    @Test @MainActor func preservesSettingsAcrossUpdateAndDisablesOnRemoval() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = try project(in: directory, named: "Chosen Game")
        var metadata = try ProjectSystem.loadProject(at: game)
        let store = UUID()
        let first = try archive(in: directory, version: "1.0.0")
        _ = try EditorStudioPluginInstaller.install(first, in: game, storeAsset: store)
        let configuration = AdaProjectSteamworksSettings(enabled: true, appID: 480)
        metadata.runtime.plugins.settings.steamworks = configuration
        try ProjectSystem.saveProject(metadata, at: game)

        let update = try archive(in: directory, version: "1.1.0")
        #expect(throws: EditorSteamworksAddon.Failure.self) {
            try EditorStudioPluginInstaller.install(update, in: game, storeAsset: UUID())
        }
        #expect(try EditorSteamworksAddon.installed(in: game)?.version == "1.0.0")
        _ = try EditorStudioPluginInstaller.install(update, in: game, requiresExisting: true, storeAsset: store)
        let installed = try EditorSteamworksAddon.installed(in: game)
        let receipt = try #require(installed)
        #expect(receipt.version == "1.1.0")
        #expect(try ProjectSystem.loadProject(at: game).runtime.plugins.settings.steamworks == configuration)

        let invalid = try archive(in: directory, version: "1.2.0", invalidMember: "steam_api64.dll")
        #expect(throws: EditorStudioPluginManifest.Failure.self) {
            try EditorStudioPluginInstaller.install(invalid, in: game)
        }
        #expect(try EditorSteamworksAddon.installed(in: game) == receipt)
        try EditorSteamworksAddon.uninstall(receipt, in: game)
        #expect(try EditorSteamworksAddon.installed(in: game) == nil)
        #expect(try ProjectSystem.loadProject(at: game).runtime.plugins.settings.steamworks == .init(appID: 480))
    }
    #endif

    @Test func keepsSDKSelectionLocalAndScopedToTheSelectedProject() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = try project(in: directory, named: "Game")
        let otherGame = try project(in: directory, named: "Another Game")
        let folder = directory.appendingPathComponent("Steamworks SDK", isDirectory: true)
        let suite = "editor.steamworks.test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let metadata = ProjectSystem.metadataURL(forProjectAt: game)
        let before = try Data(contentsOf: metadata)
        try EditorSteamworksAddon.rememberSDKFolder(folder, in: game, defaults: defaults)
        #expect(EditorSteamworksAddon.sdkFolder(in: game, defaults: defaults)?.standardizedFileURL == folder.standardizedFileURL)
        #expect(EditorSteamworksAddon.sdkFolder(in: otherGame, defaults: defaults) == nil)
        #expect(try Data(contentsOf: metadata) == before)
    }

    @Test func validatesAppIDBeforeSavingProjectSettings() throws {
        let runtime = AdaProjectRuntime()
        var draft = EditorRuntimeSettingsDraft(runtime: runtime)
        draft.steamworksEnabled = true
        for invalid in ["", "0", "+480", "4294967296", "480.0"] {
            draft.steamworksAppID = invalid
            #expect(throws: EditorRuntimeSettingsDraftError.invalidSteamworksAppID) { try draft.applying(to: runtime) }
        }
        draft.steamworksAppID = " 480 "
        #expect(try draft.applying(to: runtime).plugins.settings.steamworks == .init(enabled: true, appID: 480))
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func project(in directory: URL, named name: String) throws -> URL {
        let root = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try ProjectSystem.createDefaultProject(at: root, buildSystem: .adaScript)
        return root
    }

    private func archive(in directory: URL, version: String, invalidMember: String? = nil) throws -> URL {
        var files = [
            ("runtime-addon.json", #"{"schemaVersion":1,"id":"steamworks","version":"\#(version)"}"#),
            ("README.md", "An optional runtime addon."),
            ("LICENSE", "A test license."),
            ("AchievementExample.ada", "// Copy this example only when requested.")
        ]
        if let invalidMember { files.append((invalidMember, "Native payload")) }
        let archive = directory.appendingPathComponent(version + ".zip")
        try EditorPublicationZIP.encode(files.map { .init(path: $0.0, data: Data($0.1.utf8)) }).write(to: archive)
        return archive
    }
}
