import Foundation
import Math

/// Keeps built fields on disk between runs, within a total size limit.
///
/// The cache is optional: without a directory, or when the disk fails, fields are built in memory.
package struct MeshDistanceFieldCache: Sendable {
    package struct Result: Sendable {
        package let field: MeshDistanceField
        package let wasCached: Bool
        /// Why a stored file was not used.
        package let rejection: String?
    }

    package static let defaultMaximumBytes = 256 * 1024 * 1024
    private static let fileExtension = "admf"

    package let directory: URL?
    package let maximumBytes: Int

    package init(directory: URL?, maximumBytes: Int = Self.defaultMaximumBytes) {
        self.directory = directory
        self.maximumBytes = maximumBytes
    }

    /// The file name comes only from the key, so it always stays inside the cache directory.
    package func fileURL(for key: MeshDistanceFieldKey) -> URL? {
        directory?.appendingPathComponent(Self.hex(key.high) + Self.hex(key.low) + "." + Self.fileExtension)
    }

    package func field(positions: [Vector3], indices: [UInt32]) throws -> Result {
        let key = MeshDistanceFieldKey(positions: positions, indices: indices)
        var rejection: String?
        if let url = fileURL(for: key), FileManager.default.fileExists(atPath: url.path) {
            do {
                let field = try load(url, key: key)
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                return Result(field: field, wasCached: true, rejection: nil)
            } catch {
                rejection = String(describing: error)
                try? FileManager.default.removeItem(at: url)
            }
        }
        let field = try MeshDistanceFieldBuilder.build(positions: positions, indices: indices)
        store(field)
        return Result(field: field, wasCached: false, rejection: rejection)
    }

    private static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    private func load(_ url: URL, key: MeshDistanceFieldKey) throws -> MeshDistanceField {
        // Check the size before reading so an oversized file is never loaded.
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= MeshDistanceField.maximumFileSize else {
            throw MeshDistanceFieldError.invalidField("file size")
        }
        let field = try MeshDistanceField(decoding: try Data(contentsOf: url))
        guard field.key == key else { throw MeshDistanceFieldError.invalidField("key") }
        return field
    }

    private func store(_ field: MeshDistanceField) {
        guard let directory, let url = fileURL(for: field.key) else {
            return
        }
        let data = field.encoded()
        guard data.count <= maximumBytes else {
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            try evict(keeping: url)
        } catch {
            // A read-only or full disk only costs a rebuild in the next run.
            return
        }
    }

    /// Removes the least recently used fields until the cache fits its limit.
    private func evict(keeping newest: URL) throws {
        guard let directory else {
            return
        }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
            .filter { $0.pathExtension == Self.fileExtension }
            .map { url in
                let values = try url.resourceValues(forKeys: keys)
                return (url: url, size: values.fileSize ?? 0, date: values.contentModificationDate ?? .distantPast)
            }
        var total = files.reduce(0) { $0 + $1.size }
        for file in files.sorted(by: { $0.date < $1.date }) where total > maximumBytes {
            guard file.url.lastPathComponent != newest.lastPathComponent else { continue }
            try FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }
}
