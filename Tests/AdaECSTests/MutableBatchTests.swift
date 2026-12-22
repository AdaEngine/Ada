@testable import AdaECS
import Testing

@Suite struct MutableBatchTests {
    @Test func observedWritesFollowTraversal() throws {
        let world = World()
        let batch = world.spawnBatch(count: 513) { index in IterationPosition(value: index) }
        let cursor = world.componentChanges.observe([IterationPosition.identifier])
        Query<Ref<IterationPosition>>(from: world).batched().updateEach { $0.value += 1 }
        let writes = try #require(world.componentChanges.read(after: cursor).changes)
        #expect(writes.map(\.entity) == batch.map(\.id))
    }

    @Test func updatesPartialChunksAndChangeTicks() {
        let world = World()
        world.spawnBatch(count: 1_103) { index in IterationPosition(value: index) }
        world.spawn { IterationVelocity(value: 2) }
        world.spawn {
            IterationPosition(value: 7)
            IterationVelocity(value: 3)
        }
        let query = Query<Ref<IterationPosition>>(from: world)
        let expected = query.map { $0.wrappedValue.value }
        world.clearTrackers()
        var visited: [Int] = []
        query.batched().updateEach { position in
            visited.append(position.value)
            position.value += 10
        }
        #expect(visited == expected)
        #expect(visited.count == 1_104)
        let changed = FilterQuery<IterationPosition, Changed<IterationPosition>>(from: world)
        #expect(changed.map(\.value) == expected.map { $0 + 10 })
        world.clearTrackers()
        let remaining = FilterQuery<IterationPosition, Changed<IterationPosition>>(from: world)
        #expect(Array(remaining).isEmpty)
    }
}
