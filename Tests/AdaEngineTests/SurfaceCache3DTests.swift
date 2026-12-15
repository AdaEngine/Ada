@_spi(Internal) @testable import AdaApp
import AdaEngine
@_spi(Internal) @testable import AdaRender
import Foundation
import Testing

@testable import AdaCorePipelines
@testable import AdaECS

/// Specification 013, data-model.md `SurfaceCache` and `Lights`.
@Suite("Surface cache scheduling and lights")
struct SurfaceCache3DTests {
    private static let camera = Vector3.zero

    private func brick(level: Int = 0, _ x: Int, _ y: Int = 0, _ z: Int = 0, occupied: Bool = true) -> SceneDistanceField3D.BrickUpdate {
        SceneDistanceField3D.BrickUpdate(
            level: level, coordinate: [x, y, z], storage: [x & 15, y & 15, z & 15], instances: occupied ? [0] : []
        )
    }

    private func sun(_ intensity: Float = 1, direction: Vector3 = [0, 1, 0]) -> ExtractedDirectionalLight3D {
        ExtractedDirectionalLight3D(directionToLight: direction, radiance: .one, intensity: intensity)
    }

    private func local(_ id: Entity.ID, at position: Vector3, range: Float = 10, intensity: Float = 1, kind: ExtractedLocalLight3D.Kind = .point) -> ExtractedLocalLight3D {
        ExtractedLocalLight3D(entity: id, kind: kind, position: position, range: range)
            .with(intensity: intensity)
    }

    // MARK: Budgets

    @Test
    func bricksPerFrameNeverExceedTheBudget() {
        var cache = SurfaceCache3D()
        let bricks = (0..<400).map { brick($0 % 16, $0 / 16 % 16, $0 / 256, occupied: true) }
        var plan = cache.plan(composed: bricks, camera: Self.camera)
        #expect(plan.bricks.count == SurfaceCache3D.brickBudget)
        #expect(plan.fresh == SurfaceCache3D.brickBudget)
        for _ in 0..<10 {
            plan = cache.plan(composed: [], camera: Self.camera)
            #expect(plan.bricks.count <= SurfaceCache3D.brickBudget)
        }
    }

    @Test
    func composedBricksAreRefreshedNearestFirst() {
        var cache = SurfaceCache3D()
        let far = brick(40, 0, 0)
        let near = brick(1, 0, 0)
        let middle = brick(10, 0, 0)
        let plan = cache.plan(composed: [far, near, middle], camera: Self.camera)
        #expect(plan.bricks.prefix(3).map(\.coordinate.x) == [1, 10, 40])
        #expect(plan.fresh == 3)
    }

    @Test
    func leftoverBudgetCyclesThroughEveryOccupiedBrick() {
        var cache = SurfaceCache3D()
        let count = SurfaceCache3D.brickBudget * 2 + 40
        let bricks = (0..<count).map { brick($0 % 16, $0 / 16 % 16, $0 / 256) }
        var seen = Set<SurfaceCache3D.Brick>()
        // The first frames drain the fresh bricks, the next ones go round robin over everything.
        for _ in 0..<8 {
            seen.formUnion(cache.plan(composed: seen.isEmpty ? bricks : [], camera: Self.camera).bricks)
        }
        #expect(seen.count == count)
    }

    @Test
    func emptyBricksAreNotKeptAndAreClearedOnce() {
        var cache = SurfaceCache3D()
        _ = cache.plan(composed: [brick(0, 0, 0)], camera: Self.camera)
        #expect(cache.occupiedCount == 1)
        let released = cache.plan(composed: [brick(0, 0, 0, occupied: false)], camera: Self.camera)
        #expect(cache.occupiedCount == 0)
        #expect(released.bricks.count == 1, "The old light of a brick that lost its surfaces is cleared by one more refresh.")
        #expect(cache.plan(composed: [], camera: Self.camera).bricks.isEmpty)
        // A brick that was never occupied costs nothing.
        #expect(cache.plan(composed: [brick(5, 5, 5, occupied: false)], camera: Self.camera).bricks.isEmpty)
    }

