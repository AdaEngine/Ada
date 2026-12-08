import AdaAssets
@_spi(Internal) import AdaRender
import Foundation
import Math
import Synchronization

/// The colour and emission that the surface cache takes from the material of a mesh part.
struct SurfaceMaterial3D: Equatable, Sendable {
    /// Linear base colour factor.
    private(set) var colour: Vector4 = [0.8, 0.8, 0.8, 1]
    /// Linear emitted radiance, or zero.
    private(set) var emission: Vector3 = .zero
    /// The CPU copy of the base colour texture, when the texture has one.
    private(set) var thumbnail: ColourThumbnail?
    /// Changes whenever a baked colour would change.
    private(set) var digest: UInt64 = 0

    init() {
        digest = Self.digest(colour: colour, emission: emission, thumbnail: thumbnail)
    }

    init(_ material: Material) {
        defer {
            digest = Self.digest(colour: colour, emission: emission, thumbnail: thumbnail)
        }
        guard let pbr = material as? PBRMaterial else {
            return
        }
        colour = pbr.baseColorFactor
        thumbnail = pbr.baseColorTexture?.colourThumbnail
        var emitted = pbr.emissiveFactor * max(pbr.emissiveStrength, 0)
        if let texture = pbr.emissiveTexture?.colourThumbnail {
            // The average colour of the texture stands for it; its pattern is lost.
            emitted *= Self.average(texture)
        }
        emission = Vector3(max(emitted.x, 0), max(emitted.y, 0), max(emitted.z, 0))
    }

    private static func average(_ thumbnail: ColourThumbnail) -> Vector3 {
        var sum = Vector3.zero
        for y in 0..<thumbnail.height {
            for x in 0..<thumbnail.width {
                let texel = thumbnail.linear(at: Vector2((Float(x) + 0.5) / Float(thumbnail.width), (Float(y) + 0.5) / Float(thumbnail.height)))
                sum += Vector3(texel.x, texel.y, texel.z)
            }
        }
        return sum / Float(thumbnail.width * thumbnail.height)
    }

    private static func digest(colour: Vector4, emission: Vector3, thumbnail: ColourThumbnail?) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for value in [colour.x, colour.y, colour.z, colour.w, emission.x, emission.y, emission.z] {
            for shift in stride(from: 0, to: 32, by: 8) {
                hash = (hash ^ UInt64((value.bitPattern >> UInt32(shift)) & 0xFF)) &* 0x0000_0100_0000_01B3
            }
        }
        return hash ^ (thumbnail?.digest ?? 0)
    }
}

/// The surface materials of the placements, kept between frames so that a material is only read again when it changes.
final class SurfaceMaterialCache3D: Sendable {
    /// What the surface material is made of; equal inputs make an equal material.
    private struct Inputs: Equatable {
        var colour: Vector4
        var emissive: Vector3
        var strength: Float
        var base: ColourThumbnail?
        var emission: ColourThumbnail?

        init?(_ material: Material) {
            guard let pbr = material as? PBRMaterial else {
                return nil
            }
            colour = pbr.baseColorFactor
            emissive = pbr.emissiveFactor
            strength = pbr.emissiveStrength
            base = pbr.baseColorTexture?.colourThumbnail
            emission = pbr.emissiveTexture?.colourThumbnail
        }
    }

    private struct Entry {
        let inputs: Inputs?
        let surface: SurfaceMaterial3D
    }

    private struct State {
        var entries: [ObjectIdentifier: Entry] = [:]
        var computed = 0
    }

    /// More materials than any scene keeps near the camera; past it the cache starts over.
    private static let limit = 4096
    private let state = Mutex<State>(State())

    /// Materials read since the cache was made.
    var computed: Int {
        state.withLock { $0.computed }
    }

    /// The surface material, read again only when the material changed. Thumbnails compare in constant time while
    /// their texels are shared.
    func surface(for material: Material) -> SurfaceMaterial3D {
        let key = ObjectIdentifier(material)
        let inputs = Inputs(material)
        if let entry = state.withLock({ $0.entries[key] }), entry.inputs == inputs {
            return entry.surface
        }
        let surface = SurfaceMaterial3D(material)
        state.withLock { state in
            if state.entries.count >= Self.limit {
                state.entries.removeAll()
            }
            state.entries[key] = Entry(inputs: inputs, surface: surface)
            state.computed += 1
        }
        return surface
    }
}

