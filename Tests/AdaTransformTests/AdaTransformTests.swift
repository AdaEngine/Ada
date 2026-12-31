import Testing
#if DEBUG
import Synchronization
#endif
@testable import AdaApp
@testable import AdaECS
@testable import AdaTransform
import Math

@Suite("AdaTransform Tests")
@MainActor
struct AdaTransformTests {
    let world: AppWorlds

    init() async throws {
        self.world = AppWorlds(main: World())
            .addPlugin(MainSchedulerPlugin())
            .addPlugin(TransformPlugin())

        try await self.world.build()
    }

    #if DEBUG
    @Test("An animated forest publishes changed globals through query columns")
    func animatedForestBatchesGlobalWrites() async throws {
        let scene = world.main
        var roots: [Entity] = []
        var leaves: [Entity] = []
        var animated = Set<Entity.ID>()
        for i in 0..<24 {
            let root = scene.spawn { Transform(position: [Float(i), 0, 0]) }
            roots.append(root)
            animated.insert(root.id)
            var previous = root
            for _ in 0..<15 {
                let child = scene.spawn { Transform(position: [0, 1, 0]) }
                previous.addChild(child)
                previous = child
                animated.insert(child.id)
            }
            leaves.append(previous)
        }
        let stationary = scene.spawn { Transform(position: [101, 0, 0]) }
        let untouched = scene.spawn { Transform(position: [0, 0, 2]) }
        stationary.addChild(untouched)
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        // The first update installs the required transforms. Advance past the initial added tick.
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        let journal = scene.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        for i in roots.indices {
            roots[i].components[Transform.self]?.position = [Float(i + 1), 1, 0]
            // Leave most children clean so they must inherit the parent's change.
            for child in roots[i].children {
                var current: Entity? = child
                for _ in 0..<7 {
                    current?.components[Transform.self]?.position = [0, 1, 1]
                    current = current?.children.first
                }
            }
        }
        final class Counter: Sendable { let value = Atomic<Int>(0) }
        let lookups = Counter()
        let staged = Counter()
        await ChildTransformSystem.stagedEntryObserver.withValue({ count in
            staged.value.store(count, ordering: .relaxed)
        }) {
            await ChildTransformSystem.scalarWriteObserver.withValue({
                _ = lookups.value.wrappingAdd(1, ordering: .relaxed)
            }) {
                await scene.runScheduler(.postUpdate)
            }
        }
        let retained = staged.value.load(ordering: .relaxed)
        #expect(retained < 128, "Dense updates copied the full set of changed relationships before traversal")
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(Set(changes.map(\.entity)) == animated)
        #expect(changes.count == animated.count)
        for i in roots.indices {
            #expect(leaves[i].components[GlobalTransform.self]?.matrix.origin == Vector3(Float(i + 1), 16, 7))
        }
        #expect(untouched.components[GlobalTransform.self]?.matrix.origin == Vector3(101, 0, 2))
        #expect(lookups.value.load(ordering: .relaxed) == 0, "One scalar global write per bone in a dense hierarchy")
    }
    #endif

    @Test("Dense transforms handle reparenting and retry a sparse traversal across a gap")
    func denseReparentingAndFallback() async throws {
        let scene = world.main
        let first = scene.spawn { Transform(position: [3, 0, 0]) }
        let second = scene.spawn { Transform(position: [8, 0, 0]) }
        let children = (0..<160).map { _ in
            let child = scene.spawn { Transform() }
            first.addChild(child)
            return child
        }
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        first.removeChild(children[0])
        second.addChild(children[0])
        for child in children { child.components[Transform.self]?.position = [0, 2, 0] }
        await scene.runScheduler(.postUpdate)
        #expect(children[0].components[GlobalTransform.self]?.matrix.origin == Vector3(8, 2, 0))
        #expect(children[159].components[GlobalTransform.self]?.matrix.origin == Vector3(3, 2, 0))

        scene.clearTrackers()
        let gap = scene.spawn()
        let leaf = scene.spawn { Transform(position: [0, 0, 9]) }
        first.addChild(gap)
        gap.addChild(leaf)
        let journal = scene.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        for child in children { child.components[Transform.self]?.position = [0, 4, 0] }
        await scene.runScheduler(.postUpdate)
        #expect(leaf.components[GlobalTransform.self]?.matrix.origin == Vector3(0, 0, 9))
        #expect(children[0].components[GlobalTransform.self]?.matrix.origin == Vector3(8, 4, 0))
        #expect(children[159].components[GlobalTransform.self]?.matrix.origin == Vector3(3, 4, 0))
        let writes = try #require(journal.read(after: cursor).changes)
        let childIDs = Set(children.map(\.id))
        let updates = writes.filter { childIDs.contains($0.entity) }
        #expect(updates.count == childIDs.count)
        #expect(Set(updates.map(\.entity)) == childIDs)
    }

