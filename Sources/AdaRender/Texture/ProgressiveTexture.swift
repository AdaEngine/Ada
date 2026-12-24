import AdaUtils
import Foundation

/// A local immutable image revision and a validated small mip for editing.
/// Only plain linear 2D data textures opt in. Never stores cache data beside the asset.
public struct ProgressiveTexture: Sendable {
    private let bytes: Data
    private let cache: URL
    private let settings: TextureImportSettings

    public init?(source: Data, settings: TextureImportSettings) {
        guard settings.dimension == .texture2D, settings.purpose == .data, settings.generateMipmaps,
              settings.mipLevelCount == 0,
              let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        var hash = FNVHasher()
        unsafe source.withUnsafeBytes { unsafe hash.combine(bytes: $0) }
        self.bytes = source
        self.settings = settings
        self.cache = root.appendingPathComponent("AdaEngine/LinearMip-v1/\(hash.finalize()).rgba")
    }

    /// Cache misses are imported once. A warm load only decodes the small mip.
    public func initial() throws -> (data: ImportedTextureData, needsRefinement: Bool) {
        #if os(WASI)
        // WASI cannot atomically publish a disk cache entry via a temporary file.
        return (try refined(), false)
        #else
        if let layer = cachedLayer() {
            return (try settings.prepare(layer), true)
        }
        let full = try refined()
        guard let level = full.faces.first?.first(where: { max($0.width, $0.height) <= 128 }),
              max(full.descriptor.width, full.descriptor.height) > 128 else { return (full, false) }
        var out = Data([UInt8(level.width), UInt8(level.height)])
        out.append(level.data)
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try out.write(to: cache, options: .atomic)
        } catch {
            // A read-only cache must still permit loading the original.
            return (full, false)
        }
        return (full, false)
        #endif
    }

    public func refined() throws -> ImportedTextureData {
        try settings.prepare(Image.decode(from: bytes))
    }

    private func cachedLayer() -> Image? {
        guard let input = try? Data(contentsOf: cache, options: .mappedIfSafe),
              (6...65538).contains(input.count) else { return nil }
        let width = Int(input[0])
        let height = Int(input[1])
        guard (1...128).contains(width), (1...128).contains(height),
              input.count == 2 + width * height * 4 else { return nil }
        return Image(width: width, height: height, data: Data(input.dropFirst(2)), format: .rgba8)
    }
}
