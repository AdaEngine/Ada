import AdaApp
import AdaECS
import AdaScene
import AdaScripting
import Testing

@Component
private struct LifetimeMarker {}

@MainActor
@Suite(.serialized)
struct AdaScriptWorldLifetimeTests {
    private final class Observation {
        weak var world: World?
        weak var navigator: SceneNavigator?
    }

    @Test(arguments: [false, true])
    func expiredCapabilitiesDoNotKeepAStoppedWorldAlive(exclusive: Bool) async throws {
        LifetimeMarker.registerComponent()
        let declaration = exclusive ? "@exclusiveWorld" : "@access(read: [LifetimeMarker])"
        let lateAccess = exclusive ? "saved.despawnImmediate(0);" : #"saved.has(0, "LifetimeMarker");"#
        let plugin = try AdaScriptPlugin(
            source: """
            @system(id: "lifetime.update")
            \(declaration)
            class Holder {
                var saved;
                func update(context) {
                    if (saved != null) { \(lateAccess) }
                    saved = context.world;
                }
            }
            """,
            name: "Lifetime"
        )
        let observation = Observation()
        await runTwoFrames(plugin, observation)
        // The script still owns the expired handle. The simulation has stopped.
        #expect(observation.world == nil)
        #expect(plugin.diagnostics == ["World capability is no longer valid"])
    }

    enum Binding: CaseIterable {
        case world
        case query
        case resource
    }

    @Test(arguments: Binding.allCases)
    func stoppedModuleReleasesSceneNavigation(binding: Binding) async throws {
        let observation = Observation()
        try await runModule(binding: binding, observation: observation)
        #expect(observation.world == nil)
        #expect(observation.navigator == nil)
    }

    private func runModule(binding: Binding, observation: Observation) async throws {
        LifetimeMarker.registerComponent()
        let property: String
        let visit: String
        switch binding {
        case .world:
            property = ""
            visit = "saved = context.world;"
        case .query:
            property = "@query(LifetimeMarker) var rows;"
            visit = "for (var row in rows) { saved = row.id; }"
        case .resource:
            property = "@res var counter: LifetimeCounter;"
            visit = "counter.value += 1;"
        }
        let plugin = try AdaScriptPlugin(
            source: """
            @resource(id: "lifetime.counter")
            struct LifetimeCounter { @export var value = 2; }

            @system(id: "lifetime.navigation")
            class Holder {
                var saved;
                \(property)
                func update(context) {
                    \(visit)
                }
            }
            """,
            name: "LifetimeNavigation"
        )
        let world = World()
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.spawn { LifetimeMarker() }
        observation.world = world
        observation.navigator = navigator
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.isEmpty)
    }

    private func runTwoFrames(_ plugin: AdaScriptPlugin, _ observation: Observation) async {
        let world = World()
        observation.world = world
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        await world.runScheduler(.update)
    }
}