    @Test("Global transform test")
    func globalTransformTest() async throws {
        let entity = world.main.spawn {
            Transform()
        }
        await world.main.runScheduler(.postUpdate)

        let globalTransform = try #require(entity.components[GlobalTransform.self])
        #expect(globalTransform.matrix == Transform3D.identity)
    }

    @Test("Parent-child transform propagation test")
    func parentChildTransformPropagationTest() async throws {
        let parent = world.main.spawn {
            Transform(position: Vector3(x: 10, y: 20, z: 30))
        }
        let child = world.main.spawn {
            Transform(position: Vector3(x: 5, y: 0, z: 0))
        }
        parent.addChild(child)
        await world.main.runScheduler(.postUpdate)

        let childGlobalTransform = try #require(child.components[GlobalTransform.self])
        let expectedChildGlobalPosition = Vector3(x: 15, y: 20, z: 30)  // parent position + child local position

        #expect(childGlobalTransform.getTransform().position == expectedChildGlobalPosition)

        // Test moving parent
        parent.components[Transform.self]?.position = Vector3(x: 100, y: 200, z: 300)
        await world.main.runScheduler(.postUpdate)

        let updatedChildGlobalTransform = try #require(child.components[GlobalTransform.self])
        let expectedUpdatedChildGlobalPosition = Vector3(x: 105, y: 200, z: 300)  // new parent position + child local position

        #expect(updatedChildGlobalTransform.getTransform().position == expectedUpdatedChildGlobalPosition)
    }

    @Test("Child transform propagation with unchanged parent")
    func childTransformPropagationWithUnchangedParent() async throws {
        let parent = world.main.spawn {
            Transform(position: Vector3(x: 10, y: 20, z: 30))
        }
        let child = world.main.spawn {
            Transform(position: Vector3(x: 5, y: 0, z: 0))
        }
        parent.addChild(child)
        await world.main.runScheduler(.postUpdate)
        world.main.clearTrackers()

        child.components[Transform.self]?.position = Vector3(x: 7, y: 8, z: 9)
        await world.main.runScheduler(.postUpdate)

        let globalTransform = try #require(child.components[GlobalTransform.self])
        #expect(globalTransform.getTransform().position == Vector3(x: 17, y: 28, z: 39))
    }

