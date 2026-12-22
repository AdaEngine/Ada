import Foundation
import Math

/// A small, averaged copy of the colour of a texture, kept on the CPU so that surface colour can be baked
/// without reading the GPU back. Pixels are `rgba8` and hold the texture's stored values.
package struct ColourThumbnail: Sendable, Equatable {
    package static let maximumSide = 16

    package let width: Int
    package let height: Int
    /// `width * height` texels of `rgba8` in row order, top row first.
    package let texels: [UInt32]
    /// True when the stored values are sRGB encoded and must be decoded to linear light.
    package let isSRGB: Bool

    package init?(width: Int, height: Int, texels: [UInt32], isSRGB: Bool) {
        guard (1...Self.maximumSide).contains(width), (1...Self.maximumSide).contains(height), texels.count == width * height else {
            return nil
        }
        self.width = width
        self.height = height
        self.texels = texels
        self.isSRGB = isSRGB
    }

    /// Linear colour at texture coordinates, wrapping and nearest filtered. The v axis points down the image.
    package func linear(at uv: Vector2) -> Vector4 {
        func wrap(_ value: Float) -> Float {
            let fraction = value - value.rounded(.down)
            return fraction.isFinite ? fraction : 0
        }
        let x = min(Int(wrap(uv.x) * Float(width)), width - 1)
        let y = min(Int(wrap(uv.y) * Float(height)), height - 1)
        let texel = texels[y * width + x]
        func channel(_ shift: UInt32, decode: Bool) -> Float {
            let value = Float((texel >> shift) & 0xFF) / 255
            guard decode else {
                return value
            }
            return value <= 0.04045 ? value / 12.92 : Float(pow(Double((value + 0.055) / 1.055), 2.4))
        }
        return Vector4(channel(0, decode: isSRGB), channel(8, decode: isSRGB), channel(16, decode: isSRGB), channel(24, decode: false))
    }

    /// A stable digest of the pixels, for the key of baked data.
    package var digest: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func combine(_ word: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                hash = (hash ^ UInt64((word >> UInt32(shift)) & 0xFF)) &* 0x0000_0100_0000_01B3
            }
        }
        combine(UInt32(width))
        combine(UInt32(height))
        combine(isSRGB ? 1 : 0)
        texels.forEach(combine)
        return hash
    }
}

/// A run of triangles that share one material, with the colour the material contributes to the surface cache.
package struct MeshSurfacePart: Sendable {
    /// The first index in the index list, a multiple of three.
    package var firstIndex: Int
    package var indexCount: Int
    /// Linear base colour factor.
    package var colour: Vector4
    package var thumbnail: ColourThumbnail?
    /// Linear emitted colour times strength; zero for a surface that does not emit.
    package var emission: Vector3

    package init(firstIndex: Int, indexCount: Int, colour: Vector4 = .one, thumbnail: ColourThumbnail? = nil, emission: Vector3 = .zero) {
        self.firstIndex = firstIndex
        self.indexCount = indexCount
        self.colour = colour
        self.thumbnail = thumbnail
        self.emission = emission
    }
}

/// Why surface data could not be built or accepted.
package enum MeshSurfaceDataError: Error, Equatable, Sendable {
    case invalidGeometry
    case invalidParts
    case invalidData(String)
}

/// A digest of the geometry, the material colours and the thumbnails, so that a change of any of them rebuilds the data.
package struct MeshSurfaceDataKey: Hashable, Sendable {
    package let high: UInt64
    package let low: UInt64

    package init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    package init(geometry: MeshDistanceFieldKey, textureCoordinates: [Vector2], parts: [MeshSurfacePart]) {
        var high: UInt64 = 0xCBF2_9CE4_8422_2325 ^ geometry.high
        var low: UInt64 = 0x6C62_272E_07BB_0142 ^ geometry.low
        func combine(_ word: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                let byte = UInt64((word >> UInt32(shift)) & 0xFF)
                high = (high ^ byte) &* 0x0000_0100_0000_01B3
                low = (low ^ byte) &* 0x9E37_79B9_7F4A_7C15
            }
        }
        combine(MeshSurfaceData.version)
        combine(UInt32(MeshSurfaceData.maximumResolution))
        combine(UInt32(truncatingIfNeeded: textureCoordinates.count))
        for uv in textureCoordinates {
            combine(uv.x.bitPattern)
            combine(uv.y.bitPattern)
        }
        for part in parts {
            combine(UInt32(truncatingIfNeeded: part.firstIndex))
            combine(UInt32(truncatingIfNeeded: part.indexCount))
            for value in [part.colour.x, part.colour.y, part.colour.z, part.colour.w, part.emission.x, part.emission.y, part.emission.z] {
                combine(value.bitPattern)
            }
            let digest = part.thumbnail?.digest ?? 0
            combine(UInt32(truncatingIfNeeded: digest))
            combine(UInt32(truncatingIfNeeded: digest >> 32))
        }
        self.high = high
        self.low = low
    }
}

