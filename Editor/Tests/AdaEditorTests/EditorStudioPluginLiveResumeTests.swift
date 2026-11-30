#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import AdaUIDescription
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing

@testable import AdaEditor

/// Interrupts a real HTTPS transfer and resumes it with a range request.
/// Requires network access; enable with ADA_LIVE_NETWORK_TESTS=1.
@Suite(
    "Studio plugin live resume",
    .enabled(if: ProcessInfo.processInfo.environment["ADA_LIVE_NETWORK_TESTS"] == "1")
)
struct EditorStudioPluginLiveResumeTests {
    private static let url = "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/"
        + "e124e8d8d7330a5372bc2b4d00d39a4a9d7997ea/Models/Sponza/glTF/Sponza.bin"
    private static let length = 9_528_220

    /// The expected digest comes from an independent, uninterrupted download of the same pinned file.
    private static func referenceDigest() async throws -> String {
        let (data, _) = try await URLSession(configuration: .ephemeral).data(from: #require(URL(string: url)))
        #expect(data.count == length)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Test func pausedTransferResumesFromSavedBytesAndVerifiesDigest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioLiveResume-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try EditorStudioPluginStorage(project: root, plugin: "studio.network-live")
        let rules = Data(#"{"rules": [{"url": "https://raw.githubusercontent.com/KhronosGroup/**", "methods": ["GET"], "operations": ["download"]}]}"#.utf8)
        let policy = try JSONDecoder().decode(EditorStudioNetworkPolicy.self, from: rules)
        let queue = EditorStudioPluginNetworkQueue(service: EditorStudioNetworkService(storage: storage, access: EditorStudioPluginAccess(), policy: policy))
        let digest = try await Self.referenceDigest()
        let events = NetworkEventLog()
        let operation = try JSONDecoder().decode(UIValue.self, from: Data(#"""
        {"kind": "download", "url": "\#(Self.url)", "id": "sponza", "options": {"length": \#(Self.length), "sha256": "\#(digest)"}}
        """#.utf8))
        let first = try await queue.submit(operation) { event in events.withLock { $0.append(event) } }
        try await Self.wait { events.withLock { $0.last?.bytes ?? 0 } >= 1_500_000 }
        try await queue.submit(.object(["kind": .string("pause"), "id": .string("sponza")])) { _ in }
        #expect(await queue.snapshot(first)?.status == .paused)
        let partial = try #require(FileManager.default.enumerator(at: storage.directory, includingPropertiesForKeys: [.fileSizeKey])?
            .allObjects.compactMap { $0 as? URL }.first { $0.lastPathComponent == "partial" })
        let saved = try #require(try partial.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(saved >= 1_500_000 && saved < Self.length)

        events.withLock { $0.removeAll() }
        let second = try await queue.submit(operation) { event in events.withLock { $0.append(event) } }
        try await Self.wait(seconds: 180) { await queue.snapshot(second)?.status.isTerminal == true }
        let delivered = events.withLock { $0 }
        let completed = try #require(delivered.last)
        #expect(completed.status == .completed, "\(completed.error ?? "")")
        let firstProgress = try #require(delivered.compactMap(\.bytes).first)
        #expect(firstProgress >= Int64(saved), "Resumed progress starts at the saved byte count")
        let file = try await queue.service.file(try #require(completed.file))
        #expect(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == Self.length)
        print("Live resume: paused at \(saved) bytes, resumed from \(firstProgress), completed \(Self.length) bytes with SHA-256 verified.")
    }

    private static func wait(seconds: Int = 120, _ condition: () async -> Bool) async throws {
        for _ in 0..<(seconds * 20) {
            if await condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("Timed out waiting for the live transfer")
    }
}
