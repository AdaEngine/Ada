import Foundation
import Math

/// Why a mesh distance field could not be built or accepted.
package enum MeshDistanceFieldError: Error, Equatable, Sendable {
    case emptyGeometry
    case invalidGeometry
    case tooManyTriangles(Int)
    case invalidField(String)
}

/// A 128-bit digest of the geometry and the builder version.
package struct MeshDistanceFieldKey: Hashable, Sendable {
    package let high: UInt64
    package let low: UInt64

    package init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    /// Two independent FNV-1a streams. This detects change; it is not a cryptographic digest.
    package init(positions: [Vector3], indices: [UInt32]) {
        var high: UInt64 = 0xCBF2_9CE4_8422_2325
        var low: UInt64 = 0x6C62_272E_07BB_0142
        func combine(_ word: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                let byte = UInt64((word >> UInt32(shift)) & 0xFF)
                high = (high ^ byte) &* 0x0000_0100_0000_01B3
                low = (low ^ byte) &* 0x9E37_79B9_7F4A_7C15
            }
        }
        combine(MeshDistanceField.version)
        combine(UInt32(MeshDistanceField.maximumResolution))
        combine(UInt32(truncatingIfNeeded: positions.count))
        for position in positions {
            combine(position.x.bitPattern)
            combine(position.y.bitPattern)
            combine(position.z.bitPattern)
        }
        combine(UInt32(truncatingIfNeeded: indices.count))
        for index in indices {
            combine(index)
        }
        self.high = high
        self.low = low
    }
}

