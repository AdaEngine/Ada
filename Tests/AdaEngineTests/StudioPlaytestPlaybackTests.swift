@_spi(AdaEngine) @testable import AdaApp
import AdaECS
import Testing

@MainActor
@Suite
struct StudioPlaytestPlaybackTests {
    @Test
    func speedAndPauseControlOneRuntimeWithoutChangingItsFixedIntegrationStep() async throws {
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin())
        app.insertResource(PlaytestFixedTicks())
        try await app.build()
        app.addSystem(PlaytestCountFixedTicks.self, on: .fixedUpdate)
        var framesPrepared: [Float] = []
        var inputsPrepared = 0
        var simulationTimes: [Double] = []
        app.preparePlaytestInput = { _ in inputsPrepared += 1 }
        app.prepareSceneViewFrame = { world in
            #expect(inputsPrepared == framesPrepared.count + 1)
            framesPrepared.append(world.getResource(DeltaTime.self)?.deltaTime ?? -1)
        }
        app.onPlaytestSimulationMeasured = { simulationTimes.append($0) }
        let frameInterval = 1.0 / 60
        let fixedStep = Float(frameInterval)
        let doubleStep = 2 * fixedStep

        app.setPlaytestSimulation(paused: false, speed: 0.5)
        try await app.update(preparing: nil, playtestTimestamp: 10)
        try await app.update(preparing: nil, playtestTimestamp: 10 + 2 * frameInterval)
        #expect(app.main.getResource(DeltaTime.self)?.deltaTime == fixedStep)
        #expect(app.main.getResource(PlaytestFixedTicks.self)?.deltas == [fixedStep])

        app.setPlaytestSimulation(paused: true, speed: 2)
        try await app.update(preparing: nil, playtestTimestamp: 110)
        #expect(simulationTimes.count == 2)
        #expect(framesPrepared == [0, fixedStep, 0])

        app.requestPlaytestSimulationStep()
        try await app.update(preparing: nil, playtestTimestamp: 120)
        try await app.update(preparing: nil, playtestTimestamp: 130)
        #expect(simulationTimes.count == 3)
        #expect(app.main.getResource(PlaytestFixedTicks.self)?.deltas == [fixedStep, fixedStep])
        #expect(framesPrepared == [0, fixedStep, 0, fixedStep, 0])

        app.setPlaytestSimulation(paused: false, speed: 2)
        try await app.update(preparing: nil, playtestTimestamp: 140)
        #expect(app.main.getResource(DeltaTime.self)?.deltaTime == 0)
        try await app.update(preparing: nil, playtestTimestamp: 140 + frameInterval)
        #expect(app.main.getResource(DeltaTime.self)?.deltaTime == doubleStep)
        #expect(app.main.getResource(PlaytestFixedTicks.self)?.deltas == Array(repeating: fixedStep, count: 4))

        app.insertResource(SimulationControl(mode: .paused, reason: "Game"))
        app.setPlaytestSimulation(paused: true, speed: 1)
        app.requestPlaytestSimulationStep()
        try await app.update(preparing: nil, playtestTimestamp: 150)
        app.setPlaytestSimulation(paused: false, speed: 1)
        try await app.update(preparing: nil, playtestTimestamp: 160)
        #expect(simulationTimes.count == 5)
        #expect(simulationTimes.allSatisfy { $0.isFinite && $0 >= 0 })
        let expectedFrames: [Float] = [0, fixedStep, 0, fixedStep, 0, 0, doubleStep, 0, 0]
        #expect(framesPrepared == expectedFrames)
        #expect(app.main.getResource(SimulationControl.self)?.reason == "Game")
    }
}

private struct PlaytestFixedTicks: Resource {
    var deltas: [Float] = []
}

@PlainSystem
struct PlaytestCountFixedTicks {
    @ResMut<PlaytestFixedTicks> private var ticks
    @Res<DeltaTime> private var time

    init(world _: World) {}

    func update(context _: UpdateContext) { ticks.deltas.append(time.deltaTime) }
}
