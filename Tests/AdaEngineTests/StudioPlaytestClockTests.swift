@testable import AdaApp
import AdaECS
import Testing

@MainActor
@Suite
struct StudioPlaytestClockTests {
    @Test
    func pausedStepAdvancesOneVariableAndOneFixedUpdate() async throws {
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin())
        app.insertResource(SimulationControl(mode: .paused, pendingStepCount: 1))
        app.insertResource(StudioPlaytestTickLog())
        try await app.build()
        app.addSystem(StudioPlaytestVariableTick.self, on: .update)
        app.addSystem(StudioPlaytestFixedTick.self, on: .fixedUpdate)

        try await app.update()
        try await app.update()

        let log = try #require(app.main.getResource(StudioPlaytestTickLog.self))
        #expect(log.variable == [1 / 60])
        #expect(log.fixed == [1 / 60])
        #expect(app.main.getResource(SimulationControl.self)?.mode == .paused)
    }
}

private struct StudioPlaytestTickLog: Resource {
    var variable: [Float] = []
    var fixed: [Float] = []
}

@PlainSystem
struct StudioPlaytestVariableTick {
    @ResMut<StudioPlaytestTickLog> private var log
    @Res<DeltaTime> private var time

    init(world _: World) {}

    func update(context _: UpdateContext) { log.variable.append(time.deltaTime) }
}

@PlainSystem
struct StudioPlaytestFixedTick {
    @ResMut<StudioPlaytestTickLog> private var log
    @Res<DeltaTime> private var time

    init(world _: World) {}

    func update(context _: UpdateContext) { log.fixed.append(time.deltaTime) }
}
