@testable import AdaAssets
import Foundation
import Math
import Testing

@Suite("Mesh distance fields")
struct MeshDistanceFieldTests {
    // MARK: Format limits (data-model.md MeshDistanceField)

    @Test
    func builtFieldStaysWithinTheFormatLimits() throws {
        let box = Geometry.box(halfExtents: [4, 0.05, 1])
        let field = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices)
        for axis in [field.resolution.x, field.resolution.y, field.resolution.z] {
            #expect((MeshDistanceField.minimumResolution...MeshDistanceField.maximumResolution).contains(axis))
        }
        #expect(field.voxelSize.isFinite && field.voxelSize > 0)
        #expect(field.range.isFinite && field.range > 0)
        #expect(field.samples.count == field.resolution.x * field.resolution.y * field.resolution.z)
        #expect(field.sourceTriangles == 12)
        #expect(field.encoded().count <= MeshDistanceField.maximumFileSize)
        // The grid encloses the geometry.
        #expect(field.minimum.x < -4 && field.minimum.y < -0.05 && field.minimum.z < -1)
        #expect(field.maximum.x > 4 && field.maximum.y > 0.05 && field.maximum.z > 1)
    }

    @Test
    func rejectsEmptyInvalidAndOversizedGeometry() {
        #expect(throws: MeshDistanceFieldError.emptyGeometry) {
            try MeshDistanceFieldBuilder.build(positions: [], indices: [])
        }
        #expect(throws: MeshDistanceFieldError.invalidGeometry) {
            try MeshDistanceFieldBuilder.build(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]], indices: [0, 1, 3])
        }
        #expect(throws: MeshDistanceFieldError.invalidGeometry) {
            try MeshDistanceFieldBuilder.build(positions: [[0, 0, 0], [.infinity, 0, 0], [0, 1, 0]], indices: [0, 1, 2])
        }
        let count = MeshDistanceField.maximumSourceTriangles + 1
        #expect(throws: MeshDistanceFieldError.tooManyTriangles(count)) {
            try MeshDistanceFieldBuilder.build(
                positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]],
                indices: (0..<count * 3).map { UInt32($0 % 3) }
            )
        }
    }

    // MARK: Accuracy (SC-005)

    @Test
    func boxDistanceIsWithinOneVoxelDiagonal() throws {
        let half = Vector3(1, 0.6, 0.8)
        let box = Geometry.box(halfExtents: half)
        let field = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices)
        let largestError = Self.largestError(field) { point in
            let q = Vector3(abs(point.x) - half.x, abs(point.y) - half.y, abs(point.z) - half.z)
            let outside = Vector3(max(q.x, 0), max(q.y, 0), max(q.z, 0)).length
            return outside + min(max(q.x, q.y, q.z), 0)
        }
        #expect(largestError <= field.voxelSize * Float(3).squareRoot())
    }

    @Test
    func sphereDistanceIsWithinOneVoxelDiagonalAndSignedInside() throws {
        let sphere = Geometry.sphere(radius: 1, rings: 24, segments: 48)
        let field = try MeshDistanceFieldBuilder.build(positions: sphere.positions, indices: sphere.indices)
        let largestError = Self.largestError(field) { $0.length - 1 }
        #expect(largestError <= field.voxelSize * Float(3).squareRoot())
        #expect(field.distance(at: .zero) < -0.8)
        #expect(field.distance(at: [3, 0, 0]) > 1.8)
    }

    // MARK: Open meshes, winding and scale

    @Test
    func openMeshBlocksFromBothSides() throws {
        let plane = Geometry.plane(halfSize: 1)
        let field = try MeshDistanceFieldBuilder.build(positions: plane.positions, indices: plane.indices)
        // Both sides see the same distance, and the surface itself is thickened by half a voxel.
        let above = field.distance(at: [0, field.voxelSize * 1.5, 0])
        let below = field.distance(at: [0, -field.voxelSize * 1.5, 0])
        #expect(abs(above - below) < field.voxelSize * 0.25)
        #expect(above > 0 && above < field.voxelSize * 1.5)
        #expect(field.distance(at: .zero) <= 0)
    }

    @Test
    func mirroredWindingKeepsTheInsideNegative() throws {
        let box = Geometry.box(halfExtents: [1, 1, 1])
        let mirrored = box.positions.map { Vector3(-$0.x, $0.y, $0.z) }
        let field = try MeshDistanceFieldBuilder.build(positions: mirrored, indices: box.indices)
        #expect(field.distance(at: .zero) < -0.8)
        #expect(field.distance(at: [1.5, 0, 0]) > 0.3)
    }

    @Test
    func nonUniformAndMirroredInstanceScaleNeverOverestimatesTheDistance() throws {
        let box = Geometry.box(halfExtents: [1, 1, 1])
        let field = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices)
        let local = Vector3(2, 0, 0)
        let scale = Vector3(-3, 0.5, 2)
        // The true world distance along x is 3, the conservative answer uses the smallest axis scale.
        let world = field.worldDistance(atLocal: local, scale: scale)
        #expect(world > 0.35 && world <= 3)
        #expect(abs(world - field.distance(at: local) * 0.5) < 0.001)
    }

    // MARK: Reuse, rebuild and damaged files

    @Test
    func encodedFieldRoundTrips() throws {
        let box = Geometry.box(halfExtents: [1, 0.5, 0.25])
        let field = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices)
        let decoded = try MeshDistanceField(decoding: field.encoded())
        #expect(decoded == field)
    }

    @Test
    func keyFollowsTheGeometry() {
        let box = Geometry.box(halfExtents: [1, 1, 1])
        let key = MeshDistanceFieldKey(positions: box.positions, indices: box.indices)
        #expect(key == MeshDistanceFieldKey(positions: box.positions, indices: box.indices))
        var moved = box.positions
        moved[0].x += 0.001
        #expect(key != MeshDistanceFieldKey(positions: moved, indices: box.indices))
        var reordered = box.indices
        reordered.swapAt(0, 1)
        #expect(key != MeshDistanceFieldKey(positions: box.positions, indices: reordered))
    }

    @Test
    func cacheReusesFieldsAcrossRunsAndRebuildsAfterAGeometryChange() throws {
        try Self.withTemporaryDirectory { directory in
            let box = Geometry.box(halfExtents: [1, 1, 1])
            let first = try MeshDistanceFieldCache(directory: directory).field(positions: box.positions, indices: box.indices)
            #expect(!first.wasCached)
            let nextRun = try MeshDistanceFieldCache(directory: directory).field(positions: box.positions, indices: box.indices)
            #expect(nextRun.wasCached)
            #expect(nextRun.field == first.field)
            let taller = box.positions.map { Vector3($0.x, $0.y * 2, $0.z) }
            let changed = try MeshDistanceFieldCache(directory: directory).field(positions: taller, indices: box.indices)
            #expect(!changed.wasCached)
            #expect(changed.field.key != first.field.key)
        }
    }

    @Test
    func damagedFilesAreRejectedWithAReason() throws {
        let box = Geometry.box(halfExtents: [1, 1, 1])
        let field = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices)
        let valid = field.encoded()
        try #require(valid.count > 60)
        var wrongMagic = valid
        wrongMagic[wrongMagic.startIndex] ^= 0xFF
        var wrongVersion = valid
        wrongVersion[wrongVersion.startIndex + 4] = 99
        var hugeResolution = valid
        hugeResolution[hugeResolution.startIndex + 24] = 200
        var notFiniteVoxel = valid
        notFiniteVoxel.replaceSubrange(36..<40, with: [0, 0, 0x80, 0x7F])
        let truncated = valid.prefix(valid.count - 2)
        let extended = valid + Data([0, 0])
        for data in [Data(), wrongMagic, wrongVersion, hugeResolution, notFiniteVoxel, Data(truncated), extended] {
            #expect(throws: MeshDistanceFieldError.self) { try MeshDistanceField(decoding: data) }
        }
    }

    @Test
    func cacheRebuildsADamagedFile() throws {
        try Self.withTemporaryDirectory { directory in
            let box = Geometry.box(halfExtents: [1, 1, 1])
            let cache = MeshDistanceFieldCache(directory: directory)
            let first = try cache.field(positions: box.positions, indices: box.indices)
            let file = try #require(cache.fileURL(for: first.field.key))
            #expect(file.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path)
            try Data([1, 2, 3]).write(to: file)
            let rebuilt = try cache.field(positions: box.positions, indices: box.indices)
            #expect(!rebuilt.wasCached)
            #expect(rebuilt.rejection != nil)
            #expect(rebuilt.field == first.field)
            #expect(try cache.field(positions: box.positions, indices: box.indices).wasCached)
        }
    }

    @Test
    func cacheStaysWithinItsTotalSize() throws {
        try Self.withTemporaryDirectory { directory in
            let box = Geometry.box(halfExtents: [1, 1, 1])
            let size = try MeshDistanceFieldBuilder.build(positions: box.positions, indices: box.indices).encoded().count
            try #require(size > 60)
            let cache = MeshDistanceFieldCache(directory: directory, maximumBytes: size * 2)
            for scale in [1, 2, 3, 4] {
                _ = try cache.field(positions: box.positions.map { $0 * Float(scale) }, indices: box.indices)
            }
            let stored = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
            let total = try stored.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
            #expect(total > 0)
            #expect(total <= size * 2)
        }
    }

    // MARK: Helpers

    private static func largestError(_ field: MeshDistanceField, truth: (Vector3) -> Float) -> Float {
        var largest: Float = 0
        let extent = field.maximum - field.minimum
        let steps = 11
        for z in 0..<steps {
            for y in 0..<steps {
                for x in 0..<steps {
                    // Sample inside the grid and away from voxel centres.
                    let fraction = Vector3(Float(x) + 0.37, Float(y) + 0.61, Float(z) + 0.53) / Float(steps)
                    let point = field.minimum + Vector3(extent.x * fraction.x, extent.y * fraction.y, extent.z * fraction.z)
                    largest = max(largest, abs(field.distance(at: point) - truth(point)))
                }
            }
        }
        return largest
    }

    private static func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ada-mesh-distance-fields-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }
}

