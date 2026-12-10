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
    private static let surfaceExtension = "adms"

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

    package struct SurfaceResult: Sendable {
        package let surface: MeshSurfaceData
        package let wasCached: Bool
        /// Why a stored file was not used.
        package let rejection: String?
    }

    /// The file name comes only from the key, so it always stays inside the cache directory.
    package func fileURL(for key: MeshSurfaceDataKey) -> URL? {
        directory?.appendingPathComponent(Self.hex(key.high) + Self.hex(key.low) + "." + Self.surfaceExtension)
    }

    /// Surface data of a geometry and its materials, from disk when the stored file still matches.
    package func surface(positions: [Vector3], textureCoordinates: [Vector2], indices: [UInt32], parts: [MeshSurfacePart]) throws -> SurfaceResult {
        let key = MeshSurfaceDataKey(
            geometry: MeshDistanceFieldKey(positions: positions, indices: indices),
            textureCoordinates: textureCoordinates,
            parts: parts
        )
        var rejection: String?
        if let url = fileURL(for: key), FileManager.default.fileExists(atPath: url.path) {
            do {
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= MeshSurfaceData.maximumFileSize else {
                    throw MeshSurfaceDataError.invalidData("file size")
                }
                let surface = try MeshSurfaceData(decoding: try Data(contentsOf: url))
                guard surface.key == key else { throw MeshSurfaceDataError.invalidData("key") }
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                return SurfaceResult(surface: surface, wasCached: true, rejection: nil)
            } catch {
                rejection = String(describing: error)
                try? FileManager.default.removeItem(at: url)
            }
        }
        let surface = try MeshSurfaceDataBuilder.build(positions: positions, textureCoordinates: textureCoordinates, indices: indices, parts: parts)
        store(surface)
        return SurfaceResult(surface: surface, wasCached: false, rejection: rejection)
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

    private func store(_ surface: MeshSurfaceData) {
        guard let directory, let url = fileURL(for: surface.key) else {
            return
        }
        let data = surface.encoded()
        guard data.count <= min(maximumBytes, MeshSurfaceData.maximumFileSize) else {
            return
        }
        store(data, at: url, in: directory)
    }

    private func store(_ field: MeshDistanceField) {
        guard let directory, let url = fileURL(for: field.key) else {
            return
        }
        let data = field.encoded()
        guard data.count <= maximumBytes else {
            return
        }
        store(data, at: url, in: directory)
    }

    private func store(_ data: Data, at url: URL, in directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            #if os(WASI)
                try data.write(to: url)
            #else
                try data.write(to: url, options: .atomic)
            #endif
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
            .filter { $0.pathExtension == Self.fileExtension || $0.pathExtension == Self.surfaceExtension }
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
