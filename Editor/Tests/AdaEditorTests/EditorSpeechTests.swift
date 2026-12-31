#if os(Windows) || os(Linux)
import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite("Signed TinyASR speech extension")
struct EditorSpeechTests {
    @Test func rejectsAnExhaustedReleaseBudget() throws {
        let file = URL(fileURLWithPath: #filePath)
        #expect(throws: EditorStudioExtensionError.invalidPackage) {
            try EditorStudioExtensionManifest.read(file, limit: 0)
        }
    }

    @Test("Grant applies to one project and installed content is rechecked before launch",
          .enabled(if: ProcessInfo.processInfo.environment["ADA_VOICE_PACKAGES"] != nil))
    @MainActor
    func installedRelease() async throws {
        let packages = try #require(ProcessInfo.processInfo.environment["ADA_VOICE_PACKAGES"])
        let host = try #require(EditorStudioExtensionPlatform.current)
        let archive = URL(fileURLWithPath: packages).appendingPathComponent("TinyASR-\(host.rawValue).zip")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Голос Ada \(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EditorStudioExtensionStore(root: root, studioVersion: "1.0.0")
        let candidate = try await store.inspect(archive)
        let item = try await store.install(candidate)
        let project = root.appendingPathComponent("First")
        let grants = EditorStudioExtensionViewModel()
        #expect(!grants.isEnabled(item, project: project))
        grants.enable(item, project: project)
        #expect(grants.isEnabled(item, project: project))
        #expect(!grants.isEnabled(item, project: root.appendingPathComponent("Second")))
        let update = EditorStudioExtensionStore.InventoryItem(manifest: item.manifest, schema: item.schema, release: "new")
        #expect(!grants.isEnabled(update, project: project))
        grants.revoke(item, project: project)
        #expect(!grants.isEnabled(item, project: project))
        let worker = try await store.withWorker(for: item) { $0 }
        #expect(FileManager.default.isExecutableFile(atPath: worker.path))
        try Data([0]).write(to: worker.deletingLastPathComponent().appendingPathComponent("silero_vad.onnx"))
        await #expect(throws: EditorStudioExtensionError.invalidPackage) {
            try await store.withWorker(for: item) { _ in Issue.record("Ran a modified extension") }
        }
    }

    @Test("The two release packages have separate signed platform bindings",
          .enabled(if: ProcessInfo.processInfo.environment["ADA_VOICE_PACKAGES"] != nil))
    func signedPackages() throws {
        let root = try #require(ProcessInfo.processInfo.environment["ADA_VOICE_PACKAGES"])
        for host in [EditorStudioExtensionPlatform.windowsX64, .linuxX64] {
            let url = URL(fileURLWithPath: root).appendingPathComponent("TinyASR-\(host.rawValue).zip")
            var files = try EditorStudioExtensionManifest.open(url)
            let inspected = try? EditorStudioExtensionManifest.inspect(files, studioVersion: "1.0.0", host: host)
            #expect(inspected?.manifest.capability == "speech.transcribe")
            let other: EditorStudioExtensionPlatform = host == .windowsX64 ? .linuxX64 : .windowsX64
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.inspect(files, studioVersion: "1.0.0", host: other)
            }
            files["en-ru-uk.tzf"] = Data([1])
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.inspect(files, studioVersion: "1.0.0", host: host)
            }
        }
    }

    @Test("A self-signed package cannot become the speech provider")
    func unauthorizedPublisher() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let files = [
            "voice": StudioExtensionTestExecutable.header(for: .linuxX64),
            "en-ru-uk.tzf": Data([1]), "silero_vad.onnx": Data([1]),
            "LICENSE": Data([1]), "LICENSE.Silero": Data([1]), "NOTICE": Data([1])
        ]
        let fields: [String: Any] = [
            "extensionID": "org.adaengine.tinyasr", "worker": "voice", "entryPoint": "voice",
            "version": "1.0.0", "protocolVersion": 4, "minimumStudioVersion": "0.0.0",
            "capability": "speech.transcribe", "transport": "native", "platform": "linux-x64",
            "publisherKey": signer.publicKey.rawRepresentation.base64EncodedString(),
            "files": files.mapValues(EditorStudioExtensionManifest.digest)
        ]
        let manifest = try JSONSerialization.data(withJSONObject: fields)
        var contents = files
        contents["manifest.json"] = manifest
        contents["manifest.sig"] = try signer.signature(for: manifest)
        #expect(throws: (any Error).self) {
            try EditorStudioExtensionManifest.inspect(contents, studioVersion: "1.0.0", host: .linuxX64)
        }
    }
}
#endif
