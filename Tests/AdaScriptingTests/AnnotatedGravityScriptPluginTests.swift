@testable import AdaApp
import AdaECS
@testable import AdaScripting
import Testing
#if DEBUG
@_spi(Internal) import Gravity
import Synchronization
#endif

@Suite("Annotation-driven Gravity scripts", .serialized)
struct AnnotatedAdaScriptPluginTests {
    #if DEBUG
    @Test("Scalar query work does not allocate wrappers per operation")
    @MainActor
    func scalarQueryWrapperCount() async throws {
        AnnotatedPosition.registerComponent()
        let plugin = try AdaScriptPlugin(source: """
        @access(write: [AnnotatedPosition])
        @system(scheduler: "update", id: "annotated.boxing")
        class Arithmetic {
            @query(AnnotatedPosition) var rows;
            func update(context) {
                for (var row in rows) {
                    var i = 0;
                    while (i < 128) {
                        row.annotatedPosition.value = row.annotatedPosition.value + 1;
                        i = i + 1;
                    }
                }
            }
        }
        """, name: "QueryBoxing")
        let world = World(name: "Wrapper count")
        world.insertResource(DeltaTime(deltaTime: 1))
        let entity = world.spawn { AnnotatedPosition(value: 2) }
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)

        final class Counter: Sendable {
            let count = Atomic<Int>(0)
        }
        let counter = Counter()
        await GSValue.creationObserver.withValue({
            _ = counter.count.wrappingAdd(1, ordering: .relaxed)
        }) {
            await world.runScheduler(.update)
        }
        let allocations = counter.count.load(ordering: .relaxed)
        #expect(plugin.diagnostics.isEmpty)
        #expect(world.get(AnnotatedPosition.self, from: entity.id)?.value == 258)
        // The VM still boxes the context, iterator and exported class instances.
        #expect(allocations > 0)
        #expect(allocations < 128, "Scalar queries boxed temporary values for each operation")
    }
    #endif

    @Test("Script query fields stay live across repeated reads, writes and independent VMs")
    @MainActor
    func repeatedQueryFieldAccess() async throws {
        AnnotatedPosition.registerComponent()
        AnnotatedVelocity.registerComponent()
        func scene(_ start: Double) throws -> (World, Entity, AdaScriptPlugin) {
            let plugin = try AdaScriptPlugin(source: """
            @access(write: [AnnotatedPosition], read: [AnnotatedVelocity])
            @system(scheduler: "update", id: "annotated.fields")
            class FieldSystem {
                @query(AnnotatedPosition, AnnotatedVelocity) var rows;
                func update(context) {
                    for (var row in rows) {
                        var p = row.annotatedPosition;
                        row.annotatedPosition.value = p.value + row.annotatedVelocity.value;
                        row.annotatedPosition.value = p.value + 1;
                    }
                }
            }
            """, name: "LiveFieldAccess")
            let world = World(name: "Field test")
            world.insertResource(DeltaTime(deltaTime: 1))
            let entity = world.spawn {
                AnnotatedPosition(value: start)
                AnnotatedVelocity(value: 2)
            }
            plugin.setup(in: AppWorlds(main: world))
            return (world, entity, plugin)
        }
        let a = try scene(2)
        let b = try scene(-10)
        for _ in 0..<3 {
            await a.0.runScheduler(.update)
            await b.0.runScheduler(.update)
        }
        #expect(a.2.diagnostics.isEmpty)
        #expect(b.2.diagnostics.isEmpty)
        #expect(a.0.get(AnnotatedPosition.self, from: a.1.id)?.value == 11)
        #expect(b.0.get(AnnotatedPosition.self, from: b.1.id)?.value == -1)
    }

    @Test("Rejects legacy main manifests")
    func rejectsMainFunction() {
        #expect(throws: AdaScriptError.self) {
            try AdaScriptPlugin(source: """
            @system(scheduler: "update")
            class EmptySystem {
                func update(context) {}
            }

            func main() {
                return null;
            }
            """)
        }
    }

    @Test("Rejects queries outside annotated systems")
    func rejectsOrphanQueries() {
        #expect(throws: AdaScriptError.self) {
            try AdaScriptPlugin(source: """
            @query(AnnotatedPosition)
            var orphan;

            @system(scheduler: "update")
            class EmptySystem {
                func update(context) {}
            }
            """)
        }
    }

    @Test("Discovers a system and runs a pointer-backed query iterator")
    @MainActor
    func runsAnnotatedMovementSystem() async throws {
        AnnotatedPosition.registerComponent()
        AnnotatedVelocity.registerComponent()
        AnnotatedMovable.registerComponent()
        AnnotatedFrozen.registerComponent()

        let plugin = try AdaScriptPlugin(source: """
        @system(scheduler: "update", id: "annotated.movement")
        class MovementSystem {
            @query(
                AnnotatedPosition,
                AnnotatedVelocity,
                with: AnnotatedMovable,
                without: AnnotatedFrozen
            )
            var movers;

            func update(context) {
                var count = 0;
                for (var entity in movers) {
                    entity.annotatedPosition.value += entity.annotatedVelocity.value;
                    count += 1;
                }
                return count;
            }
        }
        """, name: "AnnotatedMovement")

        let world = World(name: "Annotated Gravity test")
        world.insertResource(DeltaTime(deltaTime: 2))
        let first = world.spawn {
            AnnotatedPosition(value: 1)
            AnnotatedVelocity(value: 3)
            AnnotatedMovable()
        }
        let second = world.spawn {
            AnnotatedPosition(value: 10)
            AnnotatedVelocity(value: -2)
            AnnotatedMovable()
        }
        let filtered = world.spawn {
            AnnotatedPosition(value: 20)
            AnnotatedVelocity(value: 100)
            AnnotatedMovable()
            AnnotatedFrozen()
        }

        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)

        #expect(plugin.diagnostics.isEmpty)
        #expect(world.get(AnnotatedPosition.self, from: first.id)?.value == 4)
        #expect(world.get(AnnotatedPosition.self, from: second.id)?.value == 8)
        #expect(world.get(AnnotatedPosition.self, from: filtered.id)?.value == 20)
    }

    @Test("Orders systems with before and after annotations")
    @MainActor
    func ordersAnnotatedSystems() async throws {
        AnnotatedPosition.registerComponent()

        let plugin = try AdaScriptPlugin(source: """
        @system(id: "add")
        class AddSystem {
            @query(AnnotatedPosition)
            var positions;

            func update(context) {
                for (var entity in positions) {
                    entity.annotatedPosition.value += 1;
                }
            }
        }

        @after(id: "add")
        @before(id: "finish")
        @system(id: "double")
        class DoubleSystem {
            @query(AnnotatedPosition)
            var positions;

            func update(context) {
                for (var entity in positions) {
                    entity.annotatedPosition.value *= 2;
                }
            }
        }

        @system(id: "finish")
        class FinishSystem {
            @query(AnnotatedPosition)
            var positions;

            func update(context) {
                for (var entity in positions) {
                    entity.annotatedPosition.value += 3;
                }
            }
        }
        """, name: "SystemOrdering")

        let world = World(name: "Ada Script system ordering test")
        let entity = world.spawn {
            AnnotatedPosition(value: 1)
        }

        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)

        #expect(plugin.diagnostics.isEmpty)
        #expect(world.get(AnnotatedPosition.self, from: entity.id)?.value == 7)
    }

    @Test("Optional native dependency validation stays within the registered scheduler")
    func optionalNativeDependencyValidation() throws {
        let consumer = AdaScriptSystemDependencyDescription(dependencies: [.afterIfPresent("target")], identifier: "consumer", scheduler: .update)
        try AdaScriptSystemDependencyValidator.validate([consumer])
        let startup = AdaScriptSystemDependencyDescription(dependencies: [], identifier: "target", scheduler: .startup)
        try AdaScriptSystemDependencyValidator.validate([consumer, startup])
        let target = AdaScriptSystemDependencyDescription(dependencies: [], identifier: "target", scheduler: .update)
        try AdaScriptSystemDependencyValidator.validate([consumer, target])
        let recursive = AdaScriptSystemDependencyDescription(dependencies: [.afterIfPresent("consumer")], identifier: "consumer", scheduler: .update)
        #expect(throws: AdaScriptError.invalidManifest("system 'consumer' cannot depend on itself")) {
            try AdaScriptSystemDependencyValidator.validate([recursive])
        }
        let cycle = AdaScriptSystemDependencyDescription(dependencies: [.afterIfPresent("consumer")], identifier: "target", scheduler: .update)
        #expect(throws: AdaScriptError.invalidManifest("system dependency cycle: consumer -> target -> consumer")) {
            try AdaScriptSystemDependencyValidator.validate([consumer, cycle])
        }
    }

    @Test("Validates system dependency annotations")
    func validatesSystemDependencies() {
        #expect(throws: AdaScriptError.invalidManifest(
            "system 'consumer' depends on unknown system 'missing'"
        )) {
            try AdaScriptPlugin(source: """
            @after(id: "missing")
            @system(id: "consumer")
            class ConsumerSystem { func update(context) {} }
            """)
        }

        #expect(throws: AdaScriptError.invalidManifest(
            "systems 'consumer' and 'bootstrap' must use the same scheduler"
        )) {
            try AdaScriptPlugin(source: """
            @system(scheduler: "startup", id: "bootstrap")
            class BootstrapSystem { func update(context) {} }

            @after(id: "bootstrap")
            @system(id: "consumer")
            class ConsumerSystem { func update(context) {} }
            """)
        }

        #expect(throws: AdaScriptError.invalidManifest(
            "system 'recursive' cannot depend on itself"
        )) {
            try AdaScriptPlugin(source: """
            @before(id: "recursive")
            @system(id: "recursive")
            class RecursiveSystem { func update(context) {} }
            """)
        }

        #expect(throws: AdaScriptError.invalidManifest(
            "system dependency cycle: first -> second -> first"
        )) {
            try AdaScriptPlugin(source: """
            @after(id: "second")
            @system(id: "first")
            class FirstSystem { func update(context) {} }

            @after(id: "first")
            @system(id: "second")
            class SecondSystem { func update(context) {} }
            """)
        }
    }
}

@Component
private struct AnnotatedPosition {
    var value: Double
}

@Component
private struct AnnotatedVelocity {
    var value: Double
}

@Component
private struct AnnotatedMovable {}

@Component
private struct AnnotatedFrozen {}
