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

    // The volume is fixed size. Use its linear address for the CPU state too, so checking a
    // cooldown, a tie or a duplicate doesn't hash a brick or allocate a temporary set.
    private struct Slot: Sendable {
        var coordinate = SIMD3<Int>.zero
        var refreshes = -1
        var occupied: Bool { refreshes >= 0 }
        var remaining = 0
        var prioritized = false
        var regionFrame = -SurfaceCache3D.rearmFrames
        var sinceArm = SurfaceCache3D.rearmRefreshes
        var deferred: Bool?
        var chosen = false

        func canBoost(region: Bool, frame: Int) -> Bool {
            region ? frame - regionFrame >= SurfaceCache3D.rearmFrames : sinceArm >= SurfaceCache3D.rearmRefreshes
        }

        mutating func boost(region: Bool, frame: Int) {
            guard canBoost(region: region, frame: frame) else {
                if region || deferred == nil { deferred = region }
                return
            }
            remaining = SurfaceCache3D.boostedRefreshes
            sinceArm = 0
            if region {
                regionFrame = frame
                prioritized = true
            }
        }
    }

    private static let side = SceneDistanceField3D.bricksPerAxis
    private static let volume = side * side * side
    private var slots = Array(repeating: Slot(), count: volume * SceneDistanceField3D.levelCount)
    private var frame = 0
    private var resetting: Set<Brick> = []
    private var awaitingClear: Set<Brick> = []
    private var order: [Int] = []
    private var pending: [Brick] = []
    private var cursor = 0

    var occupiedCount: Int { order.count }

    private static func index(_ brick: Brick) -> Int {
        brick.level * volume + brick.storage.x + side * (brick.storage.y + side * brick.storage.z)
    }

    private func brick(at index: Int) -> Brick {
        let side = Self.side
        let storage = SIMD3(index % side, index / side % side, index / (side * side) % side)
        return Brick(level: index / Self.volume, storage: storage, coordinate: slots[index].coordinate)
    }

    mutating func plan(composed bricks: [SceneDistanceField3D.BrickUpdate], camera: Vector3) -> Plan {
        frame += 1
        for index in order {
            if let region = slots[index].deferred, slots[index].canBoost(region: region, frame: frame) {
                slots[index].deferred = nil
                slots[index].boost(region: region, frame: frame)
            }
        }
        applyComposition(bricks)
        pending.sort { Self.distance($0, camera) < Self.distance($1, camera) }
        var plan = Plan(occupied: order.count)
        plan.bricks = Array(pending.prefix(Self.brickBudget))
        plan.fresh = plan.bricks.count
        pending.removeFirst(plan.fresh)
        for brick in plan.bricks { slots[Self.index(brick)].chosen = true }

        let nearest = selectPriority(camera: camera, plan: &plan)
        var examined = 0
        while plan.bricks.count < Self.brickBudget, examined < order.count {
            cursor = (cursor + 1) % order.count
            examined += 1
            let index = order[cursor]
            if !slots[index].chosen {
                plan.bricks.append(brick(at: index))
            }
        }
        for brick in plan.bricks {
            let index = Self.index(brick)
            slots[index].chosen = false
            if slots[index].occupied { slots[index].refreshes += 1 }
            if slots[index].sinceArm < Self.rearmRefreshes { slots[index].sinceArm += 1 }
            if resetting.remove(brick) != nil {
                plan.resetting.insert(brick)
            } else if slots[index].remaining > 0 {
                plan.boosted.insert(brick)
                slots[index].remaining -= 1
                if slots[index].remaining == 0 { slots[index].prioritized = false }
            }
        }
        awaitingClear.subtract(plan.bricks)
        plan.cleared = Array(awaitingClear)
        awaitingClear.removeAll()
        if let nearest { plan.bounces = min(slots[nearest].refreshes, 8) }
        return plan
    }

    private mutating func applyComposition(_ bricks: [SceneDistanceField3D.BrickUpdate]) {
        guard !bricks.isEmpty else {
            return
        }
        var changed: [SurfaceCacheRegion3D] = []
        var orderIsStale = false
        for update in bricks {
            let brick = Brick(level: update.level, storage: update.storage, coordinate: update.coordinate)
            let index = Self.index(brick)
            let was = slots[index].occupied
            let holdsSurfaces = !update.instances.isEmpty
            guard holdsSurfaces || was else { continue }
            let stayed = was && slots[index].coordinate == brick.coordinate
            if stayed {
                // Both recomposition and removal change the light reaching neighbouring surfaces.
                changed.append(SurfaceCacheRegion3D(centre: Self.centre(brick), radius: Self.changeReach))
            }
            pending.removeAll { $0 == brick }
            if !stayed || !holdsSurfaces {
                slots[index] = Slot()
                resetting.remove(brick)
                awaitingClear.remove(brick)
                if was != holdsSurfaces { orderIsStale = true }
                if holdsSurfaces {
                    slots[index].coordinate = brick.coordinate
                    slots[index].refreshes = 0
                    resetting.insert(brick)
                    awaitingClear.insert(brick)
                } else if !stayed {
                    // A wrap into empty space clears the old light immediately, with no refresh.
                    awaitingClear.insert(brick)
                    continue
                }
            }
            pending.append(brick)
        }
        if orderIsStale {
            order.removeAll(keepingCapacity: true)
            for index in slots.indices where slots[index].occupied { order.append(index) }
        }
        markChanged(regions: changed)
    }

    /// Keep only the nearest share. Traversing storage order and inserting after equal distances
    /// makes ties deterministic. The nearest occupied slot also supplies the bounce diagnostic.
    private mutating func selectPriority(camera: Vector3, plan: inout Plan) -> Int? {
        let share = min(Self.boostedBudget, Self.brickBudget - plan.bricks.count)
        var best: [(distance: Float, index: Int)] = []
        best.reserveCapacity(share)
        var nearest: Int?
        var minimum = Float.infinity
        for index in order {
            let distance = Self.distance(brick(at: index), camera)
            if distance < minimum {
                minimum = distance
                nearest = index
            }
            guard share > 0, slots[index].prioritized, !slots[index].chosen else { continue }
            if best.count == share {
                if distance >= best[share - 1].distance { continue }
                best.removeLast()
            }
            var lower = 0
            var upper = best.count
            while lower < upper {
                let mid = (lower + upper) / 2
                if distance < best[mid].distance { upper = mid } else { lower = mid + 1 }
            }
            best.insert((distance, index), at: lower)
        }
        for candidate in best {
            plan.bricks.append(brick(at: candidate.index))
            slots[candidate.index].chosen = true
        }
        return nearest
    }

    /// A local change takes priority even when every brick changed as well.
    mutating func markChanged(everywhere: Bool = false, regions: [SurfaceCacheRegion3D] = []) {
        guard everywhere || !regions.isEmpty else {
            return
        }
        for index in order {
            let brick = brick(at: index)
            let centre = Self.centre(brick)
            let padding = SceneDistanceField3D.brickSize(level: brick.level) * 0.866
            let region = regions.contains {
                let reach = $0.radius + padding
                return (centre - $0.centre).squaredLength <= reach * reach
            }
            if region || everywhere {
                slots[index].boost(region: region, frame: frame)
            }
        }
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
}
