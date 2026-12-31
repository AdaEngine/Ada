#if os(macOS) || os(Windows) || os(Linux)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Crypto

/// A manifest is a local patch. Server identifiers are never accepted as file paths
/// from the previous listing, and client paths are never sent as metadata.
struct EditorStoreManifest {
    typealias Value = EditorCloudValue
    static let fields: Set<String> = [
        "title", "authorName", "description", "category", "assetType", "version", "license",
        "tags", "cover", "gallery", "sourceURL", "documentationURL"
    ]
    let metadata: [String: Value]
    let cover: Data?
    let gallery: [Data]?
    let archive: Data?

    init(file: URL, updating: Bool) throws {
        let data = try Self.read(file, limit: 128_000)
        guard case var .object(values) = try? JSONDecoder().decode(Value.self, from: data),
              !values.isEmpty, Set(values.keys).isSubset(of: Self.fields.union(["archive"])) else {
            throw EditorCLIError.argument("Expected a JSON object with known Store manifest fields.")
        }
        let directory = file.deletingLastPathComponent()
        var paths = Set<URL>()
        func local(_ field: Value, image: Bool) throws -> Data {
            guard let path = field.string, !path.isEmpty, !path.contains("\0") else {
                throw EditorCLIError.argument("Expected a local file path.")
            }
            let url = URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL.resolvingSymlinksInPath()
            guard paths.insert(url).inserted else { throw EditorCLIError.argument("Duplicate media file.") }
            let bytes = try Self.read(url, limit: image ? 5_000_000 : Int(EditorAssetStoreClient.maximumArchiveBytes))
            if image {
                guard bytes.starts(with: [255, 216, 255]) || bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
                    || (bytes.starts(with: "RIFF".utf8) && bytes.dropFirst(8).starts(with: "WEBP".utf8)) else {
                    throw EditorCLIError.argument("Use a PNG, JPEG or WebP image.")
                }
            } else if !Self.isZIP(bytes) {
                throw EditorCLIError.argument("Expected a ZIP archive.")
            }
            return bytes
        }
        if !updating {
            if values["tags"] == nil { values["tags"] = [] }
            if values["gallery"] == nil { values["gallery"] = [] }
        }
        try Self.validate(values, partial: updating)
        if let images = values.removeValue(forKey: "gallery") {
            guard case .array(let items) = images, items.count <= 8 else {
                throw EditorCLIError.argument("Expected at most eight gallery images.")
            }
            gallery = try items.map { try local($0, image: true) }
        } else {
            gallery = nil
        }
        cover = try values.removeValue(forKey: "cover").map { try local($0, image: true) }
        archive = try values.removeValue(forKey: "archive").map { try local($0, image: false) }
        guard updating || (cover != nil && archive != nil) else {
            throw EditorCLIError.argument("Publishing requires a cover and an archive.")
        }
        guard archive == nil || values["version"] != nil else {
            throw EditorCLIError.argument("Supply a new version with the archive.")
        }
        metadata = values
    }

    private static func read(_ file: URL, limit: Int) throws -> Data {
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, (1...limit).contains(size),
              let handle = try? FileHandle(forReadingFrom: file) else {
            throw EditorCLIError.argument("Expected a readable, nonempty file of at most \(limit) bytes.")
        }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: size + 1), data.count == size else {
            throw EditorCLIError.argument("Could not read the complete file.")
        }
        return data
    }

    static func isZIP(_ data: Data) -> Bool {
        guard data.starts(with: [80, 75, 3, 4]), data.count >= 52 else {
            return false
        }
        let end = data.suffix(65_557)
        guard let record = end.range(of: Data([80, 75, 5, 6]), options: .backwards),
              data.endIndex - record.lowerBound >= 22 else { return false }
        let offset = record.lowerBound
        return offset + 22 + Int(data[offset + 20]) + 256 * Int(data[offset + 21]) == data.endIndex
    }

    static func validate(_ values: [String: Value], partial: Bool) throws {
        for (key, limit) in ["title": 100, "authorName": 80, "description": 10_000, "version": 40]
            where !partial || values[key] != nil {
            guard let text = values[key]?.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.utf8.count <= limit else { throw EditorCLIError.argument("Missing or invalid \(key).") }
        }
        let choices = [
            "category": ["2d", "3d", "textures", "materials", "audio", "animations", "scripts", "templates", "ui", "tools"],
            "assetType": ["asset-pack", "addon", "project-template"],
            "license": ["CC0-1.0", "CC-BY-4.0", "MIT", "Apache-2.0"]
        ]
        for (key, valid) in choices where !partial || values[key] != nil {
            guard valid.contains(values[key]?.string ?? "") else { throw EditorCLIError.argument("Missing or invalid \(key).") }
        }
        if let tags = values["tags"] {
            guard case .array(let items) = tags, items.count <= 8, items.allSatisfy({ (1...30).contains($0.string?.utf8.count ?? 0) })
            else { throw EditorCLIError.argument("Use up to eight tags, each 1–30 bytes.") }
        }
        for key in ["sourceURL", "documentationURL"] {
            guard let item = values[key], item != .null else { continue }
            guard let text = item.string, text.utf8.count <= 2048, !text.contains("\\"),
                  text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
                  let url = URLComponents(string: text), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host?.isEmpty == false, url.user == nil, url.password == nil, url.url != nil else {
                throw EditorCLIError.argument("Invalid \(key).")
            }
        }
    }

    func merged(with previous: Value?) throws -> Value {
        if let previous, archive != nil, metadata["version"] == previous["version"] {
            throw EditorCLIError.argument("A replacement archive requires a different version.")
        }
        var values = (previous?.object ?? [:]).filter { Self.fields.contains($0.key) }
        values.merge(metadata) { _, new in new }
        try Self.validate(values, partial: false)
        return .object(values)
    }
}

