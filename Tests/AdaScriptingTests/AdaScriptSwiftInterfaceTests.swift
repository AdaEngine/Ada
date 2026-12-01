@testable import AdaApp
import AdaECS
import AdaInput
import AdaScene
import AdaScriptAOTFixture
import AdaScriptInterfaceFixturePlugin
import AdaScripting
import AdaUI
import Foundation
import GravityAOT
import Math
import Testing

@Suite("AdaScript Swift interface adapters", .serialized)
@MainActor
struct AdaScriptSwiftInterfaceTests {
    @Test func registeredPluginAndRealFractalNoise() async throws {
        let source = """
            @implements("fixture.score", id: "fixture.triple")
            class Triple {
                func points(combo: Int) -> Int {
                    assert(combo >= 0, "negative combo");
                    return combo * 100;
                }
            }

            @implements("math.noise-2d", id: "fixture.ramp")
            class Ramp {
                func sample(point: Vector2, frequency: Float) -> Float {
                    return point[0] * frequency;
                }
            }

            @implements("math.noise-2d", id: "fixture.failure")
            class Fails {
                func sample(point: Vector2, frequency: Float) -> Float {
                    assert(frequency < 0.2, "original sample failure");
                    return point[0] * frequency;
                }
            }
            """
        let app = AppWorlds(main: World(name: "Interface fixture"))
        InterfaceFixturePlugin().setup(in: app)
        let scripts = try AdaScriptPlugin(source: source)
        scripts.setup(in: app)
        let rule: any InterfaceFixtureScore = try scripts.makeInterface(InterfaceFixtureScoreAdaScript.descriptor, implementation: "fixture.triple")
        #expect(try rule.points(combo: 3) == 300)
        do {
            _ = try rule.points(combo: -1)
            Issue.record("Expected a throwing interface to forward the script failure.")
        } catch {
            #expect(error.localizedDescription.contains("negative combo"))
        }

        let ramp = try scripts.makeInterface(Noise2DAdaScript.descriptor, implementation: "fixture.ramp")
        await #expect(throws: (any Error).self) {
            try await scripts.reload(sources: [.init(path: "Invalid.ada", source: """
                @implements("math.noise-2d", id: "fixture.ramp")
                class Wrong { func sample(point: Vector2, frequency: Int) -> Float { return 0.0; } }
                """)], in: app)
        }
        let noise = FractalNoise(source: ramp, octaves: 3, frequency: 0.1)
        #expect(abs(noise.sample(at: Vector2(10, 4)) - 12.0 / 7.0) < 0.000001)

        let failure = try scripts.makeInterface(Noise2DAdaScript.descriptor, implementation: "fixture.failure")
        #expect(FractalNoise(source: failure, octaves: 3, frequency: 0.1).sample(at: Vector2(10, 4)).isNaN)
        #expect(String(describing: failure.firstFailure).contains("original sample failure"))
        #expect(ramp.firstFailure == nil)
        await withTaskGroup(of: Double.self) { tasks in
            for index in 1...8 {
                tasks.addTask { ramp.sample(at: Vector2(Float(index), 0), frequency: 0.5) }
            }
            var sum = 0.0
            for await value in tasks { sum += value }
            #expect(sum == 18)
        }
        #expect(ramp.sample(at: Vector2(.nan, 0), frequency: 1).isNaN)
        #expect(ramp.firstFailure == nil)
        scripts.destroy(for: app)
        #expect(ramp.sample(at: Vector2(10, 4), frequency: 0.1).isNaN)
        #expect(ramp.firstFailure != nil)
    }

    @Test func missingAndDuplicatePluginContractsCannotBind() throws {
        let source = """
            @implements("fixture.score", id: "fixture.scoring")
            class Score { func points(combo: Int) -> Int { return combo; } }
            """
        let descriptor = InterfaceFixtureScoreAdaScript.descriptor

        let missingApp = AppWorlds(main: World(name: "Missing Swift contract"))
        let missingModule = try AdaScriptPlugin(source: source)
        missingModule.setup(in: missingApp)
        #expect(missingModule.diagnostics.contains { $0.contains("fixture.score") })
        #expect(throws: AdaScriptInterfaceError.self) {
            try missingModule.makeInterface(descriptor, implementation: "fixture.scoring")
        }

        let duplicateApp = AppWorlds(main: World(name: "Duplicate Swift contract"))
        InterfaceFixturePlugin().setup(in: duplicateApp)
        InterfaceFixturePlugin().setup(in: duplicateApp)
        #expect(duplicateApp.adaScriptInterfaces.diagnostics.count == 1)
        let duplicateModule = try AdaScriptPlugin(source: source)
        duplicateModule.setup(in: duplicateApp)
        #expect(throws: AdaScriptInterfaceError.self) {
            try duplicateModule.makeInterface(descriptor, implementation: "fixture.scoring")
        }
    }

    @Test func nativeInterfacesAndUIActionsRunFromCompiledModule() async throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdaScriptAOTFixture/SwiftInterfaces.ada")
        let sources = [AdaScriptSource(path: path.lastPathComponent, source: try String(contentsOf: path, encoding: .utf8))]
        let pointer = try #require(ada_native_interfaces_get_module())
        let module = unsafe try NativeModule(module: pointer)
        let scripts = try AdaScriptNativePlugin(module: module, name: "Native interfaces", sources: sources)
        let world = World(name: "Native interface fixture")
        let app = AppWorlds(main: world)
        InputPlugin().setup(in: app)
        ScriptableObjectPlugin().setup(in: app)
        InterfaceFixturePlugin().setup(in: app)
        scripts.setup(in: app)
        #expect(scripts.diagnostics.isEmpty)

        let rule = try scripts.makeInterface(InterfaceFixtureScoreAdaScript.descriptor, implementation: "fixture.native-score")
        #expect(try rule.points(combo: 3) == 300)
        let noise = try scripts.makeInterface(Noise2DAdaScript.descriptor, implementation: "fixture.native-ramp")
        #expect(abs(FractalNoise(source: noise, octaves: 3, frequency: 0.1).sample(at: Vector2(10, 4)) - 12.0 / 7.0) < 0.000001)
        #expect(noise.firstFailure == nil)
        let broken = try scripts.makeInterface(Noise2DAdaScript.descriptor, implementation: "fixture.native-failure")
        #expect(FractalNoise(source: broken, octaves: 3, frequency: 0.1).sample(at: Vector2(10, 4)).isNaN)
        #expect(broken.firstFailure?.localizedDescription.contains("fixture.native-failure.sample") == true)

        let id = "fixture.native-actions"
        let script = try ScriptableObjectRegistry.make(named: id)
        let ui = UIComponent(source: .init(scriptActions: [
            "activate": .init(script: id, method: "activate"), "edit": .init(script: id, method: "edit")
        ]))
        world.spawn { ScriptableComponents(scripts: [script]); ui }
        await world.runScheduler(.update)
        ui.scriptBindingContext?.perform("activate")
        ui.scriptBindingContext?.perform("edit", arguments: ["inserted": .string("?")])
        await world.runScheduler(.update)
        #expect(script.readExportedField("activations") == .int(1))
        #expect(script.readExportedField("value") == .string("?"))
        #expect(ui.scriptBindingContext?.diagnostics.map(\.message) == [])
    }
}