/// Signed distances of one geometry in its local space, sampled at voxel centres. Negative values are inside.
package struct MeshDistanceField: Sendable, Equatable {
    package static let version: UInt32 = 1
    package static let minimumResolution = 4
    package static let maximumResolution = 64
    package static let maximumFileSize = 4 * 1024 * 1024
    package static let maximumSourceTriangles = 1_000_000

    private static let magic: [UInt8] = Array("ADMF".utf8)
    private static let headerSize = 60

    package let resolution: SIMD3<Int>
    package let voxelSize: Float
    /// Lower corner of the sampled grid. The upper corner follows from the resolution and voxel size.
    package let minimum: Vector3
    /// The distance that the largest normalized sample stands for.
    package let range: Float
    package let samples: [Int16]
    package let key: MeshDistanceFieldKey
    package let sourceTriangles: Int

    package var maximum: Vector3 {
        minimum + Vector3(Float(resolution.x), Float(resolution.y), Float(resolution.z)) * voxelSize
    }

    package init(
        resolution: SIMD3<Int>,
        voxelSize: Float,
        minimum: Vector3,
        range: Float,
        samples: [Int16],
        key: MeshDistanceFieldKey,
        sourceTriangles: Int
    ) throws {
        try Self.validate(resolution: resolution)
        guard voxelSize.isFinite, voxelSize > 0 else { throw MeshDistanceFieldError.invalidField("voxel size") }
        guard range.isFinite, range > 0 else { throw MeshDistanceFieldError.invalidField("range") }
        guard samples.count == resolution.x * resolution.y * resolution.z else {
            throw MeshDistanceFieldError.invalidField("sample count")
        }
        guard (1...Self.maximumSourceTriangles).contains(sourceTriangles) else {
            throw MeshDistanceFieldError.invalidField("source triangle count")
        }
        self.resolution = resolution
        self.voxelSize = voxelSize
        self.minimum = minimum
        self.range = range
        self.samples = samples
        self.key = key
        self.sourceTriangles = sourceTriangles
        guard Self.isFinite(minimum), Self.isFinite(maximum) else { throw MeshDistanceFieldError.invalidField("bounds") }
    }

    /// Trilinearly filtered local distance. Points outside the grid add their distance to the grid.
    package func distance(at point: Vector3) -> Float {
        let upper = maximum
        let inside = Vector3(
            min(max(point.x, minimum.x), upper.x),
            min(max(point.y, minimum.y), upper.y),
            min(max(point.z, minimum.z), upper.z)
        )
        let grid = (inside - minimum) / voxelSize - Vector3(0.5, 0.5, 0.5)
        func axis(_ value: Float, _ count: Int) -> (Int, Int, Float) {
            let clamped = min(max(value, 0), Float(count - 1))
            let first = Int(clamped)
            return (first, min(first + 1, count - 1), clamped - Float(first))
        }
        let (x0, x1, tx) = axis(grid.x, resolution.x)
        let (y0, y1, ty) = axis(grid.y, resolution.y)
        let (z0, z1, tz) = axis(grid.z, resolution.z)
        func sample(_ x: Int, _ y: Int, _ z: Int) -> Float {
            Float(samples[x + resolution.x * (y + resolution.y * z)]) / Float(Int16.max) * range
        }
        func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
        let near = mix(mix(sample(x0, y0, z0), sample(x1, y0, z0), tx), mix(sample(x0, y1, z0), sample(x1, y1, z0), tx), ty)
        let far = mix(mix(sample(x0, y0, z1), sample(x1, y0, z1), tx), mix(sample(x0, y1, z1), sample(x1, y1, z1), tx), ty)
        return mix(near, far, tz) + (point - inside).length
    }

    /// A conservative world distance for an instance with the given axis scales and a point in its local space.
    package func worldDistance(atLocal point: Vector3, scale: Vector3) -> Float {
        distance(at: point) * min(abs(scale.x), abs(scale.y), abs(scale.z))
    }

    package func encoded() -> Data {
        var data = Data(capacity: Self.headerSize + samples.count * 2)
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
        append(range.bitPattern)
        append(UInt32(sourceTriangles))
        for sample in samples {
            append(sample)
        }
        return data
    }

    /// Rejects any file that breaks a format rule before allocating for its samples.
    package init(decoding data: Data) throws {
        let bytes = [UInt8](data.prefix(Self.maximumFileSize + 1))
        guard bytes.count >= Self.headerSize, bytes.count <= Self.maximumFileSize else {
            throw MeshDistanceFieldError.invalidField("file size")
        }
        guard Array(bytes[0..<4]) == Self.magic else { throw MeshDistanceFieldError.invalidField("magic") }
        func word(_ offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << UInt32($1 * 8) }
        }
        func wide(_ offset: Int) -> UInt64 {
            UInt64(word(offset)) | UInt64(word(offset + 4)) << 32
        }
        guard word(4) == Self.version else { throw MeshDistanceFieldError.invalidField("version") }
        let resolution = SIMD3<Int>(Int(word(24)), Int(word(28)), Int(word(32)))
        try Self.validate(resolution: resolution)
        let count = resolution.x * resolution.y * resolution.z
        guard bytes.count == Self.headerSize + count * 2 else { throw MeshDistanceFieldError.invalidField("file size") }
        let samples: [Int16] = (0..<count).map { index in
            let offset = Self.headerSize + index * 2
            return Int16(bitPattern: UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8)
        }
        try self.init(
            resolution: resolution,
            voxelSize: Float(bitPattern: word(36)),
            minimum: Vector3(Float(bitPattern: word(40)), Float(bitPattern: word(44)), Float(bitPattern: word(48))),
            range: Float(bitPattern: word(52)),
            samples: samples,
            key: MeshDistanceFieldKey(high: wide(8), low: wide(16)),
            sourceTriangles: Int(word(56))
        )
    }

    private static func validate(resolution: SIMD3<Int>) throws {
        let allowed = minimumResolution...maximumResolution
        guard allowed.contains(resolution.x), allowed.contains(resolution.y), allowed.contains(resolution.z) else {
            throw MeshDistanceFieldError.invalidField("resolution")
        }
    }

    private static func isFinite(_ value: Vector3) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }
}