struct EditorStoreOrigin: Sendable {
    let base: String
    let storageHost: String

    init(server: String) throws {
        switch server {
        case "https://cloud.adaengine.org", "https://cloud.adaengine.org/":
            base = "https://store.adaengine.org"
            storageHost = "store-storage.adaengine.org"
        case "https://cloud-test.adaengine.org", "https://cloud-test.adaengine.org/":
            base = "https://store-test.adaengine.org"
            storageHost = "store-storage-test.adaengine.org"
        default: throw EditorCLIError.environment("Select a supported Ada Cloud production or test profile.")
        }
    }

    func storage(_ raw: String?) throws -> URL {
        guard let raw, let url = URL(string: raw), url.scheme == "https", url.host == storageHost,
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil, url.query?.isEmpty == false else {
            throw EditorCLIError.environment("Unexpected Store storage destination.")
        }
        return url
    }

    static func transfer(_ request: URLRequest, limit: Int = 1_000_000, output: FileHandle? = nil) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let (data, response) = try await EditorBoundedHTTPTransfer.load(
            request, configuration: configuration, maximumBytes: limit, followRedirects: false, output: output
        )
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw EditorCLIError.environment("Store transfer failed.")
        }
        return data
    }

    func download(id: String, to destination: URL) async throws -> [String: String] {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: destination.path) else { throw EditorCLIError.argument("The output already exists.") }
        guard UUID(uuidString: id) != nil, let url = URL(string: base + "/v1/store/assets/" + id + "/download") else {
            throw EditorCLIError.argument("Invalid asset ID.")
        }
        var ticket = URLRequest(url: url)
        ticket.httpMethod = "POST"
        let value = try JSONDecoder().decode(EditorCloudValue.self, from: await Self.transfer(ticket))
        guard let length = value["bytes"].int, (1...EditorAssetStoreClient.maximumArchiveBytes).contains(length) else {
            throw EditorCLIError.environment("Invalid Store archive size.")
        }
        let signed = try storage(value["url"].string)
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".ada-" + UUID().uuidString)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let temporary = staging.appendingPathComponent("download.zip")
        try Data().write(to: temporary, options: .withoutOverwriting)
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            _ = try await Self.transfer(URLRequest(url: signed, timeoutInterval: 300), limit: Int(length), output: handle)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
        guard data.count == length, EditorStoreManifest.isZIP(data) else {
            throw EditorCLIError.environment("Incomplete or invalid Store archive.")
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try Task.checkCancellation()
        try manager.moveItem(at: temporary, to: destination)
        return ["id": id, "bytes": String(length), "sha256": digest, "path": destination.path]
    }
}

/// A single invocation owns one account and one environment throughout its upload.
@MainActor
struct EditorAssetStorePublishing {
    typealias Value = EditorCloudValue
    let origin: EditorStoreOrigin
    let request: (_ path: String, _ method: String, _ body: Value?, _ bytes: Data?) async throws -> Value
    var put: (URLRequest) async throws -> Void = { _ = try await EditorStoreOrigin.transfer($0) }

    func mine() async throws -> [Value] {
        let response = try await request("/store/mine", "GET", nil, nil)
        guard case let .array(items) = response else { throw EditorCLIError.environment("Invalid Store inventory.") }
        return items
    }

    private func image(_ data: Data) async throws -> Value {
        let result = try await request("/store/media", "POST", nil, data)
        guard let id = result["id"].string, UUID(uuidString: id) != nil else {
            throw EditorCLIError.environment("Store rejected an image.")
        }
        return .string(id)
    }

    private func upload(_ data: Data) async throws -> Value {
        let ticket = try await request("/store/uploads", "POST", ["bytes": .integer(Int64(data.count))], nil)
        guard let id = ticket["id"].string, UUID(uuidString: id) != nil else {
            throw EditorCLIError.environment("Invalid upload ticket.")
        }
        var upload = URLRequest(url: try origin.storage(ticket["url"].string), timeoutInterval: 300)
        upload.httpMethod = "PUT"
        upload.httpBody = data
        upload.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
        try await put(upload)
        let result = try await request("/store/uploads/" + id + "/complete", "POST", [:], nil)
        guard result["id"].string == id, result["status"].string == "ready" else {
            throw EditorCLIError.environment("Archive validation failed.")
        }
        return .string(id)
    }

    func publish(_ manifest: EditorStoreManifest, updating id: String?) async throws -> Value {
        let items = try await mine()
        let previous = id.flatMap { id in items.first { $0["id"].string == id } }
        if id != nil && previous == nil { throw EditorCLIError.argument("This account does not own the asset.") }
        var payload = try manifest.merged(with: previous)
        if let cover = manifest.cover { payload["cover"] = try await image(cover) }
        if let gallery = manifest.gallery {
            var images: [Value] = []
            for item in gallery { images.append(try await image(item)) }
            payload["gallery"] = .array(images)
        }
        if let archive = manifest.archive { payload["uploadId"] = try await upload(archive) }
        try Task.checkCancellation()
        do {
            let path = "/store/assets" + (id.map { "/" + $0 } ?? "")
            let result = try await request(path, id == nil ? "POST" : "PATCH", payload, nil)
            guard let saved = result["id"].string, UUID(uuidString: saved) != nil, id == nil || id == saved else {
                throw EditorCLIError.environment("Invalid Store receipt.")
            }
            return result
        } catch {
            throw EditorCLIError.environment("Could not confirm the write. Check 'store mine' before retrying.")
        }
    }
}
#endif
