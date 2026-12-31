import AdaECS
import Synchronization
import Testing

private final class CursorCounters: Resource {
    let counts = Mutex((states: 0, binds: 0))
}

private struct CountedRow: QueryTarget {
    let id: Entity.ID

    static func _initState(world: World) -> CursorCounters? {
        let counters = world.getResource(CursorCounters.self)
        counters?.counts.withLock { $0.states += 1 }
        return counters
    }

    static func _initFetch(world _: World, state _: CursorCounters?, lastTick _: Tick, currentTick _: Tick) {}

    static func _setData(state: CursorCounters?, fetch _: Void, chunk _: Chunk, archetype _: Archetype) {
        state?.counts.withLock { $0.binds += 1 }
    }

    static func _queryTargetContains(in entity: Entity) -> Bool { entity.components.has(IterationPosition.self) }

    static func _queryContains(in archetype: borrowing Archetype) -> Bool {
        archetype.componentLayout.maskSet.contains(IterationPosition.identifier)
    }

    static func _queryFetch(for entity: Entity, state _: CursorCounters?, fetch _: Void, at _: Int) -> Self? {
        Self(id: entity.id)
    }
}

@Suite
struct QueryCursorStateTests {
    @Test(arguments: [1, 512])
    func traversalBuildsOneStateForEachVisitedChunk(rowCount: Int) {
        let world = World()
        let counters = CursorCounters()
        world.insertResource(counters)
        var expected: Set<Entity.ID> = []
        for value in 0..<rowCount {
            let entity = world.spawn { IterationPosition(value: value) }
            expected.insert(entity.id)
        }
        let other = world.spawn { IterationPosition(value: -1); IterationTagB() }
        expected.insert(other.id)
        world.spawn { IterationTagA() }
        world.flush()

        var iterator = Query<CountedRow>(from: world).makeIterator()
        var seen: [Entity.ID] = []
        while let row = iterator.next() { seen.append(row.id) }
        #expect(iterator.next() == nil)
        #expect(seen.count == expected.count)
        #expect(Set(seen) == expected)
        let counts = counters.counts.withLock { $0 }
        #expect(counts.binds >= 2)
        #expect(counts.states == counts.binds)
    }
}
