@_spi(Scripting) import AdaECS
import Testing

@MainActor
@Suite("Bound numeric stores on dynamic query cursors", .serialized)
struct QueryFieldProgramTests {
    private func query(_ world: World, changed: Bool = false) -> DynamicQueryCursor {
        var access = SystemAccessSet()
        access.addComponentWrite(ProgramSample.self)
        let query = DynamicQuery(
            where: .has(ProgramSample.self),
            components: [ProgramSample.identifier],
            changedComponents: changed ? [ProgramSample.identifier] : [],
            access: access
        )
        query.update(from: world)
        return query.wrappedValue.makeCursor()
    }

    private func slot(_ key: String, writing: Bool = false) throws -> QueryFieldProgram.Slot {
        let field = try #require(ProgramSample.componentDescriptor.fields.first { $0.key == key })
        return try #require(QueryFieldProgram.Slot(column: 0, field: field, writing: writing))
    }

    @Test("The terminal next consumes fuel and partial traversal cannot replay earlier stores")
    func exactFuel() throws {
        let world = World()
        let first = world.spawn { ProgramSample() }
        let inactive = world.spawn { ProgramSample() }
        inactive.isActive = false
        let last = world.spawn { ProgramSample() }
        let size = try slot("size", writing: true)
        let add = QueryFieldProgram.Store(destination: size, source: size, operation: .add(.constant(2)))
        let program = QueryFieldProgram(stores: [add])
        let cursor = query(world)
        #expect(program.run(on: cursor, fuel: 0) == .exhausted)
        #expect(world.get(ProgramSample.self, from: first.id)?.size == 1)
        #expect(program.run(on: cursor, fuel: 1) == .exhausted)
        #expect(world.get(ProgramSample.self, from: first.id)?.size == 3)
        #expect(world.get(ProgramSample.self, from: last.id)?.size == 1)
        #expect(program.run(on: cursor, fuel: 2) == .exhausted)
        #expect(program.run(on: cursor, fuel: 3) == .finished(ticks: 3))
        #expect(world.get(ProgramSample.self, from: first.id)?.size == 7)
        #expect(world.get(ProgramSample.self, from: inactive.id)?.size == 1)
        #expect(world.get(ProgramSample.self, from: last.id)?.size == 5)
    }

    @Test("Every valid setter writes through its thunk and marks only active matching rows changed")
    func tracksChanges() throws {
        let world = World()
        let first = world.spawn { ProgramSample() }
        let inactive = world.spawn { ProgramSample() }
        inactive.isActive = false
        world.clearTrackers()
        world.clearTrackers()
        let start = world.componentChanges.observe([ProgramSample.identifier])
        let size = try slot("size", writing: true)
        let factor = try slot("factor")
        let multiply = QueryFieldProgram.Store(destination: size, source: size, operation: .multiply(.slot(factor)))
        let program = QueryFieldProgram(stores: [multiply])
        #expect(program.run(on: query(world)) == .finished(ticks: 2))
        #expect(world.get(ProgramSample.self, from: first.id)?.size == 3)
        #expect(world.get(ProgramSample.self, from: inactive.id)?.size == 1)
        let changes = try #require(world.componentChanges.read(after: start).changes)
        #expect(changes.map(\.entity) == [first.id])
        #expect(changes.first?.component == ProgramSample.identifier)
        inactive.isActive = true
        let changed = query(world, changed: true)
        #expect(changed.advance())
        #expect(changed.entityID == first.id)
        #expect(!changed.advance())
    }

    @Test("A false predicate consumes a row tick without a write and checks the requested floating point ordering")
    func conditionalTicks() throws {
        let world = World()
        let skipped = world.spawn { ProgramSample(factor: 2) }
        let changed = world.spawn { ProgramSample(factor: 1) }
        let unordered = world.spawn { ProgramSample(factor: .nan) }
        world.clearTrackers()
        let start = world.componentChanges.observe([ProgramSample.identifier])
        let size = try slot("size", writing: true)
        let candidate = try slot("factor")
        let program = QueryFieldProgram(
            stores: [.init(destination: size, source: size, operation: .add(.constant(1)))],
            condition: .init(candidate, .less, .constant(2))
        )
        let cursor = query(world)
        #expect(program.run(on: cursor, fuel: 1) == .exhausted)
        #expect(world.get(ProgramSample.self, from: changed.id)?.size == 1)
        #expect(program.run(on: cursor) == .finished(ticks: 4))
        #expect(world.get(ProgramSample.self, from: skipped.id)?.size == 1)
        #expect(world.get(ProgramSample.self, from: changed.id)?.size == 2)
        #expect(world.get(ProgramSample.self, from: unordered.id)?.size == 1)
        let changes = try #require(world.componentChanges.read(after: start).changes)
        #expect(changes.map(\.entity) == [changed.id])
        #expect(program.run(on: cursor, unorderedIsLess: true) == .finished(ticks: 4))
        #expect(world.get(ProgramSample.self, from: unordered.id)?.size == 2)
    }

