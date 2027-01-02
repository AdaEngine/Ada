import AdaECS
import AdaUtils
import Foundation
import Testing

@Component
struct IterationPosition { var value: Int }

@Component
struct IterationVelocity { var value: Int }

@Component
struct IterationTagA {}

@Component
struct IterationTagB {}

// Uses only the existing public QueryTarget requirements. Returning nil from a
// row fetch must skip that row, rather than terminate the iterator.
struct SkippingEntityTarget: QueryTarget {
    let id: Entity.ID
    let name: String

    static func _initState(world _: World) {}
    static func _initFetch(world _: World, state _: Void, lastTick _: Tick, currentTick _: Tick) {}
    static func _setData(state _: Void, fetch _: Void, chunk _: Chunk, archetype _: Archetype) {}
    static func _queryTargetContains(in entity: Entity) -> Bool { entity.components.has(IterationPosition.self) }
    static func _queryContains(in archetype: borrowing Archetype) -> Bool {
        archetype.componentLayout.maskSet.contains(IterationPosition.identifier)
    }
    static func _queryFetch(for entity: Entity, state _: Void, fetch _: Void, at row: Int) -> Self? {
        row % 3 == 1 ? nil : Self(id: entity.id, name: entity.name)
    }
}

@Suite("Query iteration regressions")
struct QueryIterationRegressionTests {
    @Test("An inout mutation that throws still invalidates subscribers")
    func throwingComponentWrite() throws {
        enum Stop: Error { case requested }
        func edit(_ value: inout IterationVelocity) throws {
            value.value = 42
            throw Stop.requested
        }
        let world = World()
        let row = world.spawn { IterationPosition(value: 0); IterationVelocity(value: 1) }
        world.clearTrackers()
        world.clearTrackers()
        let cursor = world.componentChanges.observe([IterationVelocity.identifier])
        do {
            try Query<Ref<IterationPosition>, Ref<IterationVelocity>>(from: world).forEach { _, velocity in
                try edit(&velocity.wrappedValue)
            }
            Issue.record("Expected an early exit")
        } catch Stop.requested {}
        #expect(row.components[IterationVelocity.self]?.value == 42)
        let writes = try #require(world.componentChanges.read(after: cursor).changes)
        #expect(writes.map(\.entity) == [row.id], "Throwing mutation was absent from the journal")
        #expect(FilterQuery<Entity, Changed<IterationVelocity>>(from: world).map(\.id) == [row.id])
    }

    @Test("Replacing a tick box in a copied reference keeps both leases independent")
    func replaceTickBox() {
        let owned = ChangeDetectionTick(
            added: UnsafeBox(Tick(value: 1)),
            change: UnsafeBox(Tick(value: 2)),
            lastTick: Tick(value: 5),
            currentTick: Tick(value: 6)
        )
        let original = unsafe Ref<IterationVelocity>(pointer: nil, changeTick: owned)
        var copy = original
        copy.changeTick.change = UnsafeBox(Tick(value: 4))
        copy.changeTick.added = nil
        copy.setChanged()
        #expect(copy.changeTick.change?.wrappedValue.value == 6)
        #expect(copy.changeTick.added == nil)
        #expect(original.changeTick.added?.wrappedValue.value == 1)
        #expect(original.changeTick.change?.wrappedValue.value == 2)
        original.setChanged()
        #expect(owned.change?.wrappedValue.value == 6)
        copy.changeTick.change = nil
        copy.setChanged()
        #expect(!copy.isChanged)
    }

    @Test("Journal IDs come from live rows even after an immediate swap")
    func swapDuringTrackedWrites() throws {
        let world = World()
        let entities = (0..<40).map { index in
            world.spawn { IterationPosition(value: index); IterationVelocity(value: index) }
        }
        let journal = world.componentChanges
        let cursor = journal.observe([IterationVelocity.identifier])
        var expected: [Entity.ID] = []
        Query<Ref<IterationPosition>, Ref<IterationVelocity>>(from: world).forEach { position, velocity in
            if position.value == 0 { world.removeEntity(entities[6]) }
            expected.append(entities[position.value].id)
            velocity.value += 1
        }
        let writes = try #require(journal.read(after: cursor).changes)
        #expect(writes.filter { $0.component == IterationVelocity.identifier }.map(\.entity) == expected)
        let start = journal.observe([IterationVelocity.identifier])
        var next: [Entity.ID] = []
        FilterQuery<Ref<IterationVelocity>, With<IterationPosition>>(from: world).forEach { velocity in
            if next.isEmpty { world.removeEntity(entities[14]) }
            next.append(entities[velocity.value - 1].id)
            velocity.value += 1
        }
        let updated = try #require(journal.read(after: start).changes)
        #expect(updated.filter { $0.component == IterationVelocity.identifier }.map(\.entity) == next)
    }

