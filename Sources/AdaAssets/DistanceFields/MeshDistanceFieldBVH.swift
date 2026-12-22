import Math

struct MeshDistanceFieldTriangle {
    let a: Vector3
    let b: Vector3
    let c: Vector3
    /// The index of the triangle in the geometry, kept through the reordering of the hierarchy.
    var source = 0
}

/// A position-only hierarchy for closest-point and ray-parity queries.
struct MeshDistanceFieldBVH {
    private struct Node {
        var minimum: Vector3
        var maximum: Vector3
        /// First triangle of a leaf, or the index of the second child.
        var start: Int
        /// Zero for an inner node.
        var triangleCount: Int
    }

    private static let leafSize = 4
    /// Skewed so rays through voxel centres do not run along edges of axis-aligned geometry.
    private static let directions: [Vector3] = [
        [1, 0.000_713, 0.001_319], [0.001_137, 1, 0.000_571], [0.000_839, 0.001_021, 1]
    ]

    private var nodes: [Node] = []
    private var triangles: [MeshDistanceFieldTriangle]

    var minimum: Vector3 { nodes.first?.minimum ?? .zero }
    var maximum: Vector3 { nodes.first?.maximum ?? .zero }

    init(triangles: [MeshDistanceFieldTriangle]) {
        self.triangles = triangles
        if !triangles.isEmpty {
            build(0..<triangles.count)
        }
    }

    func distance(to point: Vector3) -> Float {
        var best = Float.greatestFiniteMagnitude
        var stack = [0]
        while let index = stack.popLast() {
            let node = nodes[index]
            guard boxDistanceSquared(point, node) < best else { continue }
            if node.triangleCount > 0 {
                for triangle in triangles[node.start..<(node.start + node.triangleCount)] {
                    best = min(best, distanceSquared(point, triangle))
                }
            } else {
                let first = index + 1
                let second = node.start
                // Visit the nearer child first so the farther one is more likely to be skipped.
                if boxDistanceSquared(point, nodes[first]) < boxDistanceSquared(point, nodes[second]) {
                    stack.append(second)
                    stack.append(first)
                } else {
                    stack.append(first)
                    stack.append(second)
                }
            }
        }
        return best.squareRoot()
    }

    /// The triangle closest to a point, with the closest point on it.
    func nearest(to point: Vector3) -> (source: Int, point: Vector3)? {
        var best = Float.greatestFiniteMagnitude
        var result: (source: Int, point: Vector3)?
        var stack = [0]
        while let index = stack.popLast(), !nodes.isEmpty {
            let node = nodes[index]
            guard boxDistanceSquared(point, node) < best else { continue }
            if node.triangleCount > 0 {
                for triangle in triangles[node.start..<(node.start + node.triangleCount)] {
                    let closest = closestPoint(point, triangle)
                    let delta = point - closest
                    let squared = delta.dot(delta)
                    if squared < best {
                        best = squared
                        result = (triangle.source, closest)
                    }
                }
            } else {
                stack.append(index + 1)
                stack.append(node.start)
            }
        }
        return result
    }

    /// Majority vote of the intersection parity along three directions.
    func contains(_ point: Vector3) -> Bool {
        var votes = 0
        for direction in Self.directions where intersections(from: point, direction: direction) % 2 == 1 {
            votes += 1
        }
        return votes >= 2
    }

    @discardableResult
    private mutating func build(_ range: Range<Int>) -> Int {
        var lower = triangles[range.lowerBound].a
        var upper = lower
        for triangle in triangles[range] {
            for point in [triangle.a, triangle.b, triangle.c] {
                lower = Vector3(min(lower.x, point.x), min(lower.y, point.y), min(lower.z, point.z))
                upper = Vector3(max(upper.x, point.x), max(upper.y, point.y), max(upper.z, point.z))
            }
        }
        let index = nodes.count
        nodes.append(Node(minimum: lower, maximum: upper, start: range.lowerBound, triangleCount: range.count))
        guard range.count > Self.leafSize else {
            return index
        }
        let extent = upper - lower
        let axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : (extent.y >= extent.z ? 1 : 2)
        triangles[range].sort { first, second in
            Self.component(first.a + first.b + first.c, axis) < Self.component(second.a + second.b + second.c, axis)
        }
        let middle = range.lowerBound + range.count / 2
        build(range.lowerBound..<middle)
        let second = build(middle..<range.upperBound)
        nodes[index].start = second
        nodes[index].triangleCount = 0
        return index
    }