    @Test
    func reassignedBricksMoveToTheirNewPlaceAndStartEmpty() {
        var cache = SurfaceCache3D()
        let first = cache.plan(composed: [brick(1, 0, 0)], camera: Self.camera)
        #expect(first.resetting.count == 1, "A newly occupied brick does not keep what its storage held before.")
        #expect(cache.plan(composed: [], camera: Self.camera).resetting.isEmpty)
        // The volume wrapped: the same storage brick now holds the world brick 16 bricks further.
        let moved = SceneDistanceField3D.BrickUpdate(level: 0, coordinate: [17, 0, 0], storage: [1, 0, 0], instances: [0])
        let refresh = cache.plan(composed: [moved], camera: Self.camera)
        #expect(refresh.bricks.map(\.coordinate) == [[17, 0, 0]])
        #expect(refresh.resetting.map(\.coordinate) == [[17, 0, 0]], "The light of the old place must not carry over.")
        // Round robin keeps the new place.
        for _ in 0..<3 {
            let plan = cache.plan(composed: [], camera: Self.camera)
            #expect(plan.bricks.map(\.coordinate) == [[17, 0, 0]])
            #expect(plan.resetting.isEmpty)
        }
    }

    @Test
    func bouncesCountTheRefreshesOfTheNearestBrick() {
        var cache = SurfaceCache3D()
        let near = brick(0, 0, 0)
        let far = brick(9, 0, 0)
        #expect(cache.plan(composed: [near, far], camera: Self.camera).bounces == 1)
        #expect(cache.plan(composed: [], camera: Self.camera).bounces == 2)
        // A brick that moves starts over.
        let moved = SceneDistanceField3D.BrickUpdate(level: 0, coordinate: [16, 0, 0], storage: [0, 0, 0], instances: [0])
        #expect(cache.plan(composed: [moved], camera: [160, 0, 0]).bounces == 1)
        for _ in 0..<20 {
            _ = cache.plan(composed: [], camera: Self.camera)
        }
        #expect(cache.plan(composed: [], camera: Self.camera).bounces == 8, "Shown up to eight.")
    }

    @Test
    func resetForgetsEveryBrick() {
        var cache = SurfaceCache3D()
        _ = cache.plan(composed: [brick(0, 0, 0)], camera: Self.camera)
        cache.reset()
        #expect(cache.occupiedCount == 0)
        let plan = cache.plan(composed: [], camera: Self.camera)
        #expect(plan.bricks.isEmpty)
    }

    @Test
    func cacheVolumesStayWithinTheMemoryContract() {
        // data-model.md: 128 MiB for the volumes and the refresh results, so that the view fits 256 MiB.
        #expect(SurfaceCache3D.bytesPerView <= 128 * 1024 * 1024 + SurfaceCache3D.resultsBytes)
        #expect(SurfaceCache3D.bytesPerView > 0)
    }

    @Test
    func viewMemoryCountsEachVolumeOnce() {
        // The albedo and emission volumes belong to the cache; the distance volumes hold only the two distances.
        let voxels = SceneDistanceField3D.levelCount * SceneDistanceField3D.resolution * SceneDistanceField3D.resolution
            * SceneDistanceField3D.resolution
        #expect(SceneDistanceFieldResources3D.bytesPerView == voxels * 2 * MemoryLayout<Float>.stride)
        #expect(SurfaceCache3D.bytesPerView == voxels * (4 + 4 + 8) + SurfaceCache3D.resultsBytes)
    }

