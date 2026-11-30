@_spi(Internal) import AdaRender
import Foundation

/// Reads a downloaded ZIP without writing its paths to disk. Entries are bounded,
/// unencrypted, stored or deflated, and checked against their CRC-32.
struct EditorStudioPluginArchive: Sendable {
    struct Entry: Sendable {
        let path: String
        let method: UInt16
        let crc: UInt32
        let compressedSize: Int
        let size: Int
        let offset: Int
    }

    enum Failure: LocalizedError {
        case archive, model

        var errorDescription: String? {
            switch self {
            case .archive: "The downloaded archive is invalid or unsupported."
            case .model: "The download does not contain a supported GLB model."
            }
        }
    }

    static let entryLimit = 1_024
    static let expandedLimit = 512 * 1_024 * 1_024

    let entries: [Entry]
    private let data: Data

    static func isArchive(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04])
    }

    init(_ data: Data) throws {
        self.data = data
        guard data.count >= 22 else { throw Failure.archive }
        let searchStart = max(0, data.count - 22 - 65_535)
        var end: Int?
        var index = data.count - 22
        while index >= searchStart {
            if Self.u32(data, index) == 0x0605_4B50 { end = index; break }
            index -= 1
        }
        guard let end, let count = Self.u16(data, end + 10).map(Int.init), let size = Self.u32(data, end + 12).map(Int.init),
              let offset = Self.u32(data, end + 16).map(Int.init), count <= Self.entryLimit,
              offset >= 0, size >= 0, offset + size <= end else { throw Failure.archive }
        var entries: [Entry] = []
        var expanded = 0
        var paths = Set<String>()
        var cursor = offset
        for _ in 0..<count {
            guard Self.u32(data, cursor) == 0x0201_4B50, let flags = Self.u16(data, cursor + 8), let method = Self.u16(data, cursor + 10),
                  let crc = Self.u32(data, cursor + 16), let compressed = Self.u32(data, cursor + 20), let plain = Self.u32(data, cursor + 24),
                  let nameLength = Self.u16(data, cursor + 28), let extraLength = Self.u16(data, cursor + 30),
                  let commentLength = Self.u16(data, cursor + 32), let local = Self.u32(data, cursor + 42) else { throw Failure.archive }
            let nameStart = cursor + 46
            let next = nameStart + Int(nameLength) + Int(extraLength) + Int(commentLength)
            guard flags & 0x41 == 0, [0, 8].contains(method), compressed != .max, plain != .max, local != .max,
                  next <= offset + size, let path = String(data: data[nameStart..<(nameStart + Int(nameLength))], encoding: .utf8) else {
                throw Failure.archive
            }
            cursor = next
            if path.hasSuffix("/") { continue }
            guard let normalized = Self.normalized(path), paths.insert(normalized.lowercased()).inserted else { throw Failure.archive }
            expanded += Int(plain)
            guard expanded <= Self.expandedLimit else { throw Failure.archive }
            entries.append(Entry(
                path: normalized, method: method, crc: crc, compressedSize: Int(compressed), size: Int(plain), offset: Int(local)
            ))
        }
        self.entries = entries
    }

    /// Reads and verifies one entry; `limit` bounds the expanded size.
    func read(_ entry: Entry, limit: Int) throws -> Data {
        guard entry.size <= limit, Self.u32(data, entry.offset) == 0x0403_4B50,
              let nameLength = Self.u16(data, entry.offset + 26), let extraLength = Self.u16(data, entry.offset + 28) else { throw Failure.archive }
        let start = entry.offset + 30 + Int(nameLength) + Int(extraLength)
        guard start >= 0, start + entry.compressedSize <= data.count else { throw Failure.archive }
        let stored = data.subdata(in: start..<(start + entry.compressedSize))
        let bytes: Data
        if entry.method == 0 {
            guard entry.compressedSize == entry.size else { throw Failure.archive }
            bytes = stored
        } else {
            guard entry.size / 1_024 <= max(1, entry.compressedSize) else { throw Failure.archive }
            do { bytes = try RawDeflate.inflate(stored, expectedSize: entry.size) } catch { throw Failure.archive }
        }
        guard Self.crc32(bytes) == entry.crc else { throw Failure.archive }
        return bytes
    }

    /// GLB and glTF entries a user can choose from, excluding resource-fork metadata.
    var models: [Entry] {
        entries.filter { entry in
            let path = entry.path.lowercased()
            return (path.hasSuffix(".glb") || path.hasSuffix(".gltf")) && !entry.path.hasPrefix("__MACOSX/") &&
                !(entry.path.split(separator: "/").last?.hasPrefix("._") ?? true)
        }
    }

    /// Returns a self-contained GLB for a model entry. A `.gltf` document is packed
    /// together with the buffers and PNG/JPEG images it references inside this archive.
    func model(_ entry: Entry, limit: Int) throws -> Data {
        guard entry.path.lowercased().hasSuffix(".gltf") else {
            return try read(entry, limit: limit)
        }
        let document = try read(entry, limit: min(limit, 16 * 1_024 * 1_024))
        guard var root = try? JSONSerialization.jsonObject(with: document) as? [String: Any] else { throw Failure.model }
        let directory = entry.path.split(separator: "/").dropLast().map(String.init)
        var binary = Data()
        func append(_ bytes: Data) throws -> Int {
            while binary.count % 4 != 0 { binary.append(0) }
            let offset = binary.count
            binary.append(bytes)
            guard binary.count <= limit else { throw Failure.model }
            return offset
        }
        func resource(_ uri: String) throws -> Data {
            if uri.hasPrefix("data:") {
                guard let comma = uri.firstIndex(of: ","), uri[..<comma].hasSuffix(";base64"),
                      let bytes = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else { throw Failure.model }
                return bytes
            }
            guard !uri.contains(":"), !uri.hasPrefix("/"), let decoded = uri.removingPercentEncoding else { throw Failure.model }
            var parts = directory
            for part in decoded.split(separator: "/", omittingEmptySubsequences: false) {
                switch part {
                case ".": continue
                case "..": throw Failure.model
                case "": throw Failure.model
                default: parts.append(String(part))
                }
            }
            let path = parts.joined(separator: "/").lowercased()
            guard let match = entries.first(where: { $0.path.lowercased() == path }) else { throw Failure.model }
            return try read(match, limit: limit)
        }
        var bases: [Int] = []
        for buffer in root["buffers"] as? [[String: Any]] ?? [] {
            guard let uri = buffer["uri"] as? String, let length = buffer["byteLength"] as? Int else { throw Failure.model }
            let bytes = try resource(uri)
            guard bytes.count >= length else { throw Failure.model }
            bases.append(try append(bytes.prefix(length)))
        }
        var views = root["bufferViews"] as? [[String: Any]] ?? []
        for index in views.indices {
            guard let buffer = views[index]["buffer"] as? Int, bases.indices.contains(buffer) else { throw Failure.model }
            views[index]["buffer"] = 0
            views[index]["byteOffset"] = bases[buffer] + (views[index]["byteOffset"] as? Int ?? 0)
        }
        var images = root["images"] as? [[String: Any]] ?? []
        for index in images.indices {
            guard let uri = images[index]["uri"] as? String else { continue }
            let bytes = try resource(uri)
            let mime: String
            if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { mime = "image/png" } else if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { mime = "image/jpeg" } else { throw Failure.model }
            let offset = try append(bytes)
            views.append(["buffer": 0, "byteOffset": offset, "byteLength": bytes.count])
            images[index].removeValue(forKey: "uri")
            images[index]["bufferView"] = views.count - 1
            images[index]["mimeType"] = mime
        }
        while binary.count % 4 != 0 { binary.append(0) }
        if !views.isEmpty { root["bufferViews"] = views }
        if !images.isEmpty { root["images"] = images }
        if binary.isEmpty {
            root.removeValue(forKey: "buffers")
        } else {
            root["buffers"] = [["byteLength": binary.count]]
        }
        var json = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        while json.count % 4 != 0 { json.append(0x20) }
        let total = 12 + 8 + json.count + (binary.isEmpty ? 0 : 8 + binary.count)
        guard total <= limit else { throw Failure.model }
        var glb = Data()
        func word(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { glb.append(contentsOf: $0) } }
        word(0x4654_6C67)
        word(2)
        word(UInt32(total))
        word(UInt32(json.count))
        word(0x4E4F_534A)
        glb.append(json)
        if !binary.isEmpty {
            word(UInt32(binary.count))
            word(0x004E_4942)
            glb.append(binary)
        }
        return glb
    }

    private static func normalized(_ path: String) -> String? {
        guard !path.isEmpty, path.utf8.count <= 512, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return nil
        }
        return path
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else {
            return nil
        }
        let base = data.startIndex + offset
        return UInt16(data[base]) | UInt16(data[base + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32? {
        guard let low = u16(data, offset), let high = u16(data, offset + 2) else {
            return nil
        }
        return UInt32(low) | UInt32(high) << 16
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
        return crc
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { bytes in
            for byte in bytes { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
