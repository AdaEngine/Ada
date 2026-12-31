import AdaStudioCore
import Crypto
import Foundation

/// Only immutable model data lives here. No scripts, native libraries or project files.
struct EditorTinyASRModels: Sendable {
    enum Failure: Error { case invalidData }

    static let downloadBytes: Int64 = 35_321_650
    private static let checksum = "d9:f4:65:38:e7:bd:0e:8a:ae:3c:9a:b5:4f:ab:57:c7:3d:4e:1e:d5:cf:51:a2:29:f8:61:41:35:4d:97:40:4a"
    private static let files: [String: (Int, String)] = [
        "LICENSE": (11_358, "cf:c7:74:9b:96:f6:3b:d3:1c:3c:42:b5:c4:71:bf:75:68:14:05:3e:84:7c:10:f3:eb:00:34:17:bc:52:3d:30"),
        "LICENSE.Silero": (1_075, "2e:63:e9:a3:8b:6e:8f:c0:c7:bc:37:ce:17:4c:ac:a1:86:28:70:85:6c:6d:af:56:97:cf:b7:85:e9:25:52:0b"),
        "NOTICE": (476, "d6:63:f1:86:31:dc:95:3d:f6:73:38:ef:5e:9c:df:81:b0:73:08:22:c6:15:70:9d:95:f1:f1:9f:73:26:28:98"),
        "en-ru-uk.tzf": (38_257_705, "78:ab:8b:fd:f2:94:82:9d:cc:80:4e:c9:40:32:83:bb:9c:e4:e6:94:83:ea:59:81:2c:49:ea:59:34:b7:ee:69"),
        "silero_vad.onnx": (2_204_103, "f6:f4:40:7b:41:e0:5e:27:7e:7f:5c:fd:9b:9a:e9:57:b1:df:e7:63:c6:07:6a:93:47:34:c0:b4:48:e0:9b:31")
    ]

    let root: URL
    var directory: URL { root.appendingPathComponent("1.0.0", isDirectory: true) }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    static func decode(_ data: Data) throws -> [StudioFile] {
        guard data.count == downloadBytes, digest(data) == checksum else {
            throw Failure.invalidData
        }
        let decoded = try StudioArchive.decode(
            data,
            maximumBytes: 42_000_000,
            maximumFileBytes: 38_257_705,
            maximumFiles: files.count,
            regularFilesOnly: true,
            permits: { files[$0] != nil }
        )
        guard Set(decoded.map(\.path)) == Set(files.keys) else {
            throw Failure.invalidData
        }
        for item in decoded {
            guard let (size, hash) = files[item.path], item.data.count == size, digest(item.data) == hash else {
                throw Failure.invalidData
            }
        }
        return decoded
    }

    var isInstalled: Bool {
        let manager = FileManager.default
        do {
            let properties = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard properties.isDirectory == true, properties.isSymbolicLink != true,
                  Set(try manager.contentsOfDirectory(atPath: directory.path)) == Set(Self.files.keys) else {
                return false
            }
            for (name, spec) in Self.files {
                let url = directory.appendingPathComponent(name)
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == spec.0,
                      Self.digest(try Data(contentsOf: url, options: .mappedIfSafe)) == spec.1 else {
                    return false
                }
            }
            return true
        } catch {
            return false
        }
    }

    func install(_ archive: Data) throws {
        let entries = try Self.decode(archive)
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        var location = root
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try location.setResourceValues(flags)
        #endif
        let staging = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        for file in entries {
            try Task.checkCancellation()
            try file.data.write(to: staging.appendingPathComponent(file.path), options: .withoutOverwriting)
        }
        try Task.checkCancellation()
        if isInstalled {
            return
        }
        // A corrupt release can be repaired. Keep other version directories intact.
        try remove()
        try manager.moveItem(at: staging, to: directory)
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}