    @Test @MainActor
    func emptyLightOnlyChannelUsesPlaceholderStorage() {
        let world = World()
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: world))
        }
        var resources = SceneDistanceFieldResources3D()
        let view = world.spawn().id
        let empty = resources.volumes(view: view)
        #expect(empty.levels.allSatisfy { $0.width == SceneDistanceField3D.resolution })
        #expect(empty.lightOnly.allSatisfy { $0.width == 1 })
    }

    // MARK: Lights

    @Test
    func directionalLightsAreLimitedAndTheRestIsReported() {
        let lights = (0..<6).map { sun(Float($0) + 1, direction: [0, 1, Float($0) * 0.1]) }
        let selected = SurfaceCacheLights3D(directional: lights, local: [], camera: Self.camera)
        #expect(selected.directional == SurfaceCacheLightUniform.maximumDirectional)
        #expect(selected.leftOut.directional == 2)
        #expect(selected.leftOut.reasons == [.overBudget])
        // The primary light stays first.
        #expect(selected.uniform.directionalRadiance[0].x == 1)
        #expect(selected.uniform.counts.x == 4)
    }

    @Test
    func lightsWithoutLightAreReportedAsDisabled() {
        let selected = SurfaceCacheLights3D(directional: [sun(0), sun(1)], local: [], camera: Self.camera)
        #expect(selected.directional == 1)
        #expect(selected.leftOut.directional == 1)
        #expect(selected.leftOut.reasons == [.disabled])
    }

    @Test
    func localLightsAreChosenByDistanceAndOthersAreReported() {
        let world = World()
        let ids = (0..<12).map { _ in world.spawn().id }
        // Light i sits i metres from the camera; the eight nearest are kept.
        let lights = ids.enumerated().reversed().map { index, id in local(id, at: [Float(index), 0, 0]) }
        let selected = SurfaceCacheLights3D(directional: [], local: lights, camera: Self.camera)
        #expect(selected.local == SurfaceCacheLightUniform.maximumLocal)
        #expect(selected.leftOut.local == 4)
        #expect(selected.leftOut.reasons == [.overBudget])
        let kept = (0..<selected.local).map { selected.uniform.positions[$0].x }
        #expect(kept == (0..<8).map { Float($0) })
    }

    @Test
    func lightsBeyondTheCachedRangesAreOutOfRange() {
        let world = World()
        let far = SurfaceCacheLights3D.reach + 100
        let selected = SurfaceCacheLights3D(
            directional: [],
            local: [local(world.spawn().id, at: [far, 0, 0], range: 10), local(world.spawn().id, at: [far, 0, 0], range: 500)],
            camera: Self.camera
        )
        #expect(selected.local == 1, "A light whose range reaches the cached volume still counts.")
        #expect(selected.leftOut.local == 1)
        #expect(selected.leftOut.reasons == [.outOfRange])
    }

    @Test
    func spotLightsKeepTheirConeAndPointLightsMarkNone() {
        let world = World()
        let selected = SurfaceCacheLights3D(
            directional: [],
            local: [
                local(world.spawn().id, at: [1, 0, 0]),
                local(world.spawn().id, at: [2, 0, 0], kind: .spot)
            ],
            camera: Self.camera
        )
        #expect(selected.uniform.spotDirections[0].w == -1)
        #expect(selected.uniform.spotDirections[1].w > 0 && selected.uniform.spotDirections[1].w < 1)
        #expect(selected.uniform.spotInner[1].x > selected.uniform.spotDirections[1].w)
    }

    @Test
    func unusableLocalLightsAreDisabled() {
        let world = World()
        let selected = SurfaceCacheLights3D(
            directional: [], local: [local(world.spawn().id, at: .zero, intensity: 0), local(world.spawn().id, at: .zero, range: 0)], camera: Self.camera
        )
        #expect(selected.local == 0)
        #expect(selected.leftOut.local == 2)
        #expect(selected.leftOut.reasons == [.disabled])
    }

    @Test
    func packedLightsAreADeterministicFixedSizeArray() {
        let first = SurfaceCacheLights3D(directional: [sun()], local: [], camera: Self.camera)
        let second = SurfaceCacheLights3D(directional: [sun()], local: [], camera: Self.camera)
        #expect(first.uniform == second.uniform)
        let empty = SurfaceCacheLights3D(directional: [], local: [], camera: Self.camera)
        #expect(first.uniform.packed.count == empty.uniform.packed.count)
        #expect(first.uniform != empty.uniform)
    }
}

extension SurfaceCache3DTests {
    // MARK: Changes (FR-207)

    /// Every brick of a 16 x 16 x 2 block, with the pending refreshes of their composition done.
    private func settledCache(count: Int = 512) -> SurfaceCache3D {
        var cache = SurfaceCache3D()
        let bricks = (0..<count).map { brick($0 % 16, $0 / 16 % 16, $0 / 256) }
        _ = cache.plan(composed: bricks, camera: Self.camera)
        for _ in 0..<(count / SurfaceCache3D.brickBudget) {
            _ = cache.plan(composed: [], camera: Self.camera)
        }
        return cache
    }

    private func centre(_ x: Int, _ y: Int, _ z: Int) -> Vector3 {
        (Vector3(Float(x), Float(y), Float(z)) + Vector3(0.5, 0.5, 0.5)) * SceneDistanceField3D.brickSize(level: 0)
    }

