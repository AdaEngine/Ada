#if os(Windows) && arch(x86_64)
@testable import AdaEditor
import Foundation
import Testing

@Suite("Native extension project installation")
struct EditorNativeExtensionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"] != nil))
    func installsDisabledAndRequiresApprovalForCopiedProjects() throws {
        let fixtures = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"])
        let archive = URL(fileURLWithPath: fixtures, isDirectory: true).appendingPathComponent("score-tools.zip")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("x77-\(UUID().uuidString.prefix(8))")
        let project = root.appendingPathComponent("Game")
        let copied = root.appendingPathComponent("Copy")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try EditorNativeExtensions.preview(zip: archive)
        try EditorNativeExtensions.install(package, in: project)
        let installed = try EditorNativeExtensions.receipts(in: project)
        let record = try #require(installed.first)
        #expect(!record.enabled)
        #expect(record.id == "example.score-tools")
        #expect(FileManager.default.fileExists(atPath: project.appendingPathComponent("extensions/\(record.id)/\(record.library)").path))
        #expect(throws: EditorNativeExtensions.Failure.self) {
            try EditorNativeExtensions.setEnabled(true, record: record, in: project)
        }
        try EditorNativeExtensions.setEnabled(true, record: record, in: project, approveNew: true)
        let active = try EditorNativeExtensions.receipts(in: project)
        let enabled = try #require(active.first)
        let payload = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        #expect(payload.declarations.apis[record.id]?.namespace == "ScoreTools")
        try FileManager.default.copyItem(at: project, to: copied)
        #expect(try EditorNativeExtensions.hasEnabled(in: copied))
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.payload(in: copied, needsApproval: true)
        }
        let library = project.appendingPathComponent("extensions/\(record.id)/\(record.library)")
        try Data("damaged DLL".utf8).write(to: library)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        }
        try EditorNativeExtensions.install(package, in: project)
        #expect(try EditorNativeExtensions.payload(in: project, needsApproval: true).declarations.apis[record.id]?.namespace == "ScoreTools")
        try EditorNativeExtensions.remove(enabled, in: project)
        #expect(try EditorNativeExtensions.receipts(in: project).isEmpty)
    }

    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_STEAMWORKS_FIXTURES"] != nil))
    func steamworksStoreZIPRequiresApprovalOfTheResolvedSDK() throws {
        let fixtures = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_STEAMWORKS_FIXTURES"])
        let source = URL(fileURLWithPath: fixtures, isDirectory: true)
        let archive = source.appendingPathComponent("steamworks-native-1.0.0.zip")
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("x79-\(UUID().uuidString.prefix(8))")
        let project = root.appendingPathComponent("Game")
        let sdk = root.appendingPathComponent("SDK")
        let library = sdk.appendingPathComponent("redistributable_bin/win64/steam_api64.dll")
        try files.createDirectory(at: library.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        var settings = try ProjectSystem.createDefaultProject(at: project, buildSystem: .adaScript)
        settings.runtime.plugins.settings.steamworks.appID = 73
        try ProjectSystem.saveProject(settings, at: project)
        let id = try EditorStudioPluginInstaller.install(archive, in: project, expectedVersion: "1.0.0")
        #expect(id == EditorSteamworksAddon.nativeID)
        let records = try EditorNativeExtensions.receipts(in: project)
        let record = try #require(records.first)
        #expect(!record.enabled)
        #expect(throws: EditorSteamworksAddon.Failure.self) {
            _ = try EditorNativeExtensions.approvalFingerprint(record, in: project)
        }

        let valve = try Data(contentsOf: source.appendingPathComponent("steam_api64.dll"))
        try valve.write(to: library)
        try EditorSteamworksAddon.rememberSDKFolder(sdk, in: project)
        let fingerprint = try EditorNativeExtensions.approvalFingerprint(record, in: project)
        var revised = valve
        revised.append(0x79)
        try revised.write(to: library)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            try EditorNativeExtensions.setEnabled(true, record: record, in: project, approveNew: true, approvedFingerprint: fingerprint)
        }
        #expect(try !EditorNativeExtensions.hasEnabled(in: project))
        try valve.write(to: library)
        try EditorNativeExtensions.setEnabled(true, record: record, in: project, approveNew: true, approvedFingerprint: fingerprint)
        let payload = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        #expect(payload.declarations.apis[id]?.namespace == "SteamAchievements")
        let staged = root.appendingPathComponent("Portable")
        let stagedLibrary = staged.appendingPathComponent("extensions/\(id)/\(EditorSteamworksAddon.nativeSDKPath)")
        _ = try payload.stage(in: staged)
        #expect(try Data(contentsOf: stagedLibrary) == valve)
        #expect(try EditorNativeExtensions.payload(in: staged, needsApproval: false).entries.first?.record.fingerprint == fingerprint)
        try revised.write(to: library)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        }
        try files.removeItem(at: library)
        let active = try EditorNativeExtensions.receipts(in: project)
        try EditorNativeExtensions.remove(try #require(active.first), in: project)
        #expect(try EditorNativeExtensions.receipts(in: project).isEmpty)
        try valve.write(to: library)
        _ = try EditorStudioPluginInstaller.install(archive, in: project)
        let reinstalled = try EditorNativeExtensions.receipts(in: project)
        #expect(!EditorNativeExtensions.isApproved(try #require(reinstalled.first), in: project))
    }
}
#endif