    @Test("Simultaneous ancestor and descendant edits preserve scaled hierarchy matrices")
    func simultaneousHierarchyEdits() async throws {
        var chain: [Entity] = []
        for index in 0..<12 {
            let entity = world.main.spawn { Transform(position: [Float(index), 1, 0]) }
            chain.last?.addChild(entity)
            chain.append(entity)
        }
        await world.main.runScheduler(.postUpdate)
        world.main.clearTrackers()
        for (index, entity) in chain.enumerated() {
            entity.components[Transform.self] = Transform(
                scale: index == 0 ? [-1, 2, 1] : .one,
                position: [Float(index + 1), 2, -1]
            )
        }
        await world.main.runScheduler(.postUpdate)
        var expected = Transform3D.identity
        for entity in chain {
            expected = expected * (try #require(entity.components[Transform.self])).matrix
            #expect(entity.components[GlobalTransform.self]?.matrix == expected)
        }
        // Only the leaf changes on the following tick; ancestors stay clean.
        world.main.clearTrackers()
        let leaf = try #require(chain.last)
        leaf.components[Transform.self]?.position = [40, 3, -2]
        await world.main.runScheduler(.postUpdate)
        let parent = try #require(chain.dropLast().last?.components[GlobalTransform.self])
        #expect(leaf.components[GlobalTransform.self]?.matrix == parent.matrix * (try #require(leaf.components[Transform.self])).matrix)
    }

    @Test("Transformless gaps do not suppress a dirty descendant")
    func transformlessGap() async throws {
        let root = world.main.spawn { Transform(position: [10, 0, 0]) }
        let gap = world.main.spawn()
        let leaf = world.main.spawn { Transform(position: [3, 0, 0]) }
        root.addChild(gap); gap.addChild(leaf)
        await world.main.runScheduler(.postUpdate)
        world.main.clearTrackers()
        root.components[Transform.self]?.position = [20, 0, 0]
        leaf.components[Transform.self]?.position = [7, 0, 0]
        await world.main.runScheduler(.postUpdate)
        #expect(leaf.components[GlobalTransform.self]?.getTransform().position == Vector3(7, 0, 0))
    }

    @Test("An animated branch publishes exactly one world transform per node")
    func animatedBranchPublishesOnlyFinalTransforms() async throws {
        var chain: [Entity] = []
        for _ in 0 ..< 27 {
            let bone = world.main.spawn { Transform(position: [1, 0, 0]) }
            chain.last?.addChild(bone)
            chain.append(bone)
        }
        await world.main.runScheduler(.postUpdate)
        world.main.clearTrackers()
        let journal = world.main.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        for bone in chain {
            bone.components[Transform.self]?.position = [1, 1, 0]
        }
        await world.main.runScheduler(.postUpdate)
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(changes.count == chain.count, "Publish only final bone matrices")
        #expect(Set(changes.map(\.entity)) == Set(chain.map(\.id)))
        #expect(chain.last?.components[GlobalTransform.self]?.matrix.origin == Vector3(27, 27, 0))
    }

    @Test("Standalone transform scheduling still initializes a related entity")
    func standaloneTransformScheduler() async throws {
        let local = AppWorlds(main: World()).addPlugin(MainSchedulerPlugin())
        try await local.build()
        local.addSystem(TransformSystem.self, on: .postUpdate)
        let parent = local.main.spawn { Transform(position: [8, 0, 0]) }
        let child = local.main.spawn { Transform(position: [0, 3, 0]) }
        parent.addChild(child)
        await local.main.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(0, 3, 0))
    }

    @Test("Switching an animated branch to a different root updates attachments and leaves isolated nodes independent")
    func reparentedBranchAndStandaloneNode() async throws {
        let first = world.main.spawn { Transform(position: [5, 0, 0]) }
        let second = world.main.spawn { Transform(position: [9, 0, 0]) }
        let bone = world.main.spawn { Transform(position: [0, 3, 0]) }
        let socket = world.main.spawn { Transform(position: [0, 0, 2]) }
        let isolated = world.main.spawn { Transform(position: [2, 0, 0]) }
        first.addChild(bone)
        bone.addChild(socket)
        await world.main.runScheduler(.postUpdate)
        #expect(socket.components[GlobalTransform.self]?.matrix.origin == Vector3(5, 3, 2))
        #expect(isolated.components[GlobalTransform.self]?.matrix.origin == Vector3(2, 0, 0))
        world.main.clearTrackers()
        first.removeChild(bone)
        second.addChild(bone)
        isolated.components[Transform.self]?.position = [7, 0, 0]
        await world.main.runScheduler(.postUpdate)
        #expect(socket.components[GlobalTransform.self]?.matrix.origin == Vector3(9, 3, 2))
        #expect(isolated.components[GlobalTransform.self]?.matrix.origin == Vector3(7, 0, 0))
    }

    @Test("Transform ownership follows the executing scheduler, including saved copies")
    func savedSchedulerKeepsItsOwnPropagationPolicy() async throws {
        let local = AppWorlds(main: World()).addPlugin(MainSchedulerPlugin())
        try await local.build()
        let main = local.main
        main.addSystem(TransformSystem.self, on: .postUpdate)
        var standalone = try #require(main.schedulers.getScheduler(.postUpdate))
        main.addSystem(ChildTransformSystem.self, on: .postUpdate)
        let parent = main.spawn { Transform(position: [8, 0, 0]) }
        let child = main.spawn { Transform(position: [0, 3, 0]) }
        parent.addChild(child)
        await standalone.run(world: main)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(0, 3, 0))
        main.clearTrackers()
        child.components[Transform.self]?.position = [0, 4, 0]
        await main.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(8, 4, 0))
        main.removeSystem(ChildTransformSystem.self, on: .postUpdate)
        main.clearTrackers()
        child.components[Transform.self]?.position = [0, 5, 0]
        await main.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(0, 5, 0))
    }
}