    @Test("The nearest priority prefix is stable across equal-distance bricks, even with a small share")
    func stablePriorityPrefix() {
        var cache = settledCache(count: 4096)
        let camera: Vector3 = [6.4, 6.4, 6.4]
        cache.markChanged(regions: [.init(centre: camera, radius: 32)])
        let fresh = (0..<84).map { brick($0 % 16, $0 / 16, 0) }
        let plan = cache.plan(composed: fresh, camera: camera)
        let candidates = (84..<4096).map { index in
            let point = centre(index % 16, index / 16 % 16, index / 256)
            return (distance: (point - camera).squaredLength, index: index)
        }
        let nearest = candidates.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
        let selected = plan.bricks.dropFirst(fresh.count).map { $0.storage.x + 16 * ($0.storage.y + 16 * $0.storage.z) }
        #expect(plan.fresh == fresh.count)
        #expect(selected == nearest.prefix(SurfaceCache3D.brickBudget - fresh.count).map(\.index))
        #expect(Set(plan.bricks).count == plan.bricks.count)
    }

    @Test("Moving emitters in a populated view stay within the scheduler CPU budget",
          .enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_PERF"] == "1"))
    func populatedCacheSchedulingCost() {
        #if !DEBUG
        var cache = settledCache(count: 4096)
        let upper = (0..<2800).map { brick(level: 1, $0 % 16, $0 / 16 % 16, $0 / 256) }
        _ = cache.plan(composed: upper, camera: .zero)
        for _ in 0..<32 { _ = cache.plan(composed: [], camera: .zero) }
        var samples = [Duration]()
        for frame in 0..<100 {
            let moving = (0..<84).map { index in
                brick(4 + index % 4 + frame % 2, 4 + index / 4 % 7, 4 + index / 28)
            }
            let start = ContinuousClock.now
            let plan = cache.plan(composed: moving, camera: [Float(frame) * 0.02, 1, 0])
            samples.append(start.duration(to: .now))
            #expect(plan.fresh == moving.count)
        }
        #expect(samples.sorted()[50] < .milliseconds(2))
        #endif
    }

    @Test("A changed region is refreshed before the round robin, with the faster weight, for a few refreshes")
    func changedRegionIsRefreshedFirst() {
        var cache = settledCache()
        let target = SIMD3<Int>(5, 9, 1)
        cache.markChanged(regions: [SurfaceCacheRegion3D(centre: centre(5, 9, 1), radius: 0.1)])
        var boosted = 0
        for frame in 0..<8 {
            let plan = cache.plan(composed: [], camera: Self.camera)
            let picked = plan.bricks.first { $0.coordinate == target }
            if frame == 0 {
                #expect(picked != nil, "The changed brick is refreshed in the next frame.")
            }
            if let picked, plan.boosted.contains(picked) {
                boosted += 1
            }
            #expect(plan.boosted.allSatisfy { $0.coordinate == target })
        }
        #expect(boosted == SurfaceCache3D.boostedRefreshes)
    }

    @Test("A change everywhere boosts every brick the same few times, whether it is picked first or by the round robin")
    func changeEverywhereBoostsEveryBrick() {
        var cache = settledCache()
        cache.markChanged(everywhere: true)
        var boosts: [SurfaceCache3D.Brick: Int] = [:]
        for _ in 0..<40 {
            let plan = cache.plan(composed: [], camera: Self.camera)
            #expect(plan.bricks.count == SurfaceCache3D.brickBudget)
            for brick in plan.boosted {
                boosts[brick, default: 0] += 1
            }
        }
        #expect(boosts.count == 512)
        #expect(boosts.values.allSatisfy { $0 == SurfaceCache3D.boostedRefreshes })
    }

    @Test("A light that keeps changing boosts a brick at most every few frames, and a change in between boosts it later")
    func continuousChangesRearmAtMostEveryFewFrames() {
        var cache = settledCache()
        let target = SIMD3<Int>(5, 9, 1)
        let region = SurfaceCacheRegion3D(centre: centre(5, 9, 1), radius: 0.1)
        let frames = 64
        var boosted = 0
        for _ in 0..<frames {
            cache.markChanged(regions: [region])
            let plan = cache.plan(composed: [], camera: Self.camera)
            if plan.boosted.contains(where: { $0.coordinate == target }) {
                boosted += 1
            }
        }
        let windows = frames / SurfaceCache3D.rearmFrames
        #expect(boosted <= SurfaceCache3D.boostedRefreshes * (windows + 1), "boosted \(boosted)")
        #expect(boosted >= SurfaceCache3D.boostedRefreshes * (windows - 1), "A light that keeps moving still boosts its region: \(boosted)")
    }

    @Test("A change during the pause after a boost is kept and boosts the brick once the pause ends")
    func changeDuringThePauseBoostsLater() {
        var cache = settledCache()
        let target = SIMD3<Int>(5, 9, 1)
        let region = SurfaceCacheRegion3D(centre: centre(5, 9, 1), radius: 0.1)
        cache.markChanged(regions: [region])
        var boostedAt: [Int] = []
        for frame in 0..<(3 * SurfaceCache3D.rearmFrames) {
            if frame == 1 {
                cache.markChanged(regions: [region])
            }
            let plan = cache.plan(composed: [], camera: Self.camera)
            if plan.boosted.contains(where: { $0.coordinate == target }) {
                boostedAt.append(frame)
            }
        }
        #expect(boostedAt.count == 2 * SurfaceCache3D.boostedRefreshes, "\(boostedAt)")
        #expect(Array(boostedAt.prefix(SurfaceCache3D.boostedRefreshes)) == Array(0..<SurfaceCache3D.boostedRefreshes), "\(boostedAt)")
        #expect(boostedAt.dropFirst(SurfaceCache3D.boostedRefreshes).allSatisfy { $0 >= SurfaceCache3D.rearmFrames - 1 }, "\(boostedAt)")
    }

    @Test("A light that changes everywhere every frame, as a turning sun, keeps the round robin at its full pace")
    func turningSunKeepsTheRoundRobinGoing() {
        var cache = settledCache()
        var refreshed = Set<SIMD3<Int>>()
        for _ in 0..<(512 / SurfaceCache3D.brickBudget) {
            cache.markChanged(everywhere: true)
            let plan = cache.plan(composed: [], camera: Self.camera)
            refreshed.formUnion(plan.bricks.map(\.coordinate))
        }
        #expect(refreshed.count == 512)
    }

    @Test("A local light that changes while the sun turns is still refreshed before the others, with the faster weight")
    func localChangeStaysFirstWhileTheSunTurns() {
        var cache = settledCache(count: 2_048)
        let target = SIMD3<Int>(5, 9, 1)
        let region = SurfaceCacheRegion3D(centre: centre(5, 9, 1), radius: 0.1)
        // The sun has been turning for a while: every brick was boosted by it.
        for _ in 0..<20 {
            cache.markChanged(everywhere: true)
            _ = cache.plan(composed: [], camera: Self.camera)
        }
        cache.markChanged(everywhere: true, regions: [region])
        var boostedAt: [Int] = []
        for frame in 0..<8 {
            let plan = cache.plan(composed: [], camera: Self.camera)
            if plan.boosted.contains(where: { $0.coordinate == target }) {
                boostedAt.append(frame)
            }
            cache.markChanged(everywhere: true)
        }
        #expect(boostedAt == Array(0..<SurfaceCache3D.boostedRefreshes), "\(boostedAt)")
    }

    @Test("A sun that keeps turning boosts only a few of the refreshes of each brick, however many bricks there are")
    func turningSunBoostsAFewRefreshesOfEach() {
        let count = 2_048
        var cache = settledCache(count: count)
        var refreshes = 0
        var boosted = 0
        // Long enough for every brick to be refreshed 32 times.
        for _ in 0..<(count / SurfaceCache3D.brickBudget * 32) {
            cache.markChanged(everywhere: true)
            let plan = cache.plan(composed: [], camera: Self.camera)
            refreshes += plan.bricks.count
            boosted += plan.boosted.count
        }
        let share = Float(boosted) / Float(refreshes)
        let expected = Float(SurfaceCache3D.boostedRefreshes) / Float(SurfaceCache3D.rearmRefreshes)
        #expect(share <= expected * 1.1 && share >= expected * 0.9, "boosted \(share) of the refreshes")
    }

    @Test("A brick composed again in its place boosts the bricks its light reached")
    func recomposedBrickBoostsItsSurroundings() {
        var cache = settledCache()
        var boosted = Set<SIMD3<Int>>()
        var plan = cache.plan(composed: [brick(5, 5, 0)], camera: Self.camera)
        boosted.formUnion(plan.boosted.map(\.coordinate))
        for _ in 0..<8 {
            plan = cache.plan(composed: [], camera: Self.camera)
            boosted.formUnion(plan.boosted.map(\.coordinate))
        }
        #expect(boosted.contains([7, 5, 0]), "A brick 1.6 m away is within reach.")
        #expect(!boosted.contains([15, 15, 1]), "A brick 11 m away is not.")
    }

    @Test("A light that moves changes its range where it was and where it is; reordered lights change nothing")
    func lightChangesNameTheirRegions() {
        let world = World()
        let first = world.spawn().id, second = world.spawn().id
        func lights(_ position: Vector3, sun intensity: Float = 1, camera: Vector3 = .zero) -> SurfaceCacheLightUniform {
            SurfaceCacheLights3D(
                directional: [sun(intensity)],
                local: [local(first, at: position, range: 5), local(second, at: [9, 0, 0], range: 3)],
                camera: camera
            ).uniform
        }
        let before = lights([1, 0, 0])
        let moved = lights([2, 0, 0]).changes(since: before)
        #expect(!moved.everywhere)
        #expect(Set(moved.regions.map(\.centre.x)) == [1, 2])
        #expect(moved.regions.allSatisfy { $0.radius == 5 })
        // The camera next to the second light puts it first; nothing changed.
        let reordered = lights([1, 0, 0], camera: [9, 0, 0]).changes(since: before)
        #expect(!reordered.everywhere && reordered.regions.isEmpty)
        #expect(lights([1, 0, 0], sun: 2).changes(since: before).everywhere)
        // A local light that moves while the sun changes still names its regions.
        let both = lights([2, 0, 0], sun: 2).changes(since: before)
        #expect(both.everywhere && Set(both.regions.map(\.centre.x)) == [1, 2])
    }

    // MARK: Reassigned bricks

    @Test("Bricks that took a new place beyond the frame's budget are cleared at once, and only once")
    func reassignedBricksBeyondTheBudgetAreCleared() {
        var cache = SurfaceCache3D()
        let count = SurfaceCache3D.brickBudget + 40
        let first = cache.plan(composed: (0..<count).map { brick($0 % 16, $0 / 16 % 16, $0 / 256) }, camera: Self.camera)
        #expect(first.bricks.count == SurfaceCache3D.brickBudget)
        #expect(first.cleared.count == 40)
        #expect(Set(first.cleared).isDisjoint(with: first.bricks))
        let second = cache.plan(composed: [], camera: Self.camera)
        #expect(second.cleared.isEmpty)
        #expect(Set(first.cleared).isSubset(of: second.resetting), "A cleared brick still starts empty when it is refreshed.")
    }

    @Test("A brick that wraps to a place without surfaces loses the light of its old place at once")
    func bricksThatWrapToAnEmptyPlaceAreCleared() {
        var cache = SurfaceCache3D()
        // More bricks are waiting than one frame refreshes, as when the cached range moves.
        let count = SurfaceCache3D.brickBudget + 40
        _ = cache.plan(composed: (0..<count).map { brick($0 % 16, $0 / 16 % 16, $0 / 256) }, camera: Self.camera)
        _ = cache.plan(composed: [], camera: Self.camera)
        // The last brick wraps far away, behind every other brick waiting for its refresh.
        let pending = (0..<(count - 1)).map { brick($0 % 16, $0 / 16 % 16, $0 / 256) }
        let wrapped = SceneDistanceField3D.BrickUpdate(level: 0, coordinate: [7, 10, 16], storage: [7, 10, 0], instances: [])
        let plan = cache.plan(composed: pending + [wrapped], camera: Self.camera)
        let storage = SIMD3<Int>(7, 10, 0)
        #expect(plan.cleared.contains { $0.storage == storage } || plan.bricks.contains { $0.storage == storage },
                "The old light is cleared in the frame the brick wrapped.")
        #expect(cache.occupiedCount == count - 1)
    }
}

private extension ExtractedLocalLight3D {
    func with(intensity: Float) -> Self {
        var copy = self
        copy.intensity = intensity
        return copy
    }
}
