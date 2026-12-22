import AdaEngine
@testable import AdaScene
import Testing

@MainActor
@Suite("Model source reconciliation")
struct Model3DSourceChangeTests {
    @Test
    func unchangedSourcesSkipScansButInTickEditsDoNot() {
        let world = World()
        var changes = ModelSourceChanges()
        func needsScan(_ world: World) -> Bool { changes.needsScan(in: world) }
        #expect(needsScan(world))
        #expect(!needsScan(world))

        let source = Model3DSource(source: "a.gltf")
        let entity = world.spawn { source }
        world.flush()
        #expect(needsScan(world))
        #expect(!needsScan(world))
        entity.components[Model3DSource.self] = Model3DSource(source: "b.gltf")
        #expect(needsScan(world))
        entity.components[Model3DSourceState.self] = Model3DSourceState(reference: source)
        world.flush()
        #expect(needsScan(world))
        entity.components[Model3DSource.self] = nil
        world.flush()
        #expect(needsScan(world))
        world.removeEntity(entity.id)
        world.flush()
        #expect(needsScan(world))
        #expect(!needsScan(world))
    }

    @Test
    func replacementAndUntrackedStorageRequireRescan() {
        var changes = ModelSourceChanges()
        func needsScan(_ world: World) -> Bool { changes.needsScan(in: world) }
        let world = World()
        #expect(needsScan(world))
        #expect(!needsScan(world))
        let replacement = World()
        #expect(needsScan(replacement))
        #expect(!needsScan(replacement))
        _ = replacement.archetypes
        #expect(needsScan(replacement))
        #expect(needsScan(replacement))
    }
}
