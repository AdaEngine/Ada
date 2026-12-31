import Testing
#if DEBUG
import Synchronization
#endif
@testable import AdaApp
@_spi(Scripting) @testable import AdaECS
@testable import AdaTransform
import Math

@Component
private struct ForestTag {}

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
    @Test("Sparse edits schedule only the affected groups of trees")
    func sparseForestUpdates() async throws {
        let scene = world.main
        let roots = (0..<2_500).map { index in
            let root = scene.spawn { Transform(position: [Float(index), 0, 0]) }
            root.addChild(scene.spawn { Transform(position: [0, 2, 0]) })
            return root
        }
        for _ in 0..<3 {
            await scene.runScheduler(.postUpdate)
            scene.clearTrackers()
        }
        final class Counter: Sendable { let value = Atomic<Int>(-1) }
        func run() async -> Int {
            let groups = Counter()
            await ChildTransformSystem.forestSpanObserver.withValue({ n in
                groups.value.store(n, ordering: .relaxed)
            }) {
                await scene.runScheduler(.postUpdate)
            }
            return groups.value.load(ordering: .relaxed)
        }
        let journal = scene.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        // Inspecting a tick must not look like a mutable borrow of every column.
        FilterQuery<Transform, Changed<Transform>>(from: scene).forEach { _ in }
        FilterQuery<Transform, Added<Transform>>(from: scene).forEach { _ in }
        let idle = await run()
        #expect(idle == 0, "A clean forest scheduled propagation")
        #expect(journal.read(after: cursor).changes?.isEmpty == true)
        scene.clearTrackers()
        let root = roots[111]
        let child = try #require(root.components[RelationshipComponent.self]?.children.first)
        root.components[Transform.self]?.position.x = 5
        let changed = await run()
        #expect(changed == 1, "A single edit traversed unrelated groups")
        let expected = Query<Entity, GlobalTransform>(from: scene).compactMap { entity, _ in
            entity.id == root.id || entity.id == child ? entity.id : nil
        }
        #expect(journal.read(after: cursor).changes?.map(\.entity) == expected)
        #expect(scene.get(GlobalTransform.self, from: child)?.matrix.origin == Vector3(5, 2, 0))
        // The current tick remains dirty until tracker clearing, even without another write.
        let second = journal.observe([GlobalTransform.identifier])
        await scene.runScheduler(.postUpdate)
        #expect(journal.read(after: second).changes?.map(\.entity) == expected)
        scene.clearTrackers()
        let after = await run()
        #expect(after == 0)

        // A block of adjacent trees touches many chunks but fits inside
        // one independent group. Their children must all follow the edit.
        scene.clearTrackers()
        let moving = roots.suffix(900)
        for root in moving { root.components[Transform.self]?.position.x = -3 }
        let mixed = await run()
        #expect(mixed == 1, "A mixed update scheduled an untouched group")
        for root in moving {
            let id = try #require(root.components[RelationshipComponent.self]?.children.first)
            #expect(scene.get(GlobalTransform.self, from: id)?.matrix.origin == Vector3(-3, 2, 0))
        }
        #expect(scene.get(GlobalTransform.self, from: child)?.matrix.origin == Vector3(5, 2, 0))
    }

    @Test("A cursor spanning a tick still updates descendants in other chunks")
    func sparseColumnWrites() async throws {
        let scene = world.main
        let root = scene.spawn {
            Transform()
            ForestTag()
        }
        let child = scene.spawn { Transform(position: [0, 3, 0]) }
        root.addChild(child)
        for _ in 0..<2_500 {
            let other = scene.spawn { Transform() }
            other.addChild(scene.spawn { Transform() })
        }
        for _ in 0..<3 {
            await scene.runScheduler(.postUpdate)
            scene.clearTrackers()
        }
        var access = SystemAccessSet()
        access.addComponentWrite(Transform.self)
        let query = DynamicQuery(where: .has(ForestTag.self), components: [Transform.identifier], access: access)
        query.update(from: scene)
        let cursor = query.wrappedValue.makeCursor()
        try #require(cursor.advance())
        // No structural changes between binding the column and using it.
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        try #require(cursor.updateTyped(Transform.self, componentAt: 0) { $0.position.x = 7 })
        await scene.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(7, 3, 0), "Missed a deferred cursor write")
        scene.clearTrackers()
        FilterQuery<Ref<Transform>, With<ForestTag>>(from: scene).forEach { $0.position.z = 4 }
        await scene.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(7, 3, 4))
        scene.clearTrackers()
        scene.remove(ForestTag.self, from: root.id)
        scene.insert(ForestTag(), for: root.id)
        root.components[Transform.self]?.position.x = 9
        await scene.runScheduler(.postUpdate)
        #expect(child.components[GlobalTransform.self]?.matrix.origin == Vector3(9, 3, 4))
    }

    @Test("Independent trees keep all descendants and publish in ECS order")
    func independentForests() async throws {
        let scene = world.main
        let rotation = Quat(axis: [0, 0, 1], angle: 0.41)
        var chains = [[Entity]]()
        for i in 0..<200 {
            let root = scene.spawn {
                Transform(rotation: rotation, scale: [-1, 2, 1], position: [Float(i), 0, 1])
            }
            var nodes = [root]
            for j in 1..<25 {
                let node = scene.spawn {
                    Transform(rotation: j == 7 ? rotation : .identity, position: [0.2, Float(j), 0])
                }
                nodes[j - 1].addChild(node)
                nodes.append(node)
            }
            chains.append(nodes)
        }
        for _ in 0..<2 {
            await scene.runScheduler(.postUpdate)
            scene.clearTrackers()
        }
        func move(_ step: Float) {
            for chain in chains.dropLast() {
                for i in 0..<7 { chain[i].components[Transform.self]?.position.z = step }
            }
        }
        move(3)
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        let journal = scene.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        let untouched = Set(chains[199].map(\.id))
        let expected = Query<Entity, GlobalTransform>(from: scene).compactMap { entity, _ in
            untouched.contains(entity.id) ? nil : entity.id
        }
        move(5)
        final class Counter: Sendable { let value = Atomic<Int>(0) }
        let groups = Counter()
        await ChildTransformSystem.forestSpanObserver.withValue({ n in
            groups.value.store(n, ordering: .relaxed)
        }) {
            await scene.runScheduler(.postUpdate)
        }
        #expect(groups.value.load(ordering: .relaxed) > 1, "Independent roots shared one serial span")
        #expect(journal.read(after: cursor).changes?.map(\.entity) == expected)
        for chain in chains {
            var matrix = try #require(chain[0].components[Transform.self]).matrix
            for node in chain.dropFirst() {
                matrix = matrix * (try #require(node.components[Transform.self])).matrix
                #expect(node.components[GlobalTransform.self]?.matrix == matrix)
            }
        }
        // An unrelated archetype move leaves the same parent IDs but changes row offsets.
        scene.clearTrackers()
        scene.insert(ForestTag(), for: chains[5][8].id)
        move(7)
        await scene.runScheduler(.postUpdate)
        for i in [0, 5, 6, 198, 199] {
            let chain = chains[i]
            var matrix = try #require(chain[0].components[Transform.self]).matrix
            for node in chain.dropFirst() { matrix = matrix * (try #require(node.components[Transform.self])).matrix }
            #expect(chain[24].components[GlobalTransform.self]?.matrix == matrix)
        }
    }

    @Test("Flat updates publish changed globals in query order under one lock per chunk")
    func batchedFlatUpdates() async throws {
        let scene = world.main
        let entities = (0..<800).map { _ in scene.spawn { Transform() } }
        for _ in 0..<2 {
            await scene.runScheduler(.postUpdate)
            scene.clearTrackers()
        }
        let journal = scene.componentChanges
        let cursor = journal.observe([GlobalTransform.identifier])
        let moved = entities.enumerated().compactMap { index, entity -> Entity.ID? in
            guard !index.isMultiple(of: 3) else {
                return nil
            }
            entity.components[Transform.self]?.position = [1, 0, Float(index)]
            return entity.id
        }
        final class Counter: Sendable { let value = Atomic<Int>(0) }
        let singles = Counter()
        await ComponentChangeJournal.singleWriteObserver.withValue({ component in
            if component == GlobalTransform.identifier { _ = singles.value.wrappingAdd(1, ordering: .relaxed) }
        }) {
            await scene.runScheduler(.postUpdate)
        }
        let batch = journal.read(after: cursor)
        #expect(batch.changes?.map(\.entity) == moved)
        #expect(FilterQuery<Entity, Changed<GlobalTransform>>(from: scene).map(\.id) == moved)
        #expect(singles.value.load(ordering: .relaxed) == 0, "Flat transforms published one journal entry at a time")
        for (index, entity) in entities.enumerated() {
            let expected: Vector3 = index.isMultiple(of: 3) ? .zero : [1, 0, Float(index)]
            #expect(entity.components[GlobalTransform.self]?.matrix.origin == expected)
        }
        scene.clearTrackers()
        await scene.runScheduler(.postUpdate)
        #expect(journal.read(after: batch.cursor).changes?.isEmpty == true)
    }

    @Test("Dense repeated edits avoid staging links until the forest changes")
    func steadyHierarchy() async throws {
        let scene = world.main
        var roots: [Entity] = [], children: [Entity] = [], tips: [Entity] = []
        for index in 0..<240 {
            let root = scene.spawn { Transform(position: [Float(index), 0, 0]) }
            let child = scene.spawn { Transform(position: [0, 1, 0]) }
            let tip = scene.spawn { Transform(position: [0, 0, 2]) }
            root.addChild(child)
            child.addChild(tip)
            roots.append(root)
            children.append(child)
            tips.append(tip)
        }
        for _ in 0..<3 {
            await scene.runScheduler(.postUpdate)
            scene.clearTrackers()
        }
        let journal = scene.componentChanges
        for child in children.dropLast() { child.components[Transform.self]?.position.y = 3 }
        await scene.runScheduler(.postUpdate)
        scene.clearTrackers()
        let cursor = journal.observe([GlobalTransform.identifier])
        for child in children.dropLast() { child.components[Transform.self]?.position.y = 4 }
        final class Counter: Sendable { let value = Atomic<Int>(0) }
        let staged = Counter()
        await ChildTransformSystem.stagedEntryObserver.withValue({ count in
            _ = staged.value.wrappingAdd(count, ordering: .relaxed)
        }) {
            await scene.runScheduler(.postUpdate)
        }
        #expect(staged.value.load(ordering: .relaxed) == 0, "Dense propagation rebuilt an unchanged forest")
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(changes.count == 478)
        #expect(Set(changes.map(\.entity)) == Set(children.dropLast().map(\.id) + tips.dropLast().map(\.id)))
        #expect(tips[0].components[GlobalTransform.self]?.matrix.origin == Vector3(0, 4, 2))
        #expect(tips[239].components[GlobalTransform.self]?.matrix.origin == Vector3(239, 1, 2))
        scene.clearTrackers()
        roots[0].removeChild(children[0])
        roots[1].addChild(children[0])
        for child in children { child.components[Transform.self]?.position.y = 5 }
        await scene.runScheduler(.postUpdate)
        #expect(tips[0].components[GlobalTransform.self]?.matrix.origin == Vector3(1, 5, 2))
    }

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