    @Test("After removal in a dense chunk, active state follows the entity even if the archetype swapped a different row")
    func reorderedEntities() throws {
        let world = World()
        let rows = (0..<800).map { index in world.spawn { ProgramSample(size: Float(index)) } }
        world.removeEntity(rows[2])
        rows[249].isActive = false
        rows[350].isActive = false
        let size = try slot("size", writing: true)
        let program = QueryFieldProgram(stores: [
            .init(destination: size, source: size, operation: .add(.constant(1)))
        ])
        #expect(program.run(on: query(world)) == .finished(ticks: 798))
        for (index, row) in rows.enumerated() where index != 2 {
            let expected = Float(row.isActive ? index + 1 : index)
            #expect(world.get(ProgramSample.self, from: row.id)?.size == expected)
        }
    }

    @Test("Invalid numeric conversion fails at the original store, preserving the valid prefix")
    func stopsOnOverflow() throws {
        let world = World()
        let entity = world.spawn { ProgramSample() }
        let size = try slot("size", writing: true)
        let factor = try slot("factor")
        let program = QueryFieldProgram(stores: [
            .init(destination: size, source: size, operation: .add(.slot(factor))),
            .init(destination: size, source: size, operation: .multiply(.constant(Double.greatestFiniteMagnitude))),
            .init(destination: size, source: size, operation: .subtract(.slot(factor)))
        ])
        #expect(program.run(on: query(world)) == .invalid(ticks: 1, store: 1))
        #expect(world.get(ProgramSample.self, from: entity.id)?.size == 4)
    }

    @Test("Check all payloads before mutation and recheck tags after a change in a later chunk")
    func validatesPayloadStorage() throws {
        let world = World()
        let layout = RuntimeComponentDescriptor(
            stableID: "slots.scalar",
            name: "ProgramScalar",
            fieldNames: ["size"],
            defaultValues: [.double(1)]
        )
        world.registerRuntimeComponent(layout)
        let entities = (0..<1200).map { _ in world.spawn { layout.makeDefault() } }
        let first = try #require(entities.first)
        let last = try #require(entities.last)
        var access = SystemAccessSet()
        access.addComponentWrite(layout.componentID)
        let query = DynamicQuery(where: .has(layout.componentID), components: [layout.componentID], access: access)
        query.update(from: world)
        let cursor = query.wrappedValue.makeCursor()
        let field = try #require(layout.fields.first)
        let slot = try #require(QueryFieldProgram.Slot(column: 0, field: field, writing: true))
        let program = QueryFieldProgram(
            stores: [.init(destination: slot, source: slot, operation: .add(.constant(2)))],
            payloads: [0: [0]]
        )
        #expect(program.run(on: cursor) == .finished(ticks: 1201))
        #expect(world.getRuntimeComponent(layout.componentID, from: first.id)?.values == [.double(3)])
        var mixed = layout.makeDefault()
        mixed.values = [.int(3)]
        world.insertRuntimeComponent(mixed, for: last.id)
        #expect(program.run(on: cursor) == .declined)
        #expect(world.getRuntimeComponent(layout.componentID, from: first.id)?.values == [.double(3)])
        #expect(world.getRuntimeComponent(layout.componentID, from: last.id)?.values == [.int(3)])
        world.insertRuntimeComponent(layout.makeDefault(), for: last.id)
        #expect(program.run(on: cursor, fuel: 2) == .declined)
        #expect(program.run(on: cursor) == .finished(ticks: 1201))
        #expect(world.getRuntimeComponent(layout.componentID, from: first.id)?.values == [.double(5)])
        #expect(world.getRuntimeComponent(layout.componentID, from: last.id)?.values == [.double(3)])
    }
}

@Component
private struct ProgramSample {
    var size: Float = 1
    var factor: Double = 3
}