/// A sphere of the world whose cached light changed, such as the range of a light that moved.
struct SurfaceCacheRegion3D: Equatable, Sendable {
    var centre: Vector3
    var radius: Float
}

/// Which bricks of the cache of one view are refreshed in a frame.
///
/// A brick that was composed again is refreshed first, nearest first. Then come the bricks of regions whose light
/// changed, nearest first and within ``boostedBudget``; their refreshes replace more of what they stored. The frame's
/// remaining budget goes round robin over the bricks that hold surfaces. A change of every brick, such as a turning
/// sun, only boosts the bricks the round robin reaches. A region boosts a brick again at most every ``rearmFrames``
/// frames, and a change of every brick at most every ``rearmRefreshes`` refreshes of it, so that a light that keeps
/// changing does not keep the bounced light noisy. A region boosts a brick that a change of every brick boosted
/// last without waiting, so that a local light that changes while the sun turns is still refreshed first.
struct SurfaceCache3D: Sendable {
    /// Bricks of 8^3 voxels that are refreshed in one frame.
    static let brickBudget = 128
    /// The share of a refresh in the stored radiance. Direct light and emission are not delayed by it: the stored
    /// radiance never falls below them.
    static let historyWeight: Float = 0.15
    /// The share during the first refreshes of a view, so that its light builds up quickly.
    static let startWeight: Float = 0.6
    /// Refreshes of a view that use `startWeight`.
    static let startFrames = 16
    /// Refreshes after a change that use the faster weight of `surface_cache_light_3d.wesl`, so that light that left
    /// a region fades in a few refreshes instead of many.
    static let boostedRefreshes = 4
    /// The most bricks per frame that changed regions take, so that the round robin over the rest keeps going.
    static let boostedBudget = 96
    /// Frames before a region can boost a brick that a region boosted. A change in between is kept and boosts it then.
    static let rearmFrames = 16
    /// Refreshes of a brick after it was boosted before a change of every brick can boost it again, so that boosts
    /// stay a fixed share of its refreshes however many bricks the round robin goes over. A change in between is kept.
    static let rearmRefreshes = 16
    /// How far the light of a brick whose content changed can have reached its neighbours.
    static let changeReach: Float = 4
    /// The refreshed radiance of one frame's bricks before the store pass: one `Vector4` per voxel.
    static let resultsBytes = brickBudget * 512 * MemoryLayout<Vector4>.stride
    private static let voxelsPerView = SceneDistanceField3D.levelCount * SceneDistanceField3D.resolution * SceneDistanceField3D.resolution
        * SceneDistanceField3D.resolution
    /// The albedo and emission volumes as `rgba8`, allocated with the distance volumes of the view.
    static let materialBytesPerView = voxelsPerView * (4 + 4)
    /// The radiance volumes as `rgba16f` and the refresh results, allocated when the cache first runs for the view.
    static let radianceBytesPerView = voxelsPerView * 8 + resultsBytes
    /// Cache memory of one view.
    static let bytesPerView = materialBytesPerView + radianceBytesPerView

    struct Brick: Hashable, Sendable {
        let level: Int
        /// The brick position inside the wrapping volume, in bricks.
        let storage: SIMD3<Int>
        /// The brick position in world space, in bricks of its level.
        let coordinate: SIMD3<Int>

        static func == (left: Self, right: Self) -> Bool {
            left.level == right.level && left.storage == right.storage
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(level)
            hasher.combine(storage)
        }
    }

    struct Plan: Sendable {
        var bricks: [Brick] = []
        /// How many of the bricks were composed again since they were last refreshed.
        var fresh = 0
        /// Bricks that hold surfaces.
        var occupied = 0
        /// Planned bricks whose storage held another place or nothing before: their old radiance is discarded.
        var resetting: Set<Brick> = []
        /// Refreshes of the occupied brick nearest to the camera since it took its place, shown up to 8.
        var bounces = 0
        /// Planned bricks in a changed region: their refresh replaces more of what they stored.
        var boosted: Set<Brick> = []
        /// Bricks that took a new place but wait for their first refresh: their old light is cleared now.
        var cleared: [Brick] = []
    }