    @Test("Mutable pairs see the current rows when a callback swaps, appends or clears them")
    func liveMutablePairs() {
        let world = World()
        func spawn(_ n: Int) -> Entity {
            world.spawn {
                IterationPosition(value: n)
                IterationVelocity(value: n + 1)
            }
        }
        let initial = (0..<300).map(spawn)
        var seen: [Int] = []
        let pairs = Query<Ref<IterationPosition>, Ref<IterationVelocity>>(from: world)
        pairs.forEach { position, velocity in
            seen.append(position.value)
            #expect(velocity.value == position.value + 1)
            if seen.count == 1 {
                world.removeEntity(initial[73])
                _ = spawn(999)
                _ = spawn(1_000)
            }
        }
        #expect(seen.sorted() == (0..<300).filter { $0 != 73 } + [999, 1_000])
        var visited = 0
        pairs.forEach { _, _ in
            visited += 1
            world.clear()
        }
        #expect(visited == 1)
    }

    @Test("Mutable pairs preserve conditional writes, throws and journal order")
    func mutablePairTracking() throws {
        enum Stop: Error { case requested }
        let (world, entities) = fixture(2_400)
        world.clearTrackers()
        world.clearTrackers()
        let pairs = Query<Ref<IterationPosition>, Ref<IterationVelocity>>(from: world)
        let journal = world.componentChanges
        let cursor = journal.observe([IterationPosition.identifier, IterationVelocity.identifier])
        var written: [Entity.ID] = []
        var count = 0
        do {
            try pairs.forEach { position, velocity in
                if count == 1_103 { throw Stop.requested }
                if count.isMultiple(of: 3) {
                    written.append(entities[position.value].id)
                    velocity.value += position.value
                }
                count += 1
            }
            Issue.record("Expected an early exit")
        } catch Stop.requested {}
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(count == 1_103)
        #expect(changes.map(\.entity) == written)
        #expect(changes.allSatisfy { $0.component == IterationVelocity.identifier })
        #expect(FilterQuery<Entity, Changed<IterationVelocity>>(from: world).map(\.id) == written)
        #expect(FilterQuery<Entity, Changed<IterationPosition>>(from: world).map(\.id).isEmpty)
    }

    @Test("Two mutable columns track only actual writes up to a throwing callback")
    func partialRefUpdates() throws {
        enum Stop: Error { case requested }
        let (world, _) = fixture(2_400)
        world.clearTrackers()
        world.clearTrackers()
        let journal = world.componentChanges
        let cursor = journal.observe([IterationPosition.identifier, IterationVelocity.identifier])
        var expected: [Entity.ID] = []
        var visits = 0
        do {
            try Query<Entity, Ref<IterationPosition>, Ref<IterationVelocity>>(from: world).forEach { entity, position, velocity in
                visits += 1
                if visits == 1_103 { throw Stop.requested }
                if visits.isMultiple(of: 3) {
                    expected.append(entity.id)
                    position.value += velocity.value
                }
            }
            Issue.record("The callback did not stop traversal")
        } catch Stop.requested {}
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(visits == 1_103)
        #expect(changes.map(\.entity) == expected)
        #expect(changes.allSatisfy { $0.component == IterationPosition.identifier })
        let changed = FilterQuery<Entity, Changed<IterationPosition>>(from: world).map(\.id)
        #expect(changed == expected)
        #expect(FilterQuery<Entity, Changed<IterationVelocity>>(from: world).map(\.id).isEmpty)
    }

