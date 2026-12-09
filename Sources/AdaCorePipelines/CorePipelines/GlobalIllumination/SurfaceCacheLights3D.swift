import Math

/// Why a light does not take part in the surface cache of a view.
enum SurfaceCacheLightReason: String, Codable, Sendable {
    /// More lights than the cache can hold.
    case overBudget
    /// Too far from the cached ranges to reach them.
    case outOfRange
    /// No intensity or radiance.
    case disabled
}

/// The lights of the cache, read by `surface_cache_light_3d.wesl` as one array of vectors.
struct SurfaceCacheLightUniform: Sendable, Equatable {
    static let maximumDirectional = 4
    static let maximumLocal = 8

    /// xyz: world direction towards the light, w: unused.
    var directions: [Vector4] = Array(repeating: .zero, count: maximumDirectional)
    /// rgb: radiance times intensity.
    var directionalRadiance: [Vector4] = Array(repeating: .zero, count: maximumDirectional)
    /// xyz: position, w: range.
    var positions: [Vector4] = Array(repeating: .zero, count: maximumLocal)
    /// rgb: radiance times intensity.
    var localRadiance: [Vector4] = Array(repeating: .zero, count: maximumLocal)
    /// xyz: world direction the spot light shines along, w: cosine of the outer angle, or -1 for a point light.
    var spotDirections: [Vector4] = Array(repeating: .zero, count: maximumLocal)
    /// x: cosine of the inner angle.
    var spotInner: [Vector4] = Array(repeating: .zero, count: maximumLocal)
    /// x: directional light count, y: local light count.
    var counts: Vector4 = .zero

    /// What changed since the lights of the previous frame: every directional light reaches everywhere; a local light
    /// reaches its range around where it was and where it is, also when a directional light changed as well.
    func changes(since previous: Self) -> (everywhere: Bool, regions: [SurfaceCacheRegion3D]) {
        let everywhere = directionalLights != previous.directionalLights
        let current = localLights, before = previous.localLights
        var regions: [SurfaceCacheRegion3D] = []
        for light in before where !current.contains(light) {
            regions.append(SurfaceCacheRegion3D(centre: light[0].xyz, radius: light[0].w))
        }
        for light in current where !before.contains(light) {
            regions.append(SurfaceCacheRegion3D(centre: light[0].xyz, radius: light[0].w))
        }
        return (everywhere, regions)
    }

    /// Direction and radiance of each directional light, in the order of the scene.
    private var directionalLights: [[Vector4]] {
        (0..<Int(counts.x)).map { [directions[$0], directionalRadiance[$0]] }
    }

    /// Position and range, radiance, spot direction and inner cosine of each local light, in the order of distance.
    private var localLights: [[Vector4]] {
        (0..<Int(counts.y)).map { [positions[$0], localRadiance[$0], spotDirections[$0], spotInner[$0]] }
    }

    /// Counts, directions, directional radiance, positions, local radiance, spot directions and inner cosines, in this order.
    var packed: [Vector4] {
        [counts] + directions + directionalRadiance + positions + localRadiance + spotDirections + spotInner
    }
}

/// The lights that a view's surface cache uses, and the ones it left out.
struct SurfaceCacheLights3D: Sendable {
    struct LeftOut: Equatable, Sendable {
        var directional = 0
        var local = 0
        var reasons: Set<SurfaceCacheLightReason> = []
    }

    var uniform = SurfaceCacheLightUniform()
    var directional = 0
    var local = 0
    var leftOut = LeftOut()

    /// The farthest a light can matter: the coarsest range around the camera, plus the range of the light.
    static let reach = Float(SceneDistanceField3D.resolution) * SceneDistanceField3D.voxelSize(level: SceneDistanceField3D.levelCount - 1) / 2

    init(directional lights: [ExtractedDirectionalLight3D], local locals: [ExtractedLocalLight3D], camera: Vector3) {
        var usable: [ExtractedDirectionalLight3D] = []
        for light in lights {
            let radiance = light.radiance * max(light.intensity, 0)
            guard radiance.x + radiance.y + radiance.z > 0, light.directionToLight.squaredLength > 0 else {
                leftOut.directional += 1
                leftOut.reasons.insert(.disabled)
                continue
            }
            usable.append(light)
        }
        for light in usable.prefix(SurfaceCacheLightUniform.maximumDirectional) {
            let direction = light.directionToLight.normalized
            uniform.directions[directional] = Vector4(direction.x, direction.y, direction.z, 0)
            let radiance = light.radiance * max(light.intensity, 0)
            uniform.directionalRadiance[directional] = Vector4(radiance.x, radiance.y, radiance.z, 0)
            directional += 1
        }
        if usable.count > directional {
            leftOut.directional += usable.count - directional
            leftOut.reasons.insert(.overBudget)
        }

        // Local lights are ranked by how much they can light the cached ranges: nearest first.
        var candidates: [(distance: Float, light: ExtractedLocalLight3D)] = []
        for light in locals {
            let radiance = light.radiance * max(light.intensity, 0)
            guard radiance.x + radiance.y + radiance.z > 0, light.range > 0 else {
                leftOut.local += 1
                leftOut.reasons.insert(.disabled)
                continue
            }
            let distance = (light.position - camera).length
            guard distance <= Self.reach + light.range else {
                leftOut.local += 1
                leftOut.reasons.insert(.outOfRange)
                continue
            }
            candidates.append((distance, light))
        }
        candidates.sort { $0.distance < $1.distance }
        for candidate in candidates.prefix(SurfaceCacheLightUniform.maximumLocal) {
            let light = candidate.light
            uniform.positions[local] = Vector4(light.position.x, light.position.y, light.position.z, light.range)
            let radiance = light.radiance * max(light.intensity, 0)
            uniform.localRadiance[local] = Vector4(radiance.x, radiance.y, radiance.z, 0)
            if light.kind == .spot {
                let direction = light.direction.squaredLength > 0 ? light.direction.normalized : Vector3(0, 0, 1)
                uniform.spotDirections[local] = Vector4(direction.x, direction.y, direction.z, Math.cos(light.outerConeAngle * .pi / 180))
                uniform.spotInner[local] = Vector4(Math.cos(light.innerConeAngle * .pi / 180), 0, 0, 0)
            } else {
                uniform.spotDirections[local] = Vector4(0, 0, 0, -1)
            }
            local += 1
        }
        if candidates.count > local {
            leftOut.local += candidates.count - local
            leftOut.reasons.insert(.overBudget)
        }
        uniform.counts = Vector4(Float(directional), Float(local), 0, 0)
    }
}