    private static func component(_ vector: Vector3, _ axis: Int) -> Float {
        axis == 0 ? vector.x : (axis == 1 ? vector.y : vector.z)
    }

    private func boxDistanceSquared(_ point: Vector3, _ node: Node) -> Float {
        let x = max(node.minimum.x - point.x, 0, point.x - node.maximum.x)
        let y = max(node.minimum.y - point.y, 0, point.y - node.maximum.y)
        let z = max(node.minimum.z - point.z, 0, point.z - node.maximum.z)
        return x * x + y * y + z * z
    }

    private func distanceSquared(_ point: Vector3, _ triangle: MeshDistanceFieldTriangle) -> Float {
        let delta = point - closestPoint(point, triangle)
        return delta.dot(delta)
    }

    /// Closest point on a triangle, by the Voronoi region the point falls in.
    func closestPoint(_ point: Vector3, _ triangle: MeshDistanceFieldTriangle) -> Vector3 {
        let ab = triangle.b - triangle.a
        let ac = triangle.c - triangle.a
        let ap = point - triangle.a
        let d1 = ab.dot(ap)
        let d2 = ac.dot(ap)
        if d1 <= 0 && d2 <= 0 {
            return triangle.a
        }
        let bp = point - triangle.b
        let d3 = ab.dot(bp)
        let d4 = ac.dot(bp)
        if d3 >= 0 && d4 <= d3 {
            return triangle.b
        }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 {
            return triangle.a + ab * (d1 / (d1 - d3))
        }
        let cp = point - triangle.c
        let d5 = ab.dot(cp)
        let d6 = ac.dot(cp)
        if d6 >= 0 && d5 <= d6 {
            return triangle.c
        }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 {
            return triangle.a + ac * (d2 / (d2 - d6))
        }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0 {
            return triangle.b + (triangle.c - triangle.b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
        }
        let sum = va + vb + vc
        // A degenerate triangle has no face region; the corner nearest to the point stands for it.
        guard sum != 0 else {
            let corners = [triangle.a, triangle.b, triangle.c]
            return corners.min { ($0 - point).dot($0 - point) < ($1 - point).dot($1 - point) } ?? triangle.a
        }
        return triangle.a + ab * (vb / sum) + ac * (vc / sum)
    }

    private func intersections(from origin: Vector3, direction: Vector3) -> Int {
        let inverse = Vector3(1 / direction.x, 1 / direction.y, 1 / direction.z)
        var hits = 0
        var stack = [0]
        while let index = stack.popLast() {
            let node = nodes[index]
            guard rayEntersBox(origin, inverse, node) else { continue }
            if node.triangleCount > 0 {
                for triangle in triangles[node.start..<(node.start + node.triangleCount)] where rayHits(origin, direction, triangle) {
                    hits += 1
                }
            } else {
                stack.append(index + 1)
                stack.append(node.start)
            }
        }
        return hits
    }

    private func rayEntersBox(_ origin: Vector3, _ inverse: Vector3, _ node: Node) -> Bool {
        let x0 = (node.minimum.x - origin.x) * inverse.x
        let x1 = (node.maximum.x - origin.x) * inverse.x
        let y0 = (node.minimum.y - origin.y) * inverse.y
        let y1 = (node.maximum.y - origin.y) * inverse.y
        let z0 = (node.minimum.z - origin.z) * inverse.z
        let z1 = (node.maximum.z - origin.z) * inverse.z
        let entry = max(min(x0, x1), min(y0, y1), min(z0, z1))
        let exit = min(max(x0, x1), max(y0, y1), max(z0, z1))
        return exit >= max(entry, 0)
    }

    private func rayHits(_ origin: Vector3, _ direction: Vector3, _ triangle: MeshDistanceFieldTriangle) -> Bool {
        let ab = triangle.b - triangle.a
        let ac = triangle.c - triangle.a
        let p = direction.cross(ac)
        let determinant = ab.dot(p)
        guard determinant != 0 else {
            return false
        }
        let inverse = 1 / determinant
        let offset = origin - triangle.a
        let u = offset.dot(p) * inverse
        guard u >= 0, u <= 1 else {
            return false
        }
        let q = offset.cross(ab)
        let v = direction.dot(q) * inverse
        guard v >= 0, u + v <= 1 else {
            return false
        }
        return ac.dot(q) * inverse > 0
    }
}
