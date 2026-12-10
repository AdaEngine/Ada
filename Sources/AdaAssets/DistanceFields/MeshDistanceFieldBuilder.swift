import Math

/// Builds a mesh distance field from triangle positions.
///
/// The work is synchronous and proportional to the voxel count; call it off the frame.
package enum MeshDistanceFieldBuilder {
    private static let paddingVoxels = 2
    private static let smallestVoxel: Float = 0.001

    package static func build(positions: [Vector3], indices: [UInt32]) throws -> MeshDistanceField {
        let triangles = try triangles(positions: positions, indices: indices)
        let bvh = MeshDistanceFieldBVH(triangles: triangles)
        let extent = bvh.maximum - bvh.minimum
        // The longest axis fills the resolution limit, leaving padding and one voxel of rounding slack.
        let usable = MeshDistanceField.maximumResolution - paddingVoxels * 2 - 1
        let voxelSize = max(max(extent.x, extent.y, extent.z) / Float(usable), smallestVoxel)
        guard voxelSize.isFinite else { throw MeshDistanceFieldError.invalidGeometry }
        func axis(_ length: Float) -> Int {
            let count = Int((length / voxelSize).rounded(.up)) + paddingVoxels * 2
            return min(max(count, MeshDistanceField.minimumResolution), MeshDistanceField.maximumResolution)
        }
        let resolution = SIMD3<Int>(axis(extent.x), axis(extent.y), axis(extent.z))
        let size = Vector3(Float(resolution.x), Float(resolution.y), Float(resolution.z)) * voxelSize
        let minimum = (bvh.minimum + bvh.maximum) * 0.5 - size * 0.5
        let closed = isClosed(triangles)

        var distances = [Float](repeating: 0, count: resolution.x * resolution.y * resolution.z)
        var index = 0
        for z in 0..<resolution.z {
            for y in 0..<resolution.y {
                // A neighbour farther than one voxel from the surface cannot be separated from this sample by it.
                var previous: Float?
                for x in 0..<resolution.x {
                    let point = minimum + Vector3(Float(x) + 0.5, Float(y) + 0.5, Float(z) + 0.5) * voxelSize
                    let unsigned = bvh.distance(to: point)
                    var value: Float
                    if !closed {
                        // An open surface blocks from both sides, thickened by half a voxel.
                        value = unsigned - voxelSize * 0.5
                    } else if let previous, abs(previous) > voxelSize {
                        value = previous < 0 ? -unsigned : unsigned
                    } else {
                        value = bvh.contains(point) ? -unsigned : unsigned
                    }
                    previous = value
                    distances[index] = value
                    index += 1
                }
            }
        }
        let range = distances.reduce(voxelSize) { max($0, abs($1)) }
        let samples = distances.map { Int16(($0 / range * Float(Int16.max)).rounded()) }
        return try MeshDistanceField(
            resolution: resolution,
            voxelSize: voxelSize,
            minimum: minimum,
            range: range,
            samples: samples,
            key: MeshDistanceFieldKey(positions: positions, indices: indices),
            sourceTriangles: indices.count / 3
        )
    }

    static func triangles(positions: [Vector3], indices: [UInt32]) throws -> [MeshDistanceFieldTriangle] {
        guard !positions.isEmpty, !indices.isEmpty else { throw MeshDistanceFieldError.emptyGeometry }
        guard indices.count % 3 == 0 else { throw MeshDistanceFieldError.invalidGeometry }
        let count = indices.count / 3
        guard count <= MeshDistanceField.maximumSourceTriangles else { throw MeshDistanceFieldError.tooManyTriangles(count) }
        var triangles: [MeshDistanceFieldTriangle] = []
        triangles.reserveCapacity(count)
        for first in stride(from: 0, to: indices.count, by: 3) {
            var corners = (Vector3.zero, Vector3.zero, Vector3.zero)
            for offset in 0..<3 {
                let index = Int(indices[first + offset])
                guard index < positions.count else { throw MeshDistanceFieldError.invalidGeometry }
                let position = positions[index]
                guard position.x.isFinite, position.y.isFinite, position.z.isFinite else {
                    throw MeshDistanceFieldError.invalidGeometry
                }
                switch offset {
                case 0: corners.0 = position
                case 1: corners.1 = position
                default: corners.2 = position
                }
            }
            triangles.append(MeshDistanceFieldTriangle(a: corners.0, b: corners.1, c: corners.2, source: first / 3))
        }
        return triangles
    }

    /// Every edge is shared an even number of times. Vertices are welded by position, since render meshes split them.
    private static func isClosed(_ triangles: [MeshDistanceFieldTriangle]) -> Bool {
        var vertices: [SIMD3<UInt32>: Int] = [:]
        var edges: [SIMD2<Int>: Int] = [:]
        func vertex(_ position: Vector3) -> Int {
            // Adding zero folds negative zero into zero.
            let bits = SIMD3<UInt32>((position.x + 0).bitPattern, (position.y + 0).bitPattern, (position.z + 0).bitPattern)
            if let existing = vertices[bits] {
                return existing
            }
            let next = vertices.count
            vertices[bits] = next
            return next
        }
        for triangle in triangles {
            let ids = [vertex(triangle.a), vertex(triangle.b), vertex(triangle.c)]
            guard ids[0] != ids[1], ids[1] != ids[2], ids[2] != ids[0] else { continue }
            for (from, to) in [(ids[0], ids[1]), (ids[1], ids[2]), (ids[2], ids[0])] {
                edges[SIMD2<Int>(min(from, to), max(from, to)), default: 0] += 1
            }
        }
        return !edges.isEmpty && edges.values.allSatisfy { $0 % 2 == 0 }
    }
}
