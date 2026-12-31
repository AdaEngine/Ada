import Crypto
import Foundation

@testable import AdaEditor

/// A fresh key for each isolated test store. It is never registered in Studio.
struct SystemPluginSigning {
    typealias Platform = EditorStudioExtensionPlatform
    let signer = Curve25519.Signing.PrivateKey()
    var publisher: Data { signer.publicKey.rawRepresentation }

    func package(
        platform: Platform,
        id: String,
        entry: String,
        worker: String,
        system: [String: Any],
        payload: [String: Data],
        capability: String = "studio.system",
        version: String = "1.0.0"
    ) throws -> [String: Data] {
        let header: [String: Any] = [
            "extensionID": id, "platform": platform.rawValue, "version": version,
            "minimumStudioVersion": "0.0.0", "protocolVersion": 5, "worker": worker, "system": system,
            "transport": "native", "entryPoint": entry, "publisherKey": publisher.base64EncodedString(),
            "capability": capability, "files": payload.mapValues(EditorStudioExtensionManifest.digest)
        ]
        return try sign(header, payload: payload)
    }

    func sign(_ header: [String: Any], payload: [String: Data]) throws -> [String: Data] {
        let manifest = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        var files = payload
        files["manifest.json"] = manifest
        files["manifest.sig"] = try signer.signature(for: manifest)
        return files
    }

    func archive(_ files: [String: Data], in root: URL) throws -> URL {
        let url = root.appendingPathComponent(UUID().uuidString + ".zip")
        try EditorPublicationZIP.encode(files.map { .init(path: $0.key, data: $0.value) }).write(to: url)
        return url
    }
}
