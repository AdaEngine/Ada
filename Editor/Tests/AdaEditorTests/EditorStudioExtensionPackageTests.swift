import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite
struct EditorStudioExtensionPackageTests {
    @Test
    func acceptsAnIndependentPublisherAndRejectsTampering() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        let payload = ["worker.sh": Data("#!/bin/bash\nexit 0\n".utf8)]
        try write(payload, signer: signer, to: archive)

        let verified = try? EditorStudioExtensionManifest.verify(
            EditorStudioExtensionManifest.open(archive), keys: [signer.publicKey.rawRepresentation], studioVersion: "editor-v1.2.0-20261204"
        )
        #expect(verified?.extensionID == "org.example.motion-fixture")
        #expect(verified?.version == "1.1.0")
        #expect(verified?.placement == nil)

        if var contents = try? EditorStudioExtensionManifest.open(archive) {
            let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.verify(contents, keys: [other], studioVersion: "1.2.0")
            }
            #expect(throws: (any Error).self) {
                try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.0.0")
            }
            contents["worker.sh"] = Data("tampered worker".utf8)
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
        let payload = ["worker.sh": Data("#!/bin/bash\nexit 0\n".utf8)]
        try write(payload, signer: signer, to: archive, metadata: ["placement": placement, "icon": "animation", "context": "asset.model3D"])
        let contents = try EditorStudioExtensionManifest.open(archive)
        if placement == "contextMenu" {
            #expect(throws: EditorStudioExtensionError.invalidPackage) {
                try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0")
            }
        } else {
            let manifest = try EditorStudioExtensionManifest.verify(contents, keys: [signer.publicKey.rawRepresentation], studioVersion: "1.2.0")
            #expect(manifest.placement?.rawValue == placement)
            #expect(manifest.icon == "animation")
            #expect(manifest.context?.rawValue == "asset.model3D")
        }
    }

    private func write(
        _ payload: [String: Data], signer: Curve25519.Signing.PrivateKey, to archive: URL, metadata: [String: String] = [:]
    ) throws {
        let base: [String: Any] = [
            "extensionID": "org.example.motion-fixture", "platform": "windows-x64", "version": "1.1.0",
            "minimumStudioVersion": "1.2.0", "protocolVersion": 2, "worker": "worker.sh", "distribution": "Ubuntu",
            "publisherKey": signer.publicKey.rawRepresentation.base64EncodedString(),
            "capability": "animation.generate",
            "panel": [
                "title": ["en": "Motion Fixture", "ru": "Пример движения"],
                "clipName": ["en": "Test motion", "ru": "Пробное движение"],
                "messages": ["generating": ["en": "Generating…", "ru": "Создаём движение…"]],
            ],
            "files": payload.mapValues(EditorStudioExtensionManifest.digest),
        ]
        let manifest = try JSONSerialization.data(withJSONObject: base.merging(metadata) { _, value in value })
        let files = [
            "manifest.json": manifest, "manifest.sig": try signer.signature(for: manifest),
        ].merging(payload) { _, payload in payload }
        try EditorPublicationZIP.encode(files.map { .init(path: $0.key, data: $0.value) }).write(to: archive)
    }
}