/// Colour and emission of the nearest surface, sampled at voxel centres in the local space of one geometry.
///
/// Colour is linear `rgba8`. Emission is linear `rgb` of the colour with the strength in alpha, in units of
/// `emissionScale`; a voxel whose alpha is zero does not emit.
package struct MeshSurfaceData: Sendable, Equatable {
    package static let version: UInt32 = 1
    package static let minimumResolution = 2
    package static let maximumResolution = 32
    package static let maximumFileSize = 1024 * 1024
    /// Bytes of surface data that all meshes of one process may hold together.
    package static let maximumSharedBytes = 16 * 1024 * 1024
    /// The emitted strength that an alpha of 255 stands for.
    package static let emissionScale: Float = 16

    private static let magic: [UInt8] = Array("ADMS".utf8)
    private static let headerSize = 52

    package let resolution: SIMD3<Int>
    package let voxelSize: Float
    package let minimum: Vector3
    package let colour: [UInt32]
    package let emission: [UInt32]
    package let key: MeshSurfaceDataKey

    package var voxelCount: Int { resolution.x * resolution.y * resolution.z }
    /// What the data costs while it is held in memory.
    package var byteCount: Int { voxelCount * 8 }

    package init(
        resolution: SIMD3<Int>,
        voxelSize: Float,
        minimum: Vector3,
        colour: [UInt32],
        emission: [UInt32],
        key: MeshSurfaceDataKey
    ) throws {
        try Self.validate(resolution: resolution)
        guard voxelSize.isFinite, voxelSize > 0 else { throw MeshSurfaceDataError.invalidData("voxel size") }
        guard minimum.x.isFinite, minimum.y.isFinite, minimum.z.isFinite else { throw MeshSurfaceDataError.invalidData("bounds") }
        let count = resolution.x * resolution.y * resolution.z
        guard colour.count == count, emission.count == count else { throw MeshSurfaceDataError.invalidData("sample count") }
        self.resolution = resolution
        self.voxelSize = voxelSize
        self.minimum = minimum
        self.colour = colour
        self.emission = emission
        self.key = key
    }

    package func encoded() -> Data {
        var data = Data(capacity: Self.headerSize + voxelCount * 8)
        data.append(contentsOf: Self.magic)
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            unsafe withUnsafeBytes(of: &little) { bytes in
                unsafe data.append(contentsOf: bytes)
            }
        }
        append(Self.version)
        append(key.high)
        append(key.low)
        append(UInt32(resolution.x))
        append(UInt32(resolution.y))
        append(UInt32(resolution.z))
        append(voxelSize.bitPattern)
        append(minimum.x.bitPattern)
        append(minimum.y.bitPattern)
        append(minimum.z.bitPattern)
        colour.forEach { append($0) }
        emission.forEach { append($0) }
        return data
    }

    /// Rejects any file that breaks a format rule before allocating for its samples.
    package init(decoding data: Data) throws {
        let bytes = [UInt8](data.prefix(Self.maximumFileSize + 1))
        guard bytes.count >= Self.headerSize, bytes.count <= Self.maximumFileSize else {
            throw MeshSurfaceDataError.invalidData("file size")
        }
        guard Array(bytes[0..<4]) == Self.magic else { throw MeshSurfaceDataError.invalidData("magic") }
        func word(_ offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << UInt32($1 * 8) }
        }
        func wide(_ offset: Int) -> UInt64 {
            UInt64(word(offset)) | UInt64(word(offset + 4)) << 32
        }
        guard word(4) == Self.version else { throw MeshSurfaceDataError.invalidData("version") }
        let resolution = SIMD3<Int>(Int(word(24)), Int(word(28)), Int(word(32)))
        try Self.validate(resolution: resolution)
        let count = resolution.x * resolution.y * resolution.z
        guard bytes.count == Self.headerSize + count * 8 else { throw MeshSurfaceDataError.invalidData("file size") }
        let colour = (0..<count).map { word(Self.headerSize + $0 * 4) }
        let emission = (0..<count).map { word(Self.headerSize + (count + $0) * 4) }
        try self.init(
            resolution: resolution,
            voxelSize: Float(bitPattern: word(36)),
            minimum: Vector3(Float(bitPattern: word(40)), Float(bitPattern: word(44)), Float(bitPattern: word(48))),
            colour: colour,
            emission: emission,
            key: MeshSurfaceDataKey(high: wide(8), low: wide(16))
        )
    }

    private static func validate(resolution: SIMD3<Int>) throws {
        let allowed = minimumResolution...maximumResolution
        guard allowed.contains(resolution.x), allowed.contains(resolution.y), allowed.contains(resolution.z) else {
            throw MeshSurfaceDataError.invalidData("resolution")
        }
    }
}