    /// Occupied bricks by storage place, each with the refreshes it received since it took its world place.
    private var occupied: [Brick: Int] = [:]
    /// Storage bricks whose next refresh replaces whatever they stored.
    private var resetting: Set<Brick> = []
    /// Bricks of changed regions, with the boosted refreshes they have left.
    private var boosted: [Brick: Int] = [:]
    /// Boosted bricks of a changed region, which take the share of ``boostedBudget`` before the round robin.
    private var prioritized: Set<Brick> = []
    /// The frame a region last boosted each brick in.
    private var regionArmedAt: [Brick: Int] = [:]
    /// Refreshes of each brick since it was last boosted, until they reach ``rearmRefreshes``.
    private var refreshesSinceArm: [Brick: Int] = [:]
    /// Bricks that changed again while they could not be boosted, and whether the change was a region.
    private var deferred: [Brick: Bool] = [:]
    private var frame = 0
    /// Bricks that took a new place and still hold the light of the old one.
    private var awaitingClear: Set<Brick> = []
    private var order: [Brick] = []
    private var orderIsStale = false
    private var pending: [Brick] = []
    private var cursor = 0

    var occupiedCount: Int { occupied.count }

    mutating func plan(composed bricks: [SceneDistanceField3D.BrickUpdate], camera: Vector3) -> Plan {
        frame += 1
        for (brick, region) in deferred where canArm(brick, region: region) {
            deferred.removeValue(forKey: brick)
            arm(brick, prioritized: region)
        }
        var changed: [SurfaceCacheRegion3D] = []
        for update in bricks {
            let brick = Brick(level: update.level, storage: update.storage, coordinate: update.coordinate)
            let holdsSurfaces = !update.instances.isEmpty
            let index = occupied.index(forKey: brick)
            let was = index != nil
            if holdsSurfaces {
                // Equality ignores the world place, so a storage brick that wrapped to a new place is replaced
                // explicitly: a dictionary update would keep the old key and with it the old coordinate.
                if let index, occupied.keys[index].coordinate == brick.coordinate {
                    // Composed again in the same place: its content changed, and with it the light it sent out.
                    changed.append(SurfaceCacheRegion3D(centre: Self.centre(brick), radius: Self.changeReach))
                } else {
                    if let index {
                        occupied.remove(at: index)
                    }
                    occupied[brick] = 0
                    forgetBoost(brick)
                    resetting.remove(brick)
                    resetting.insert(brick)
                    awaitingClear.remove(brick)
                    awaitingClear.insert(brick)
                    orderIsStale = true
                }
            } else if was {
                let stayed = occupied.index(forKey: brick).map { occupied.keys[$0].coordinate == brick.coordinate } ?? false
                if stayed {
                    // The surfaces left this place; the light they sent out goes with them.
                    changed.append(SurfaceCacheRegion3D(centre: Self.centre(brick), radius: Self.changeReach))
                }
                occupied.removeValue(forKey: brick)
                forgetBoost(brick)
                resetting.remove(brick)
                awaitingClear.remove(brick)
                orderIsStale = true
                if !stayed {
                    // It wrapped to a place without surfaces: the light of the old place is cleared in this frame,
                    // and nothing is left to refresh.
                    pending.removeAll { $0 == brick }
                    awaitingClear.insert(brick)
                    continue
                }
            }
            // A brick that just lost its surfaces is refreshed once more, so that its old light is cleared.
            if holdsSurfaces || was {
                pending.removeAll { $0 == brick }
                pending.append(brick)
            }
        }
        markChanged(regions: changed)
        pending.sort { Self.distance($0, camera) < Self.distance($1, camera) }
        var plan = Plan(occupied: occupied.count)
        plan.bricks = Array(pending.prefix(Self.brickBudget))
        plan.fresh = plan.bricks.count
        pending.removeFirst(plan.bricks.count)
        var chosen = Set(plan.bricks)
        if plan.bricks.count < Self.brickBudget, !prioritized.isEmpty {
            let share = min(Self.boostedBudget, Self.brickBudget - plan.bricks.count)
            let nearest = prioritized.filter { !chosen.contains($0) }.sorted { Self.distance($0, camera) < Self.distance($1, camera) }
            for brick in nearest.prefix(share) {
                plan.bricks.append(brick)
                chosen.insert(brick)
            }
        }
        if plan.bricks.count < Self.brickBudget, !occupied.isEmpty {
            if orderIsStale {
                order = occupied.keys.sorted { ($0.level, $0.storage.z, $0.storage.y, $0.storage.x) < ($1.level, $1.storage.z, $1.storage.y, $1.storage.x) }
                orderIsStale = false
            }
            var examined = 0
            while plan.bricks.count < Self.brickBudget, examined < order.count {
                cursor = (cursor + 1) % order.count
                examined += 1
                let brick = order[cursor]
                if !chosen.contains(brick) {
                    plan.bricks.append(brick)
                }
            }
        }
        for brick in plan.bricks {
            if let index = occupied.index(forKey: brick) {
                occupied.values[index] += 1
            }
            if let count = refreshesSinceArm[brick] {
                refreshesSinceArm[brick] = count + 1 < Self.rearmRefreshes ? count + 1 : nil
            }
            if resetting.contains(brick) {
                plan.resetting.insert(brick)
            } else if let left = boosted[brick] {
                plan.boosted.insert(brick)
                if left > 1 {
                    boosted[brick] = left - 1
                } else {
                    boosted.removeValue(forKey: brick)
                    prioritized.remove(brick)
                }
            }
        }
        resetting.subtract(plan.resetting)
        awaitingClear.subtract(plan.bricks)
        plan.cleared = Array(awaitingClear)
        awaitingClear.removeAll()
        if let nearest = occupied.min(by: { Self.distance($0.key, camera) < Self.distance($1.key, camera) }) {
            plan.bounces = min(nearest.value, 8)
        }
        return plan
    }

