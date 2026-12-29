#if (os(Windows) || os(Linux)) && arch(x86_64)
@testable import AdaEditor
import AdaScripting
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
        try Data("damaged native library".utf8).write(to: library)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        }
        try EditorNativeExtensions.install(package, in: project)
        #expect(try EditorNativeExtensions.payload(in: project, needsApproval: true).declarations.apis[record.id]?.namespace == "ScoreTools")
        try EditorNativeExtensions.remove(enabled, in: project)
        #expect(try EditorNativeExtensions.receipts(in: project).isEmpty)
    }

    #if os(Windows)
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"] != nil))
    func configuredStoreZIPPinsItsLocalDependencyAndPortableValues() throws {
        let fixtures = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"])
        let source = URL(fileURLWithPath: fixtures, isDirectory: true)
        let archive = source.appendingPathComponent("configured-tools.zip")
        let path = "bin/windows-x64/score-support.dll"
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("x79-\(UUID().uuidString.prefix(8))")
        let project = root.appendingPathComponent("Game")
        let dependency = root.appendingPathComponent("Local/bin/score-support.dll")
        try files.createDirectory(at: dependency.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        _ = try ProjectSystem.createDefaultProject(at: project, buildSystem: .adaScript)
        let id = try EditorStudioPluginInstaller.install(archive, in: project, expectedVersion: "1.0.0")
        #expect(id == "example.configured-tools")
        let record = try #require(try EditorNativeExtensions.receipts(in: project).first)
        #expect(!record.enabled)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.approvalFingerprint(record, in: project)
        }

        let bytes = try Data(contentsOf: source.appendingPathComponent("score-support.dll"))
        try bytes.write(to: dependency)
        var configuration = try EditorNativeExtensions.configuration(for: record, in: project)
        configuration.values = ["bonus": 17, "limit": 25]
        configuration.sources = [path: root.appendingPathComponent("Local")]
        try EditorNativeExtensions.configure(configuration, for: record, in: project)
        let configured = try #require(try EditorNativeExtensions.receipts(in: project).first)
        let fingerprint = try EditorNativeExtensions.approvalFingerprint(configured, in: project)

        var revised = bytes
        revised.append(0x79)
        try revised.write(to: dependency)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            try EditorNativeExtensions.setEnabled(true, record: configured, in: project, approveNew: true, approvedFingerprint: fingerprint)
        }
        try bytes.write(to: dependency)
        try EditorNativeExtensions.setEnabled(true, record: configured, in: project, approveNew: true, approvedFingerprint: fingerprint)
        let payload = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        #expect(payload.declarations.apis[id]?.namespace == "ConfiguredTools")
        let staged = root.appendingPathComponent("Portable")
        let packages = try payload.stage(in: staged)
        #expect(try Data(contentsOf: staged.appendingPathComponent("extensions/\(id)/\(path)")) == bytes)
        let portable = try #require(try EditorNativeExtensions.payload(in: staged, needsApproval: false).entries.first)
        #expect(portable.record.fingerprint == fingerprint)
        #expect(portable.record.settings == ["bonus": 17, "limit": 25])
        let session = try AdaScriptNativeExtensionSession.start(packages)
        session.shutdown()

        let update = try EditorNativeExtensions.preview(zip: source.appendingPathComponent("configured-tools-update.zip"))
        let replacementApproval = try EditorNativeExtensions.approvalFingerprint(update, in: project)
        try EditorNativeExtensions.install(update, in: project, approveReplacement: true, approvedFingerprint: replacementApproval)
        let updated = try #require(try EditorNativeExtensions.receipts(in: project).first)
        #expect(updated.version == "1.1.0")
        #expect(updated.settings == ["bonus": 17])
        #expect(try EditorNativeExtensions.payload(in: project, needsApproval: true).entries.count == 1)

        try files.removeItem(at: dependency)
        #expect(throws: EditorNativeExtensions.Failure.self) {
            _ = try EditorNativeExtensions.payload(in: project, needsApproval: true)
        }
        let active = try #require(try EditorNativeExtensions.receipts(in: project).first)
        try EditorNativeExtensions.remove(active, in: project)
        _ = try EditorStudioPluginInstaller.install(archive, in: project)
        let reinstalled = try #require(try EditorNativeExtensions.receipts(in: project).first)
        #expect(!EditorNativeExtensions.isApproved(reinstalled, in: project))
    }
    #endif
}
#endif
