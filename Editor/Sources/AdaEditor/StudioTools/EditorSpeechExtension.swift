import AdaScriptCompilerCore
import Foundation

/// Speech runs only the reviewed first-party worker. A package's self-signature
/// and a user's project grant alone do not authorize a new speech publisher.
enum EditorSpeechExtension {
    static let id = "org.adaengine.tinyasr"
    static let capability = "speech.transcribe"
    static let languages = ["en", "ru", "uk"]
    // Raw Ed25519 public key for the AdaEngine/TinyASR-Plugin release publisher.
    private static let publisherKey = Data([
        0xb1, 0xff, 0x00, 0x41, 0x62, 0x09, 0xe3, 0x03,
        0x4f, 0x12, 0xa3, 0xb2, 0x65, 0xff, 0xae, 0xc6,
        0x6a, 0xaa, 0xf5, 0x71, 0x51, 0x47, 0xe6, 0xa9,
        0x00, 0xf7, 0x01, 0xe2, 0x2c, 0x69, 0x5f, 0x2a
    ])

    static var reviewedPublishers: Set<Data> { [publisherKey] }

    static var download: URL? {
        guard let target = EditorStudioExtensionPlatform.current else {
            return nil
        }
        return URL(string: "https://github.com/AdaEngine/TinyASR-Plugin/releases/download/v1.0.0/TinyASR-\(target.rawValue).zip")
    }

    static func verify(_ manifest: EditorStudioExtensionManifest) throws -> EditorStudioExtensionManifest.Verified {
        let worker = manifest.platform == .windowsX64 ? "voice.exe" : "voice"
        let allowed: Set<String> = [worker, "en-ru-uk.tzf", "silero_vad.onnx", "LICENSE", "LICENSE.Silero", "NOTICE"]
        guard manifest.extensionID == id, manifest.capability == capability,
              manifest.publisherKey == publisherKey,
              manifest.worker == worker, manifest.entryPoint == worker, Set(manifest.files.keys) == allowed else {
            throw EditorStudioExtensionError.invalidPackage
        }
        // Inventory metadata only. Speech has no runnable script, panel or animation permissions.
        let descriptor = AdaScriptToolSchema(
            apiVersion: 2,
            className: "",
            id: id,
            line: 0,
            name: "TinyASR",
            permissions: [],
            platforms: [manifest.platform.toolPlatform],
            sourcePath: "",
            version: manifest.version
        )
        return .init(manifest: manifest, schema: descriptor, sources: [])
    }
}

extension EditorStudioExtensionManifest {
    var isSpeech: Bool { capability == EditorSpeechExtension.capability }
}
