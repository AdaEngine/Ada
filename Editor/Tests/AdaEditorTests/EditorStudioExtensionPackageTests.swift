import Crypto
import Foundation
import Testing

@testable import AdaEditor

enum StudioExtensionTestExecutable {
    static func header(for platform: EditorStudioExtensionPlatform) -> Data {
        var data = Data(repeating: 0, count: 128)
        switch platform {
        case .windowsX64:
            data.replaceSubrange(0..<2, with: [0x4d, 0x5a])
            data[60] = 64
            data.replaceSubrange(64..<70, with: [0x50, 0x45, 0, 0, 0x64, 0x86])
            data[86] = 2
            data.replaceSubrange(88..<90, with: [0x0b, 2])
        case .linuxX64:
            data.replaceSubrange(0..<7, with: [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1])
            data[16] = 3
            data[18] = 0x3e
        }
        return data
    }
}

@Suite
struct EditorStudioExtensionPackageTests {
    @Test
    func acceptsNativeWindowsManifest() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        let payload = toolPayload()
        try write(payload, signer: signer, to: archive, metadata: [
            "protocolVersion": 4, "worker": "worker.exe", "transport": "native",
        ])
        #expect((try? EditorStudioExtensionManifest.verify(
            EditorStudioExtensionManifest.open(archive), keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0"
        )) != nil, "A signed native worker for Windows is accepted.")
    }

    @Test
    func acceptsLinuxManifestAndRejectsCrossPlatformInstallation() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        try write(toolPayload(worker: "worker"), signer: signer, to: archive, metadata: ["platform": "linux-x64", "worker": "worker"])
        let contents = try EditorStudioExtensionManifest.open(archive)
        let keys = [signer.publicKey.rawRepresentation]
        let installed = try EditorStudioExtensionManifest.verify(contents, keys: keys, studioVersion: "1.2.0", host: .linuxX64)
        #expect(installed.manifest.platform == .linuxX64)
        #expect(throws: EditorStudioExtensionError.incompatiblePackage) {
            try EditorStudioExtensionManifest.verify(contents, keys: keys, studioVersion: "1.2.0", host: .windowsX64)
        }
    }

    @Test
    func rejectsPreviousPackageProtocol() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        try write(toolPayload(), signer: signer, to: archive, metadata: ["protocolVersion": 3, "transport": "wsl"])
        let contents = try EditorStudioExtensionManifest.open(archive)
        #expect(throws: EditorStudioExtensionError.incompatiblePackage) {
            try EditorStudioExtensionManifest.inspect(contents, studioVersion: "1.2.0", host: .windowsX64)
        }
    }

    @Test
    func acceptsSignedScriptAndPanel() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        let payload = [
            "worker.exe": StudioExtensionTestExecutable.header(for: .windowsX64),
            "Motion.ada": Data("""
                @tool(id: "org.example.motion-fixture", name: "Fixture", api: 2, platforms: ["windows"], permissions: ["editor.animations.read"])
                class Motion {
                    func activate(editor) { editor.addPanel(id: "main", title: "Fixture", location: "right", ui: "Motion.ui"); }
                }
                """.utf8),
            "Motion.ui": Data("format: ada.ui\nschemaVersion: 1\nroot: {id: main, type: VStack}\n".utf8),
        ]
        try write(payload, signer: signer, to: archive)
        #expect((try? EditorStudioExtensionManifest.verify(
            EditorStudioExtensionManifest.open(archive), keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0"
        )) != nil, "A signed package must be able to supply a Studio tool and its UI.")
    }

    @Test
    func acceptsAnIndependentPublisherAndRejectsTampering() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        let payload = toolPayload()
        try write(payload, signer: signer, to: archive)

        let verified = try? EditorStudioExtensionManifest.verify(
            EditorStudioExtensionManifest.open(archive), keys: [signer.publicKey.rawRepresentation], studioVersion: "editor-v1.2.0-20261204"
        )
        #expect(verified?.manifest.extensionID == "org.example.motion-fixture")
        #expect(verified?.manifest.version == "1.1.0")
        #expect(verified?.schema.placement == nil)

        if var contents = try? EditorStudioExtensionManifest.open(archive) {
            let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.verify(contents, keys: [other], studioVersion: "1.2.0")
            }
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.0.0")
            }
            contents["worker.exe"] = Data("tampered worker".utf8)
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0")
            }
        }
    }

    @Test(arguments: ["menuBar", "panel.left", "panel.right", "workspace", "contextMenu"])
    func validatesSignedPlacement(_ placement: String) throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        let payload = toolPayload(placement: placement)
        try write(payload, signer: signer, to: archive)
        let contents = try EditorStudioExtensionManifest.open(archive)
        if placement == "contextMenu" {
            #expect(throws: EditorStudioExtensionError.invalidPackage) {
                try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0")
            }
        } else {
            let manifest = try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0")
            #expect(manifest.schema.placement?.rawValue == placement)
            #expect(manifest.schema.icon == "animation")
            #expect(manifest.schema.context?.rawValue == "asset.model3D")
        }
    }

    private func toolPayload(placement: String? = nil, worker: String = "worker.exe") -> [String: Data] {
        let declaration = placement.map { ", placement: \"\($0)\", icon: \"animation\", context: \"asset.model3D\"" } ?? ""
        return [
            worker: StudioExtensionTestExecutable.header(for: worker.hasSuffix(".exe") ? .windowsX64 : .linuxX64),
            "Motion.ada": Data("""
                @tool(id: "org.example.motion-fixture", name: "Fixture", api: 2, platforms: ["windows", "linux"], permissions: ["editor.animations.read"]\(declaration))
                class Motion {
                    func activate(editor) { editor.addPanel(id: "main", title: "Fixture", location: "right", ui: "Motion.ui"); }
                    func onExtensionEvent(editor, event) {}
                }
                """.utf8),
            "Motion.ui": Data("format: ada.ui\nschemaVersion: 1\nroot: {id: main, type: VStack}\n".utf8),
        ]
    }

    private func write(
        _ payload: [String: Data], signer: Curve25519.Signing.PrivateKey, to archive: URL, metadata: [String: Any] = [:]
    ) throws {
        let base: [String: Any] = [
            "extensionID": "org.example.motion-fixture", "platform": "windows-x64", "version": "1.1.0",
            "minimumStudioVersion": "1.2.0", "protocolVersion": 4, "worker": "worker.exe",
            "transport": "native", "entryPoint": "Motion.ada",
            "publisherKey": signer.publicKey.rawRepresentation.base64EncodedString(),
            "capability": "animation.generate",
            "files": payload.mapValues(EditorStudioExtensionManifest.digest),
        ]
        let manifest = try JSONSerialization.data(withJSONObject: base.merging(metadata) { _, value in value })
        let files = [
            "manifest.json": manifest, "manifest.sig": try signer.signature(for: manifest),
        ].merging(payload) { _, payload in payload }
        try EditorPublicationZIP.encode(files.map { .init(path: $0.key, data: $0.value) }).write(to: archive)
    }
}