    @Test("Chunk traversal agrees with ordinary iteration after migration, deletion and empty archetypes")
    func batchedReadEquivalence() {
        let (world, entities) = fixture(2_400)
        for index in stride(from: 0, to: entities.count, by: 11) { world.removeEntity(entities[index]) }
        world.insert(IterationTagB(), for: entities[253].id)
        let query = Query<Entity, IterationPosition, IterationVelocity>(from: world)
        let expected = query.map { entity, position, velocity in [entity.id, position.value, velocity.value] }
        var actual: [[Int]] = []
        query.batched().forEach { entity, position, velocity in actual.append([entity.id, position.value, velocity.value]) }
        #expect(actual == expected)
        let custom = Query<SkippingEntityTarget, IterationPosition>(from: world)
        let expectedCustom = custom.map { target, _ in target.id }
        var actualCustom: [Entity.ID] = []
        custom.batched().forEach { target, _ in actualCustom.append(target.id) }
        #expect(actualCustom == expectedCustom)
        world.clear()
        var emptyCount = 0
        Query<IterationPosition>(from: world).batched().forEach { _ in emptyCount += 1 }
        #expect(emptyCount == 0)
    }

    @Test("Chunk traversal preserves nested filters, optional targets and mutable change ticks")
    func batchedWritesAndFilters() {
        let (world, _) = fixture(1_200)
        world.clearTrackers()
        Query<IterationPosition, Ref<IterationVelocity>?>(from: world).batched().forEach { position, velocity in
            if position.value % 3 == 0 { velocity?.wrappedValue.value = position.value }
        }
        let changed = FilterQuery<Entity, IterationVelocity, And<With<IterationTagA>, Changed<IterationVelocity>>>(from: world)
        let expected = changed.map { entity, velocity in [entity.id, velocity.value] }
        var actual: [[Int]] = []
        changed.batched().forEach { entity, velocity in actual.append([entity.id, velocity.value]) }
        #expect(actual == expected && actual.count == 200)
        world.clearTrackers()
        var remaining = 0
        FilterQuery<IterationVelocity, Changed<IterationVelocity>>(from: world).batched().forEach { _ in remaining += 1 }
        #expect(remaining == 0)
        enum Stop: Error, Equatable { case requested }
        #expect(throws: Stop.requested) {
            try Query<IterationPosition>(from: world).batched().forEach { _ in throw Stop.requested }
        }
        #expect(Query<IterationPosition>(from: world).count == 1_200)
    }

    private static let performanceEnabled = ProcessInfo.processInfo.environment["ADAENGINE_PERF"] == "1"

    /// Opt-in CPU measurement. Speed is reported and never asserted in CI.
    @Test(.enabled(if: QueryIterationRegressionTests.performanceEnabled))
    func batchedTraversalCost() {
        let (world, _) = fixture(17_500)
        let query = Query<Entity, IterationPosition, IterationVelocity>(from: world)
        var checksums: [Int] = []
        for batched in [false, true] {
            var checksum = 0
            let start = ContinuousClock.now
            for _ in 0..<40 {
                if batched {
                    query.batched().forEach { entity, position, velocity in checksum &+= entity.id &+ position.value &+ velocity.value }
                } else {
                    query.forEach { entity, position, velocity in checksum &+= entity.id &+ position.value &+ velocity.value }
                }
            }
            let elapsed = start.duration(to: .now)
            let ms = (Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18) * 1_000 / 40
            print("QUERY \(batched ? "batched" : "iterator"): \(ms) ms for 17500 entities")
            checksums.append(checksum)
        }
        #expect(checksums[0] == checksums[1])
    }

    private func fixture(_ count: Int) -> (World, [Entity]) {
        let world = World()
        let entities = (0..<count).map { index in
            world.spawn {
                IterationPosition(value: index)
                IterationVelocity(value: 1)
                if index % 4 == 1 || index % 4 == 3 { IterationTagA() }
                if index % 4 == 2 || index % 4 == 3 { IterationTagB() }
            }
        }
        return (world, entities)
    }

    @Test("Read queries keep values and entity identity after deletion and migration")
    func readsAfterStructuralChanges() {
        let (world, entities) = fixture(2_400)
        let deleted = Set([0, 249, 1_000, 2_399])
        for index in deleted { world.removeEntity(entities[index]) }
        world.insert(IterationTagB(), for: entities[253].id)

        var values: [Int] = []
        Query<IterationPosition, IterationVelocity>(from: world).forEach { position, velocity in
            #expect(velocity.value == 1)
            values.append(position.value)
        }
        #expect(values.sorted() == (0..<entities.count).filter { !deleted.contains($0) })

        Query<Entity, IterationPosition>(from: world).forEach { entity, position in
            #expect(entity === entities[position.value])
        }
    }

    @Test("Iteration skips empty chunks and empty matching archetypes")
    func emptyChunksAndArchetypes() {
        let world = World()
        let tagged = (0..<10).map { index in world.spawn { IterationPosition(value: index); IterationTagA() } }
        let plain = (0..<800).map { index in world.spawn { IterationPosition(value: index) } }
        for entity in tagged { world.removeEntity(entity) }
        for index in 0..<250 { world.removeEntity(plain[index]) }

        var values: [Int] = []
        Query<IterationPosition>(from: world).forEach { position in values.append(position.value) }
        #expect(values.sorted() == Array(250..<800))
        var iterator = Query<IterationPosition>(from: world).makeIterator()
        for _ in 250..<800 { #expect(iterator.next() != nil) }
        #expect(iterator.next() == nil)
        #expect(iterator.next() == nil)
    }

    @Test("Ref writes preserve values and changed versus added ticks across chunks")
    func refWritesAndTicks() {
        let (world, _) = fixture(1_200)
        world.clearTrackers()
        Query<Ref<IterationPosition>, IterationVelocity>(from: world).forEach { position, velocity in
            position.wrappedValue.value += velocity.value
        }

        var values: [Int] = []
        Query<IterationPosition>(from: world).forEach { position in values.append(position.value) }
        #expect(values.sorted() == Array(1...1_200))
        #expect(FilterQuery<IterationPosition, Changed<IterationPosition>>(from: world).count == 1_200)
        #expect(FilterQuery<IterationPosition, Added<IterationPosition>>(from: world).count == 1_200)
        world.clearTrackers()
        #expect(FilterQuery<IterationPosition, Changed<IterationPosition>>(from: world).first == nil)
        #expect(FilterQuery<IterationPosition, Added<IterationPosition>>(from: world).first == nil)
    }

    @Test("Metadata borrows end before the caller mutates the world")
    func mutationBetweenNextCalls() {
        let world = World()
        let entities = (0..<300).map { index in world.spawn { IterationPosition(value: index) } }
        var values: [Int] = []
        Query<IterationPosition>(from: world).forEach { position in
            values.append(position.value)
            if position.value == 0 {
                world.removeEntity(entities[249])
                world.spawn { IterationPosition(value: 999) }
            }
        }
        #expect(values.sorted() == (0..<300).filter { $0 != 249 } + [999])
    }

    @Test("Archetype and row filters agree with the original entity selection")
    func filtersAcrossArchetypes() {
        let (world, entities) = fixture(1_200)
        world.clearTrackers()
        for index in stride(from: 0, to: entities.count, by: 3) {
            world.insert(IterationPosition(value: index), for: entities[index].id)
        }

        var changed: [Int] = []
        FilterQuery<IterationPosition, Changed<IterationPosition>>(from: world).forEach { position in changed.append(position.value) }
        #expect(changed.sorted() == Array(stride(from: 0, to: entities.count, by: 3)))

        var selected: [Int] = []
        FilterQuery<IterationPosition, And<With<IterationTagA>, Changed<IterationPosition>>>(from: world).forEach { position in
            selected.append(position.value)
        }
        #expect(selected.sorted() == (0..<entities.count).filter { $0 % 2 == 1 && $0 % 3 == 0 })
        #expect(FilterQuery<IterationPosition, Without<IterationTagA>>(from: world).count == 600)
        #expect(FilterQuery<IterationPosition, Or<With<IterationTagA>, With<IterationTagB>>>(from: world).count == 900)
    }

    @Test("Custom targets receive the correct Entity and can skip rows")
    func customTargetCompatibility() {
        let world = World()
        let entities = (0..<530).map { index in world.spawn { IterationPosition(value: index) } }
        var values: [Int] = []
        Query<SkippingEntityTarget, IterationPosition>(from: world).forEach { target, position in
            #expect(target.id == entities[position.value].id)
            #expect(target.name == entities[position.value].name)
            values.append(position.value)
        }
        #expect(values == (0..<530).filter { ($0 % 250) % 3 != 1 })
    }

    @Test("Optional Ref targets retain existing matching and mutation behavior")
    func optionalTargets() {
        let (world, _) = fixture(1_200)
        Query<IterationPosition, Ref<IterationVelocity>?>(from: world).forEach { position, velocity in
            velocity?.wrappedValue.value = position.value
        }
        Query<IterationPosition, IterationVelocity>(from: world).forEach { position, velocity in
            #expect(position.value == velocity.value)
        }
        #expect(Query<IterationPosition, IterationTagA?>(from: world).count == 600)
    }
}
