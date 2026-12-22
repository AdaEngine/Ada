import AdaEngine
@_spi(Internal) import AdaRender
import Math

struct Geometry {
    var positions: [Vector3] = []
    var normals: [Vector3] = []
    var colors: [Color] = []
    var indices: [UInt32] = []

    mutating func vertex(_ point: Vector3, _ normal: Vector3, _ color: Vector3, alpha: Float = 1) {
        positions.append(point)
        normals.append(normal)
        colors.append(Color(red: color.x, green: color.y, blue: color.z, alpha: alpha))
    }

    mutating func quad(_ a: Vector3, _ b: Vector3, _ c: Vector3, _ d: Vector3, color: Vector3) {
        let normal = (b - a).cross(d - a).normalized
        let offset = UInt32(positions.count)
        for point in [a, b, c, d] { vertex(point, normal, color) }
        indices += [offset, offset + 1, offset + 2, offset, offset + 2, offset + 3]
    }

    mutating func beam(from start: Vector3, to end: Vector3, width: Float, depth: Float, color: Vector3) {
        let along = (end - start).normalized
        let reference: Vector3 = abs(along.z) > 0.9 ? .up : [0, 0, 1]
        let across = along.cross(reference).normalized * (width * 0.5)
        let up = across.cross(along).normalized * (depth * 0.5)
        let sides = [-across - up, -across + up, across + up, across - up]
        for index in sides.indices {
            let a = sides[index]
            let b = sides[(index + 1) % sides.count]
            quad(start + a, start + b, end + b, end + a, color: color)
        }
        quad(start + sides[3], start + sides[2], start + sides[1], start + sides[0], color: color)
        quad(end + sides[0], end + sides[1], end + sides[2], end + sides[3], color: color)
    }

    mutating func ellipsoid(
        _ center: Vector3,
        _ radii: Vector3,
        color: Vector3,
        axis: Vector3 = .up,
        rings: Int = 24,
        segments: Int = 32,
        texture: Float = 0.04,
        folds: Float = 0
    ) {
        let up = axis.normalized
        let right = up.cross([0, 0, 1]).normalized
        let forward = right.cross(up)
        let offset = UInt32(positions.count)
        for ring in 0...rings {
            let theta = Float.pi * Float(ring) / Float(rings)
            for segment in 0...segments {
                let phi = 2 * Float.pi * Float(segment) / Float(segments)
                let x = Math.sin(theta) * Math.cos(phi)
                let y = Math.cos(theta)
                let z = Math.sin(theta) * Math.sin(phi)
                let grain = noise(x * 13 + y * 4, z * 13 + y * 7)
                let wrinkles = Math.sin(y * 23 + x * 2.6 + z * 1.5)
                let variation = 1 + grain * texture + wrinkles * folds
                let surface = right * (x * radii.x) + up * (y * radii.y) + forward * (z * radii.z)
                let normal = right * (x / radii.x) + up * (y / radii.y) + forward * (z / radii.z)
                let wrinkleShade = 1 + grain * texture + wrinkles * folds * 1.7
                vertex(center + surface * variation, normal.normalized, color * wrinkleShade)
            }
        }
        let stride = UInt32(segments + 1)
        for ring in 0..<rings {
            for segment in 0..<segments {
                let point = offset + UInt32(ring) * stride + UInt32(segment)
                let next = point + stride
                indices += [point, point + 1, next, point + 1, next + 1, next]
            }
        }
    }

    mutating func constrainNormalsNearCrease(_ isNearCrease: (Vector3) -> Bool) {
        for start in stride(from: 0, to: indices.count, by: 3) {
            let a = positions[Int(indices[start])]
            let b = positions[Int(indices[start + 1])]
            let c = positions[Int(indices[start + 2])]
            guard isNearCrease(a) || isNearCrease(b) || isNearCrease(c) else { continue }
            let face = (b - a).cross(c - a).normalized
            for corner in start..<(start + 3) {
                let index = Int(indices[corner])
                guard face.dot(normals[index]) < 0.94 else { continue }
                indices[corner] = UInt32(positions.count)
                positions.append(positions[index])
                normals.append(face)
                colors.append(colors[index])
            }
        }
    }

    func descriptor(named name: String, above cutoff: Float? = nil, rockScale: Float? = nil) -> MeshDescriptor {
        var result = MeshDescriptor(name: name)
        result.positions = MeshBuffer(positions)
        result.normals = MeshBuffer(normals)
        result.colors = MeshBuffer(colors)
        if let rockScale {
            let coordinates = positions.map { point in
                Vector2(
                    (point.x + point.z * 0.32) / rockScale,
                    (point.z + (point.y - 3_300) * 0.65) / rockScale
                )
            }
            result.textureCoordinates = MeshBuffer(coordinates)
        }
        if let cutoff {
            // Omit geometry hidden below the cloud floor, including the flat base of the terrain grids.
            result.indicies = []
            result.indicies.reserveCapacity(indices.count)
            for start in stride(from: 0, to: indices.count, by: 3) {
                let triangle = indices[start..<(start + 3)]
                if triangle.contains(where: { positions[Int($0)].y >= cutoff }) {
                    result.indicies.append(contentsOf: triangle)
                }
            }
        } else {
            result.indicies = indices
        }
        return result
    }
}

func limit(_ value: Float) -> Float { min(1, max(0, value)) }

func smooth(_ value: Float) -> Float {
    let t = limit(value)
    return t * t * (3 - 2 * t)
}

func cell(_ x: Int, _ z: Int) -> Float {
    var bits = UInt32(truncatingIfNeeded: x) &* 0x9E3779B1
    bits ^= UInt32(truncatingIfNeeded: z) &* 0x85EBCA77
    bits ^= bits >> 16
    bits = bits &* 0x7FEB352D
    bits ^= bits >> 15
    bits = bits &* 0x846CA68B
    bits ^= bits >> 16
    return Float(bits >> 8) / 8_388_608 - 1
}

func noise(_ x: Float, _ z: Float) -> Float {
    let i = Int(x.rounded(.down))
    let j = Int(z.rounded(.down))
    let u = smooth(x - Float(i))
    let v = smooth(z - Float(j))
    return Math.lerpf(Math.lerpf(cell(i, j), cell(i + 1, j), u), Math.lerpf(cell(i, j + 1), cell(i + 1, j + 1), u), v)
}

func strata(_ x: Float, _ z: Float) -> Float {
    noise(x, z) * 0.55 + noise(x * 2.13 + 19, z * 2.13) * 0.27
        + noise(x * 4.23, z * 4.23 + 31) * 0.13 + noise(x * 8.41, z * 8.41) * 0.05
}
