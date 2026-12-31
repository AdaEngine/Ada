@testable import AdaECS
import Synchronization
import Testing

@Suite("Component change journal")
struct ComponentChangeJournalTests {
    @Component
    struct Pose {
        var value: Int
    }

    @Component
    struct Unobserved {
        var value: Int
    }

    @Component
    struct TrackedWriter: JournaledQueryWriter {
        static let accessReads = Mutex(0)

        static var access: SystemAccessSet {
            accessReads.withLock { $0 += 1 }
            return Ref<Pose>.access
        }
    }

    @Component
    struct UntrackedWriter {
        static var access: SystemAccessSet { Ref<Pose>.access }
    }

    @Test func journaledWritersSkipAccessChecksButUnknownWritesStillInvalidate() {
        let world = World()
        let cursor = world.componentChanges.observe([Pose.identifier])
        let before = TrackedWriter.accessReads.withLock { $0 }
        world.checkQueryWriter(TrackedWriter.self)
        let after = TrackedWriter.accessReads.withLock { $0 }
        #expect(after == before, "Rebuilt access metadata for a journaled query writer")
        world.checkQueryWriter(Pose.self)
        #expect(world.componentChanges.read(after: cursor).changes?.isEmpty == true)

        world.checkQueryWriter(UntrackedWriter.self)
        #expect(world.componentChanges.read(after: cursor).changes == nil)
    }

    @Test func sameTickWritesAndMembershipChanges() throws {
        let world = World()
        let entity = world.spawn { Pose(value: 0) }
        let cursor = world.componentChanges.observe([Pose.identifier])
        let tick = world.currentTick
        _ = world.spawn { Unobserved(value: 1) }
        #expect(world.componentChanges.read(after: cursor).changes?.isEmpty == true)

        Query<Ref<Pose>>(from: world).forEach { $0.wrappedValue.value = 1 }
        world.insert(Pose(value: 2), for: entity.id)
        entity.components.remove(Pose.self)

        let changes = try #require(world.componentChanges.read(after: cursor).changes)
        #expect(world.currentTick == tick)
        #expect(changes.map(\.entity) == [entity.id, entity.id, entity.id])
        #expect(changes.map(\.component) == [Pose.identifier, Pose.identifier, nil])
    }

    @Test func anOverrunReaderCanResumeFromItsNewCursor() throws {
        let world = World()
        let entity = world.spawn { Pose(value: 0) }
        let cursor = world.componentChanges.observe([Pose.identifier])
        for value in 0..<32_769 { world.insert(Pose(value: value), for: entity.id) }
        let overrun = world.componentChanges.read(after: cursor)
        #expect(overrun.changes == nil)

        world.insert(Pose(value: -1), for: entity.id)
        let changes = try #require(world.componentChanges.read(after: overrun.cursor).changes)
        #expect(changes.map(\.entity) == [entity.id])
    }

    @Test func aTypeSummaryPreservesEvictedWritesAndInvalidations() {
        let journal = ComponentChangeJournal()
        let start = journal.observe([Pose.identifier, Unobserved.identifier])
        let ids = Array(0..<32_769)
        journal.record(entity: 9, component: Unobserved.identifier)
        journal.record(entities: ids, component: Pose.identifier)
        #expect(journal.read(after: start).changes == nil)
        let mixed = journal.changedComponents(after: start)
        #expect(mixed.components == [Unobserved.identifier, Pose.identifier])
        #expect(journal.changedComponents(after: mixed.cursor).components?.isEmpty == true)

        journal.record(entity: 1)
        journal.record(entities: ids, component: Pose.identifier)
        let structural = journal.changedComponents(after: mixed.cursor)
        #expect(structural.components == nil)
        journal.record(entities: ids, component: Pose.identifier)
        let poses = journal.changedComponents(after: structural.cursor)
        #expect(poses.components == [Pose.identifier])

        journal.invalidate()
        let reset = journal.changedComponents(after: poses.cursor)
        #expect(reset.components == nil)
        #expect(journal.changedComponents(after: reset.cursor).components?.isEmpty == true)
        journal.disableSparseReads()
        #expect(journal.changedComponents(after: reset.cursor).components == nil)
    }

    @Test func aliasedAndRawStorageUseTheFullReadFallback() throws {
        let world = World()
        let entity = world.spawn { Pose(value: 0) }
        let cursor = world.componentChanges.observe([Pose.identifier])
        let alias = world.copy()
        alias.insert(Pose(value: 1), for: entity.id)
        #expect(world.get(Pose.self, from: entity.id)?.value == 1)
        #expect(world.componentChanges.read(after: cursor).changes == nil)

        let rawWorld = World()
        let rawEntity = rawWorld.spawn { Pose(value: 0) }
        let rawCursor = rawWorld.componentChanges.observe([Pose.identifier])
        let location = try #require(rawWorld.entities.entities[rawEntity.id])
        let chunk = rawWorld.archetypes.archetypes[location.archetypeId].chunks.chunks[location.chunkIndex]
        chunk.insert(Pose(value: 2), at: location.chunkRow, lastTick: rawWorld.currentTick)
        #expect(rawWorld.get(Pose.self, from: rawEntity.id)?.value == 2)
        #expect(rawWorld.componentChanges.read(after: rawCursor).changes == nil)
    }
}
