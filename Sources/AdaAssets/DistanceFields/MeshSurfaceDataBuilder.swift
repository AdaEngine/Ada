import Math

/// Bakes the colour and emission of the nearest surface into a coarse voxel grid of one geometry.
///
/// The work is synchronous and proportional to the voxel count; call it off the frame.
package enum MeshSurfaceDataBuilder {
    private static let paddingVoxels = 1

    package static func build(
        positions: [Vector3],
        textureCoordinates: [Vector2],
        indices: [UInt32],
        parts: [MeshSurfacePart]
    ) throws -> MeshSurfaceData {
        let triangles: [MeshDistanceFieldTriangle]
        do {
            triangles = try MeshDistanceFieldBuilder.triangles(positions: positions, indices: indices)
        } catch {
            throw MeshSurfaceDataError.invalidGeometry
        }
        let partOfTriangle = try Self.partIndices(parts: parts, triangleCount: triangles.count)
        let bvh = MeshDistanceFieldBVH(triangles: triangles)
        let extent = bvh.maximum - bvh.minimum
        let usable = MeshSurfaceData.maximumResolution - paddingVoxels * 2 - 1
        let voxelSize = max(max(extent.x, extent.y, extent.z) / Float(usable), 0.001)
        guard voxelSize.isFinite else { throw MeshSurfaceDataError.invalidGeometry }
        func axis(_ length: Float) -> Int {
            let count = Int((length / voxelSize).rounded(.up)) + paddingVoxels * 2
            return min(max(count, MeshSurfaceData.minimumResolution), MeshSurfaceData.maximumResolution)
        }
        let resolution = SIMD3<Int>(axis(extent.x), axis(extent.y), axis(extent.z))
        let size = Vector3(Float(resolution.x), Float(resolution.y), Float(resolution.z)) * voxelSize
        let minimum = (bvh.minimum + bvh.maximum) * 0.5 - size * 0.5
        let fallback = MeshSurfacePart(firstIndex: 0, indexCount: 0)
        let hasUV = textureCoordinates.count == positions.count

        var colour = [UInt32](repeating: 0, count: resolution.x * resolution.y * resolution.z)
        var emission = colour
        var index = 0
        for z in 0..<resolution.z {
            for y in 0..<resolution.y {
                for x in 0..<resolution.x {
                    defer { index += 1 }
                    let centre = minimum + Vector3(Float(x) + 0.5, Float(y) + 0.5, Float(z) + 0.5) * voxelSize
                    guard let hit = bvh.nearest(to: centre) else { continue }
                    let part = partOfTriangle[hit.source].map { parts[$0] } ?? fallback
                    var base = part.colour
                    if hasUV, let thumbnail = part.thumbnail {
                        let corners = (0..<3).map { Int(indices[hit.source * 3 + $0]) }
                        let weights = barycentric(hit.point, triangles: positions, corners: corners)
                        let uv = textureCoordinates[corners[0]] * weights.x + textureCoordinates[corners[1]] * weights.y
                            + textureCoordinates[corners[2]] * weights.z
                        let texel = thumbnail.linear(at: uv)
                        base = Vector4(base.x * texel.x, base.y * texel.y, base.z * texel.z, base.w * texel.w)
                    }
                    colour[index] = pack(base.x, base.y, base.z, base.w)
                    emission[index] = packEmission(part.emission)
                }
            }
        }
        return try MeshSurfaceData(
            resolution: resolution,
            voxelSize: voxelSize,
            minimum: minimum,
            colour: colour,
            emission: emission,
            key: MeshSurfaceDataKey(
                geometry: MeshDistanceFieldKey(positions: positions, indices: indices),
                textureCoordinates: textureCoordinates,
                parts: parts
            )
        )
    }

    /// The part of each triangle, or nil for a triangle that no part covers.
    private static func partIndices(parts: [MeshSurfacePart], triangleCount: Int) throws -> [Int?] {
        var result = [Int?](repeating: nil, count: triangleCount)
        for (number, part) in parts.enumerated() {
            guard part.firstIndex >= 0, part.indexCount >= 0, part.firstIndex % 3 == 0, part.indexCount % 3 == 0,
                part.firstIndex + part.indexCount <= triangleCount * 3
            else {
                throw MeshSurfaceDataError.invalidParts
            }
            for triangle in (part.firstIndex / 3)..<((part.firstIndex + part.indexCount) / 3) {
                result[triangle] = number
            }
        }
        return result
    }

    private static func barycentric(_ point: Vector3, triangles positions: [Vector3], corners: [Int]) -> Vector3 {
        let a = positions[corners[0]]
        let b = positions[corners[1]]
        let c = positions[corners[2]]
        let v0 = b - a
        let v1 = c - a
        let v2 = point - a
        let d00 = v0.dot(v0)
        let d01 = v0.dot(v1)
        let d11 = v1.dot(v1)
        let d20 = v2.dot(v0)
        let d21 = v2.dot(v1)
        let denominator = d00 * d11 - d01 * d01
        guard abs(denominator) > 1.0e-20 else {
            return Vector3(1, 0, 0)
        }
        let v = (d11 * d20 - d01 * d21) / denominator
        let w = (d00 * d21 - d01 * d20) / denominator
        return Vector3(1 - v - w, v, w)
    }

    private static func byte(_ value: Float) -> UInt32 {
        UInt32((min(max(value.isFinite ? value : 0, 0), 1) * 255).rounded())
    }

    private static func pack(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> UInt32 {
        byte(r) | byte(g) << 8 | byte(b) << 16 | byte(a) << 24
    }

    /// Colour in the lower bytes and strength, in units of `emissionScale`, in the alpha byte.
    private static func packEmission(_ emission: Vector3) -> UInt32 {
        let strength = max(emission.x, emission.y, emission.z)
        guard strength.isFinite, strength > 0 else {
            return 0
        }
        return pack(emission.x / strength, emission.y / strength, emission.z / strength, strength / MeshSurfaceData.emissionScale)
    }
}
