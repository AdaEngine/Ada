#if canImport(GravityAOT)
import AdaApp
@_spi(Scripting) import AdaECS
import AdaInput
import AdaScene
import AdaScriptAOTFixture
@_spi(Scripting) @testable import AdaScripting
import AdaTransform
import Foundation
import GravityAOT
import Testing

@Suite("AdaScript lifetime owners", .serialized)
@MainActor
struct AdaScriptLifetimeHostTests {
    private func source() throws -> String {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdaScriptAOTFixture/Lifetime.ada")
        return try String(contentsOf: path, encoding: .utf8)
    }

    private func module() throws -> NativeModule {
        let pointer = try #require(ada_native_lifetime_get_module())
        return unsafe try NativeModule(module: pointer)
    }

    @Test func incompatibleModule() throws {
        let pointer = try #require(ada_native_lifetime_get_module())
        var old = unsafe pointer.pointee
        old.abi_version -= 1
        #expect(throws: NativeRuntimeError.self) {
            _ = unsafe try NativeModule(module: &old)
        }
        var incomplete = unsafe pointer.pointee
        incomplete.contract_version = 0
        #expect(throws: NativeRuntimeError.self) {
            _ = unsafe try NativeModule(module: &incomplete)
        }
    }

    @Test(arguments: [false, true])
    func scoresAcrossStepsAndInstallations(native: Bool) async throws {
        let world = World(name: "Lifetime game")
        world.addSchedulers(.fixedUpdate)
        let app = AppWorlds(main: world)
        TransformPlugin().setup(in: app)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.insertResource(DeltaTime(deltaTime: 0))
        navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        let vm = native ? nil : try AdaScriptPlugin(source: source(), name: "Lifetime game")
        let compiled = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime game") : nil
        vm?.setup(in: app)
        compiled?.setup(in: app)
        func diagnostics() -> [String] { vm?.diagnostics ?? compiled?.diagnostics ?? ["No active backend"] }
        try #require(diagnostics().isEmpty)
        let data = try #require(world.runtimeComponentDescriptor(named: "LifetimeReport"))
        let report = RuntimeComponentPayload(
            componentID: data.componentID,
            stableID: data.stableID,
            values: [.int(0), .int(0), .int(0), .int(0)]
        )
        let entity = world.spawn { report }
        func read(_ name: String) throws -> Int {
            let field = try #require(data.fields.first { $0.key == name })
            let value = world.readComponentField(component: data.componentID, entity: entity.id, field: field)
            guard case .int(let amount) = value else { throw SceneNavigationError.noCurrentScene }
            return amount
        }
        navigator.setSceneLoader { _ in throw SceneNavigationError.noCurrentScene }
        for (index, expected) in [(2, 10, 10, 1), (0, 0, 10, 2), (1, 5, 15, 3), (1, 5, 20, 4), (1, 5, 5, 1), (8, 40, 45, 2)].enumerated() {
            if index == 3 {
                await #expect(throws: (any Error).self) { try await navigator.replaceScene(with: "missing") }
            }
            await world.withSimulationFrame {
                for _ in 0..<expected.0 { await world.runScheduler(.fixedUpdate, deltaTime: 0) }
                if index == 4 {
                    navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
                }
                await world.runScheduler(.postUpdate, deltaTime: 0)
            }
            #expect(diagnostics().isEmpty)
            #expect(try read("damage") == expected.1)
            #expect(try read("points") == expected.2)
            #expect(try read("calls") == expected.3)
            #expect(try read("score") == 10)
        }
        vm?.destroy(for: app)
        compiled?.destroy(for: app)
        world.removeResource(SceneNavigator.self)
    }

    private struct Board {
        let app: AppWorlds
        let navigator: SceneNavigator
        let report: RuntimeComponentDescriptor
        let id: Entity.ID

        @MainActor
        init(vm: AdaScriptPlugin?, native: AdaScriptNativePlugin?) throws {
            let world = World(name: "Same name")
            world.addSchedulers(.fixedUpdate)
            let app = AppWorlds(main: world)
            self.app = app
            TransformPlugin().setup(in: app)
            let navigator = SceneNavigator(world: world)
            self.navigator = navigator
            world.insertResource(navigator)
            world.insertResource(DeltaTime(deltaTime: 0))
            navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
            vm?.setup(in: app)
            native?.setup(in: app)
            let data = try #require(world.runtimeComponentDescriptor(named: "LifetimeReport"))
            report = data
            let payload = RuntimeComponentPayload(
                componentID: data.componentID,
                stableID: data.stableID,
                values: [.int(0), .int(0), .int(0), .int(0)]
            )
            id = world.spawn { payload }.id
            world.flush()
        }

        @MainActor
        func step(_ ticks: Int) async {
            let world = app.main
            await world.withSimulationFrame {
                for _ in 0..<ticks { await world.runScheduler(.fixedUpdate, deltaTime: 0) }
                await world.runScheduler(.postUpdate, deltaTime: 0)
            }
        }

        @MainActor
        func read(_ name: String) throws -> Int {
            let field = try #require(report.fields.first { $0.key == name })
            let value = app.main.readComponentField(component: report.componentID, entity: id, field: field)
            guard case .int(let amount) = value else { throw SceneNavigationError.noCurrentScene }
            return amount
        }
    }

    @Test(arguments: [false, true])
    func interleavedWorlds(native: Bool) async throws {
        let vm = native ? nil : try AdaScriptPlugin(source: source(), name: "Lifetime")
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        let a = try Board(vm: vm, native: plugin)
        let b = try Board(vm: vm, native: plugin)
        func statistics() -> [String: Int] { vm?.lifetimeStatistics ?? plugin?.lifetimeStatistics ?? [:] }
        let parent = AppWorlds(main: World())
        let key = AppWorldName(rawValue: "Second")
        parent.addSubworld(b.app, by: key)
        #expect(statistics()["frames"] == 0)
        await a.app.main.withSimulationFrame {
            await a.app.main.runScheduler(.fixedUpdate, deltaTime: 0)
            await b.step(2)
            await a.app.main.runScheduler(.postUpdate, deltaTime: 0)
        }
        #expect(try a.read("points") == 5)
        #expect(try b.read("points") == 10)
        #expect(statistics()["frames"] == 2)
        #expect(statistics()["frameLive"] == 0)
        #expect(statistics()["roots"] == 4)
        a.navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        await a.step(0)
        await b.step(1)
        #expect(try a.read("calls") == 1)
        #expect(try b.read("calls") == 2)
        #expect(try b.read("points") == 15)
        #expect(statistics()["scenes"] == 1)
        parent.removeSubworld(by: key)
        #expect(statistics()["scenes"] == 2)
        #expect(statistics()["roots"] == 2)
        parent.addSubworld(b.app, by: key)
        await b.step(0)
        #expect(try b.read("points") == 0)
        #expect(try b.read("calls") == 1)
        #expect(vm?.diagnostics.isEmpty ?? plugin?.diagnostics.isEmpty ?? false)
        vm?.destroy(for: a.app)
        plugin?.destroy(for: a.app)
        #expect(statistics()["scenes"] == 4)
        #expect(statistics()["frames"] == 5)
        #expect(statistics()["roots"] == 0)
        #expect(statistics()["live"] == 0)
        #expect(statistics()["reserved"] == 0)
        #expect((statistics()["peak"] ?? 0) > 0)
    }

    @Test func candidateActivation() async throws {
        let script = try source()
        let plugin = try AdaScriptPlugin(source: script, name: "Lifetime")
        let board = try Board(vm: plugin, native: nil)
        await board.step(1)
        let before = plugin.lifetimeStatistics
        let invalid = script + "\nfunc broken(x: @borrow [Int]) -> [Int] { return x; }"
        await #expect(throws: (any Error).self) {
            try await plugin.reload(sources: [.init(path: "Main.ada", source: invalid)], in: board.app)
        }
        #expect(plugin.lifetimeStatistics == before)
        await board.step(1)
        #expect(try board.read("points") == 10)
        #expect(try board.read("calls") == 2)
        try await plugin.reload(sources: [.init(path: "Main.ada", source: script)], in: board.app)
        #expect(plugin.lifetimeStatistics["reserved"] == 0)
        await board.step(1)
        #expect(try board.read("points") == 5)
        #expect(try board.read("calls") == 1)
        #expect(plugin.diagnostics.isEmpty)
        plugin.destroy(for: board.app)
    }

    @Test func restrictedProfileSupportsRegions() async throws {
        let script = try source()
        let candidate = Result {
            try AdaScriptPlugin(
                sources: [.init(path: "Game.ada", source: script)], name: "Restricted", communityPolicy: .gameplay
            )
        }
        #expect(throws: Never.self) { try candidate.get() }
        guard case let .success(plugin) = candidate else {
            return
        }
        let board = try Board(vm: plugin, native: nil)
        await board.step(2)
        #expect(plugin.diagnostics.isEmpty)
        #expect(try board.read("points") == 10)
        #expect(try board.read("score") == 10)
        #expect(plugin.lifetimeStatistics["frameLive"] == 0)
        plugin.destroy(for: board.app)
        #expect(plugin.lifetimeStatistics["reserved"] == 0)
        #expect(throws: (any Error).self) {
            _ = try AdaScriptPlugin(
                sources: [.init(path: "Game.ada", source: script + "\nfunc prohibited() { return System; }")],
                name: "Restricted",
                communityPolicy: .gameplay
            )
        }
    }

    @Test(arguments: [false, true])
    func nestedRowsAndEarlyExit(native: Bool) async throws {
        let vm = native ? nil : try AdaScriptPlugin(source: source(), name: "Lifetime")
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        let board = try Board(vm: vm, native: plugin)
        let world = board.app.main
        let report = board.report
        let score = try #require(report.fields.first { $0.key == "score" })
        let points = try #require(report.fields.first { $0.key == "points" })
        let calls = try #require(report.fields.first { $0.key == "calls" })
        try #require(world.writeComponentField(component: report.componentID, entity: board.id, field: score, value: .int(11)))
        let payload = RuntimeComponentPayload(
            componentID: report.componentID, stableID: report.stableID, values: [.int(0), .int(0), .int(0), .int(19)]
        )
        let other = world.spawn { payload }
        world.flush()
        await world.runScheduler(.update)
        #expect(vm?.diagnostics.isEmpty ?? plugin?.diagnostics.isEmpty ?? false)
        #expect(try board.read("points") == 11)
        #expect(try board.read("calls") == 1)
        #expect(world.readComponentField(component: report.componentID, entity: other.id, field: points) == .int(19))
        #expect(world.readComponentField(component: report.componentID, entity: other.id, field: calls) == .int(1))
        vm?.destroy(for: board.app)
        plugin?.destroy(for: board.app)
    }

    @Test(arguments: [false, true])
    func scopedFailureIsLocal(native: Bool) async throws {
        let world = World(name: "Room")
        world.insertResource(DeltaTime(deltaTime: 0))
        let app = AppWorlds(main: world)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        let script = try source()
        let vm = native ? nil : try AdaScriptPlugin(sources: [.init(path: "Lifetime.ada", source: script)], name: "Lifetime")
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        vm?.setup(in: app)
        plugin?.setup(in: app)
        func diagnostics() -> [String] { vm?.diagnostics ?? plugin?.diagnostics ?? [] }
        func stats() -> [String: Int] { vm?.lifetimeStatistics ?? plugin?.lifetimeStatistics ?? [:] }
        func span(_ line: String, _ operation: String) throws -> String {
            let lines = script.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let index = try #require(lines.firstIndex { $0.contains(line) })
            let text = String(lines[index])
            let position = try #require(text.range(of: operation))
            let start = text[..<position.lowerBound].utf16.count + 1
            return "Lifetime.ada:\(index + 1):\(start)-\(index + 1):\(start + operation.utf16.count)"
        }
        try #require(diagnostics().isEmpty)
        let report = try #require(world.runtimeComponentDescriptor(named: "LifetimeReport"))
        let data = RuntimeComponentPayload(
            componentID: report.componentID, stableID: report.stableID, values: [.int(1), .int(0), .int(0), .int(9)]
        )
        let entity = world.spawn { data }
        world.flush()
        let calls = try #require(report.fields.first { $0.key == "calls" })
        let points = try #require(report.fields.first { $0.key == "points" })
        let mode = try #require(report.fields.first { $0.key == "damage" })
        await world.runScheduler(.update)
        #expect(diagnostics().contains {
            $0.contains("lifetime.unavailable") && $0.contains("@scene") &&
                $0.contains("Room") && $0.contains("lifetime.probe")
        })
        let create = try span("@scene var data", "[1]")
        #expect(diagnostics().last?.contains(create + " create list") == true, "\(diagnostics())")
        #expect(diagnostics().last?.contains("'data' declared at Lifetime.ada:") == true)
        #expect(stats()["reserved"] == 0)
        #expect(world.getEntities().count == 1)
        #expect(world.readComponentField(component: report.componentID, entity: entity.id, field: calls) == .int(1))
        navigator.installInitialScene(Scene(name: "live")) { Scene(name: "live") }
        let initialCount = world.getEntities().count
        let errors = diagnostics().count
        func retry() {
            vm?.retryLifetimeSystem("lifetime.probe", in: world)
            plugin?.retryLifetimeSystem("lifetime.probe", in: world)
        }
        await world.runScheduler(.update)
        #expect(world.readComponentField(component: report.componentID, entity: entity.id, field: calls) == .int(1))
        #expect(world.getEntities().count == initialCount)
        retry()
        await world.runScheduler(.update)
        #expect(diagnostics().count == errors)
        #expect(world.getEntities().count == initialCount + 1)
        #expect(world.readComponentField(component: report.componentID, entity: entity.id, field: points) == .int(10))
        try #require(world.writeComponentField(component: report.componentID, entity: entity.id, field: mode, value: .int(2)))
        await world.runScheduler(.update)
        #expect(diagnostics().count == errors + 1)
        #expect(diagnostics().last?.contains("lifetime.bounds") == true)
        let pop = try span("empty.pop()", "pop()")
        #expect(diagnostics().last?.contains(pop + " pop") == true, "\(diagnostics())")
        #expect(diagnostics().last?.contains("'empty' declared at Lifetime.ada:") == true)
        #expect(world.getEntities().count == initialCount + 1)
        #expect(stats()["frameLive"] == 0)
        try #require(world.writeComponentField(component: report.componentID, entity: entity.id, field: mode, value: .int(0)))
        retry()
        await world.runScheduler(.update)
        #expect(world.readComponentField(component: report.componentID, entity: entity.id, field: calls) == .int(4))
        vm?.destroy(for: app)
        plugin?.destroy(for: app)
        #expect(stats()["live"] == 0)
        #expect(stats()["reserved"] == 0)
    }

    @Test(arguments: [false, true])
    func attachmentRetirement(native: Bool) async throws {
        let world = World(name: "Room")
        let app = AppWorlds(main: world)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.insertResource(DeltaTime(deltaTime: 0))
        navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        InputPlugin().setup(in: app)
        let input = try #require(world.getResource(Input.self))
        let identifier = "lifetime.tracker"
        let schema = AdaScriptObjectSchema(
            identifier: identifier, className: "LifetimeTracker", version: 1, aliases: [], fields: ["score": .int(0)]
        )
        let catalog = native ? nil : try AdaScriptObjectCatalog(
            schemas: [schema], sources: [.init(path: "Lifetime.ada", source: source())]
        )
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        plugin?.setup(in: app)
        defer { plugin?.destroy(for: app) }
        let descriptor = try #require(catalog?.descriptors.first ?? ScriptableObjectRegistry.descriptor(named: identifier))
        let first = descriptor.make()
        let second = descriptor.make()
        let entity = world.spawn {}
        world.flush()
        let context = ScriptableObjectContext(
            entity: entity, world: world, commands: Commands(from: world), input: input, deltaTime: 0
        )
        await world.withSimulationFrame {
            first.ready(context: context)
            first.update(context: context)
            second.ready(context: context)
        }
        let errors = catalog?.diagnostics ?? plugin?.diagnostics ?? []
        try #require(errors.isEmpty)
        #expect(first.readExportedField("score") == .int(2))
        #expect(second.readExportedField("score") == .int(1))
        second.destroy(context: context)
        #expect(second.readExportedField("score") == .int(101))
        if let plugin { #expect(plugin.lifetimeStatistics["roots"] == 1) }
        navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        await world.withSimulationFrame {
            first.update(context: context)
            first.destroy(context: context)
        }
        #expect(first.readExportedField("score") == .int(2))
        if let plugin { #expect(plugin.lifetimeStatistics["live"] == 0) }
        let current = descriptor.make()
        let liveContext = ScriptableObjectContext(
            entity: entity, world: world, commands: Commands(from: world), input: input, deltaTime: 0
        )
        current.ready(context: liveContext)
        #expect(current.readExportedField("score") == .int(1))
        current.destroy(context: liveContext)
        #expect(current.readExportedField("score") == .int(101))
        if let plugin { #expect(plugin.lifetimeStatistics["roots"] == 0) }

        // The update system detects a removed component on its next pass.
        // A scene replacement can be committed before that pass.
        ScriptableObjectPlugin().setup(in: app)
        let delayed = descriptor.make()
        let attached = world.spawn { ScriptableComponents(scripts: [delayed]) }
        await world.runScheduler(.update)
        #expect(delayed.readExportedField("score") == .int(2))
        world.remove(ScriptableComponents.self, from: attached.id)
        navigator.installInitialScene(Scene(name: "Next")) { Scene(name: "Next") }
        await world.runScheduler(.update)
        #expect(delayed.readExportedField("score") == .int(2))
        if let plugin { #expect(plugin.lifetimeStatistics["live"] == 0) }
    }

    @Test(arguments: [false, true])
    func timeLimitRetiresOneFrame(native: Bool) async throws {
        let vm = native ? nil : try AdaScriptPlugin(
            sources: [.init(path: "Game.ada", source: source())],
            name: "Lifetime",
            communityPolicy: .init(maximumCheckpoints: 400, maximumCallbackSeconds: 30)
        )
        let pointer = try #require(ada_native_lifetime_get_module())
        let module = unsafe try native ? NativeModule(module: pointer, fuelPerCall: 400) : nil
        let plugin = try module.map { try AdaScriptNativePlugin(module: $0, name: "Lifetime") }
        let a = try Board(vm: vm, native: plugin)
        let b = try Board(vm: vm, native: plugin)
        let world = a.app.main
        func diagnostics() -> [String] { vm?.diagnostics ?? plugin?.diagnostics ?? [] }
        func stats() -> [String: Int] { vm?.lifetimeStatistics ?? plugin?.lifetimeStatistics ?? [:] }

        let mode = try #require(a.report.fields.first { $0.key == "damage" })
        try #require(world.writeComponentField(component: a.report.componentID, entity: a.id, field: mode, value: .int(3)))
        let count = world.getEntities().count
        try #require(diagnostics().isEmpty)
        await world.runScheduler(.update)
        #expect(diagnostics().count == 1)
        #expect(diagnostics().first?.contains("lifetime.probe") == true)
        #expect(diagnostics().first?.lowercased().contains("limit") == true)
        #expect(try a.read("calls") == 1)
        #expect(try a.read("points") == 0)
        #expect(world.getEntities().count == count)
        #expect(stats()["frames"] == 1)
        #expect(stats()["frameLive"] == 0)
        #expect((stats()["peak"] ?? 0) > 0)

        await b.app.main.runScheduler(.update)
        #expect(try b.read("calls") == 1)
        await a.step(1)
        #expect(try a.read("points") == 5)
        #expect(diagnostics().count == 1)
        vm?.destroy(for: a.app)
        plugin?.destroy(for: a.app)
        #expect(stats()["live"] == 0)
        #expect(stats()["roots"] == 0)
        #expect(stats()["reserved"] == 0)
    }

    @Test(arguments: [false, true])
    func isolatedAttachmentFault(native: Bool) async throws {
        let world = World(name: "Room")
        let app = AppWorlds(main: world)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.insertResource(DeltaTime(deltaTime: 0))
        navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        InputPlugin().setup(in: app)
        let input = try #require(world.getResource(Input.self))
        let identifier = "lifetime.tracker"
        let schema = AdaScriptObjectSchema(
            identifier: identifier, className: "LifetimeTracker", version: 1, aliases: [], fields: ["score": .int(0)]
        )
        let catalog = native ? nil : try AdaScriptObjectCatalog(
            schemas: [schema], sources: [.init(path: "Lifetime.ada", source: source())], communityPolicy: .gameplay
        )
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        plugin?.setup(in: app)
        defer { plugin?.destroy(for: app) }
        let descriptor = try #require(catalog?.descriptors.first ?? ScriptableObjectRegistry.descriptor(named: identifier))
        let bad = descriptor.make()
        let healthy = descriptor.make()
        let entity = world.spawn {}
        world.flush()
        let context = ScriptableObjectContext(
            entity: entity, world: world, commands: Commands(from: world), input: input, deltaTime: 0
        )
        func errors() -> [String] { catalog?.diagnostics ?? plugin?.diagnostics ?? [] }
        bad.ready(context: context)
        healthy.ready(context: context)
        try #require(errors().isEmpty)
        try #require(bad.writeExportedField("score", value: .int(-1)))
        await world.withSimulationFrame {
            bad.update(context: context)
            healthy.update(context: context)
        }
        #expect(errors().count == 1)
        #expect(errors().first?.contains("lifetime.bounds") == true)
        #expect(healthy.readExportedField("score") == .int(2))
        let fresh = descriptor.make()
        await world.withSimulationFrame {
            bad.update(context: context)
            healthy.update(context: context)
            fresh.ready(context: context)
        }
        #expect(errors().count == 1)
        #expect(healthy.readExportedField("score") == .int(3))
        #expect(fresh.readExportedField("score") == .int(1))
        bad.destroy(context: context)
        healthy.destroy(context: context)
        fresh.destroy(context: context)
        #expect(bad.readExportedField("score") == .int(-1))
        #expect(healthy.readExportedField("score") == .int(103))
        if let plugin { #expect(plugin.lifetimeStatistics["roots"] == 0) }
    }

    @Test func regeneratedInterfaceKeepsVectorBridge() throws {
        let pointer = try #require(ada_native_interfaces_get_module())
        let module = unsafe try NativeModule(module: pointer)
        let ramp = try module.makeInstance(type: "NativeRamp")
        func sample(_ vector: [NativeValue]) throws -> Double? {
            let value = try module.invoke(ramp, method: "sample", arguments: [.list(vector), .double(0.5)])
            guard case .double(let result) = value else {
                return nil
            }
            return result
        }
        let result = try? sample([.double(10), .double(4)])
        #expect(result == 5)
        for invalid: [NativeValue] in [[.double(10)], [.double(10), .double(4), .double(3)], [.double(10), .boolean(true)]] {
            #expect(throws: NativeRuntimeError.self) { try sample(invalid) }
        }
        #expect(try sample([.integer(10), .double(4)]) == 5)
    }

    @Test(arguments: [false, true], [false, true])
    func callbacksAcrossResumptions(native: Bool, removeWorld: Bool) async throws {
        let vm = native ? nil : try AdaScriptPlugin(source: source(), name: "Lifetime")
        let plugin = native ? try AdaScriptNativePlugin(module: module(), name: "Lifetime") : nil
        let a = try Board(vm: vm, native: plugin)
        let b = try Board(vm: vm, native: plugin)
        defer { vm?.destroy(for: a.app); plugin?.destroy(for: a.app) }
        func request(_ board: Board, _ mode: Int) throws {
            let field = try #require(board.report.fields.first { $0.key == "damage" })
            try #require(board.app.main.writeComponentField(
                component: board.report.componentID, entity: board.id, field: field, value: .int(mode)
            ))
        }

        let parent = AppWorlds(main: World())
        let key = AppWorldName(rawValue: "First")
        parent.addSubworld(a.app, by: key)
        for board in [a, b] {
            try request(board, 4)
            await board.app.main.runScheduler(.update)
            #expect(try board.read("points") == 0)
            try request(board, 5)
        }
        // Native Tasks.start can run synchronously to the first suspension.
        // Retire before either scheduler can complete its next-frame wait.
        // Retiring one owner must leave the other world's task pending.
        if removeWorld {
            parent.removeSubworld(by: key)
            parent.addSubworld(a.app, by: key)
        } else {
            a.navigator.installInitialScene(Scene(name: "Level")) { Scene(name: "Level") }
        }
        for board in [a, b] {
            for _ in 0..<4 { await board.app.main.runScheduler(.update) }
        }
        let diagnostics = vm?.diagnostics ?? plugin?.diagnostics ?? ["missing plugin"]
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        #expect(try a.read("points") == 0)
        #expect(try b.read("points") == 12)
        #expect((vm?.lifetimeStatistics ?? plugin?.lifetimeStatistics)?["frameLive"] == 0)
    }
}
#endif