private struct Geometry {
    let positions: [Vector3]
    let indices: [UInt32]

    static func box(halfExtents h: Vector3) -> Self {
        let positions: [Vector3] = (0..<8).map { corner in
            Vector3(corner & 1 == 0 ? -h.x : h.x, corner & 2 == 0 ? -h.y : h.y, corner & 4 == 0 ? -h.z : h.z)
        }
        let indices: [UInt32] = [
            0, 4, 6, 0, 6, 2, 1, 3, 7, 1, 7, 5, 0, 1, 5, 0, 5, 4,
            2, 6, 7, 2, 7, 3, 0, 2, 3, 0, 3, 1, 4, 5, 7, 4, 7, 6
        ]
        return Self(positions: positions, indices: indices)
    }

    static func plane(halfSize: Float) -> Self {
        Self(
            positions: [[-halfSize, 0, -halfSize], [halfSize, 0, -halfSize], [halfSize, 0, halfSize], [-halfSize, 0, halfSize]],
            indices: [0, 1, 2, 0, 2, 3]
        )
    }

    /// A closed sphere with shared pole and seam vertices.
    static func sphere(radius: Float, rings: Int, segments: Int) -> Self {
        var positions: [Vector3] = [[0, radius, 0]]
        for ring in 1..<rings {
            let polar = Float.pi * Float(ring) / Float(rings)
            for segment in 0..<segments {
                let azimuth = 2 * Float.pi * Float(segment) / Float(segments)
                let direction = Vector3(sinf(polar) * cosf(azimuth), cosf(polar), sinf(polar) * sinf(azimuth))
                positions.append(direction * radius)
            }
        }
        positions.append([0, -radius, 0])
        var indices: [UInt32] = []
        let bottom = UInt32(positions.count - 1)
        func vertex(_ ring: Int, _ segment: Int) -> UInt32 { UInt32(1 + (ring - 1) * segments + segment % segments) }
        for segment in 0..<segments {
            indices += [0, vertex(1, segment + 1), vertex(1, segment)]
            indices += [bottom, vertex(rings - 1, segment), vertex(rings - 1, segment + 1)]
        }
        for ring in 1..<(rings - 1) {
            for segment in 0..<segments {
                indices += [vertex(ring, segment), vertex(ring, segment + 1), vertex(ring + 1, segment + 1)]
                indices += [vertex(ring, segment), vertex(ring + 1, segment + 1), vertex(ring + 1, segment)]
            }
        }
        return Self(positions: positions, indices: indices)
    }
}