    /// Marks the occupied bricks that a change of the light reaches, or all of them. A brick that a region reaches is
    /// prioritized even when every brick changed as well.
    mutating func markChanged(everywhere: Bool = false, regions: [SurfaceCacheRegion3D] = []) {
        guard everywhere || !regions.isEmpty else {
            return
        }
        for brick in occupied.keys {
            let region = regions.contains { Self.reaches($0, brick) }
            guard region || everywhere else {
                continue
            }
            if canArm(brick, region: region) {
                arm(brick, prioritized: region)
            } else if region || deferred[brick] == nil {
                deferred[brick] = region
            }
        }
    }

    /// Whether a change can boost the brick now: a region once ``rearmFrames`` passed since a region last boosted it,
    /// a change of every brick once it was refreshed ``rearmRefreshes`` times since it was last boosted.
    private func canArm(_ brick: Brick, region: Bool) -> Bool {
        if region {
            return regionArmedAt[brick].map { frame - $0 >= Self.rearmFrames } ?? true
        }
        return refreshesSinceArm[brick] == nil
    }

    private mutating func arm(_ brick: Brick, prioritized region: Bool) {
        guard occupied[brick] != nil else {
            return
        }
        boosted[brick] = Self.boostedRefreshes
        refreshesSinceArm[brick] = 0
        if region {
            regionArmedAt[brick] = frame
            prioritized.insert(brick)
        }
    }

    private mutating func forgetBoost(_ brick: Brick) {
        boosted.removeValue(forKey: brick)
        prioritized.remove(brick)
        regionArmedAt.removeValue(forKey: brick)
        refreshesSinceArm.removeValue(forKey: brick)
        deferred.removeValue(forKey: brick)
    }

    mutating func reset() {
        self = Self()
    }

    private static func centre(_ brick: Brick) -> Vector3 {
        let size = SceneDistanceField3D.brickSize(level: brick.level)
        return (Vector3(Float(brick.coordinate.x), Float(brick.coordinate.y), Float(brick.coordinate.z)) + Vector3(0.5, 0.5, 0.5)) * size
    }

    private static func distance(_ brick: Brick, _ camera: Vector3) -> Float {
        (centre(brick) - camera).squaredLength
    }

    /// Whether the region touches the brick: its centre lies within the radius and half the brick's diagonal.
    private static func reaches(_ region: SurfaceCacheRegion3D, _ brick: Brick) -> Bool {
        let reach = region.radius + SceneDistanceField3D.brickSize(level: brick.level) * 0.866
        return (centre(brick) - region.centre).squaredLength <= reach * reach
    }
}
