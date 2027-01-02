import AdaApp
import AdaECS
import AdaScene
import Testing

@MainActor
@Suite("Scene navigation lifetime", .serialized)
struct SceneNavigatorLifetimeTests {
    private final class Payload: Resource {}

    @Test("Dropping a Play world releases its navigator and the other scene resources")
    func releasesClosedWorld() throws {
        weak var previousWorld: World?
        weak var previousNavigator: SceneNavigator?
        weak var previousPayload: Payload?
        func play() throws {
            let world = World(name: "SceneView")
            let payload = Payload()
            world.insertResource(payload)
            let navigator = try install(in: world)
            previousWorld = world
            previousNavigator = navigator
            previousPayload = payload
        }
        try play()
        #expect(previousWorld == nil)
        #expect(previousNavigator == nil)
        #expect(previousPayload == nil)
    }

    @Test("A prepared replacement must not wait for a frame after the Play world is gone")
    func cancelsPendingInstallation() async throws {
        var owner: World? = World(name: "SceneView")
        weak var previousWorld: World?
        previousWorld = owner
        let navigator = try install(in: #require(owner))
        var cancelled = false
        let request = Task { @MainActor in
            do {
                try await navigator.reloadScene()
            } catch is CancellationError {
                cancelled = true
            }
        }
        for _ in 0..<5000 where navigator.loadingProgress.stage != "installing" {
            await Task.yield()
        }
        try #require(navigator.loadingProgress.stage == "installing")
        owner = nil
        // A leaking implementation can still run the frame. Let it finish the request
        // so the test reports the ownership failure without leaving a suspended task.
        await previousWorld?.runScheduler(.postUpdate)
        for _ in 0..<5000 where !cancelled { await Task.yield() }
        #expect(previousWorld == nil)
        try #require(cancelled)
        try await request.value
        #expect(!navigator.requestReloadScene())
        await #expect(throws: CancellationError.self) {
            try await navigator.replaceScene(with: "@res://Scenes/Next.ascn")
        }
    }

    @Test("Dropping a world cancels its waiter even while the scene loader is suspended")
    func cancelsDuringLoad() async throws {
        var owner: World? = World(name: "SceneView")
        weak var previousWorld: World?
        previousWorld = owner
        let navigator = try install(in: #require(owner))
        let started = AsyncStream<Void>.makeStream()
        let resume = AsyncStream<Void>.makeStream()
        navigator.setSceneLoader { _ in
            started.continuation.yield()
            for await _ in resume.stream { break }
            return await MainActor.run { Scene(name: "Late") }
        }
        var cancelled = false
        let request = Task { @MainActor in
            do {
                try await navigator.replaceScene(with: "late")
            } catch is CancellationError {
                cancelled = true
            }
        }
        for await _ in started.stream { break }
        owner = nil
        for _ in 0..<5000 where !cancelled { await Task.yield() }
        #expect(previousWorld == nil)
        #expect(cancelled)
        resume.continuation.finish()
        // Clean up a failed reproduction even if the old world was retained.
        if let previousWorld {
            for _ in 0..<5000 where navigator.loadingProgress.stage != "installing" {
                await Task.yield()
            }
            await previousWorld.runScheduler(.postUpdate)
        }
        try #require(cancelled)
        try await request.value
    }

    @Test("A newer queued installation completes the displaced waiter exactly once")
    func supersedesPreparedReload() async throws {
        let world = World(name: "SceneView")
        let navigator = try install(in: world)
        let first = Task { try await navigator.reloadScene() }
        for _ in 0..<5000 where navigator.loadingProgress.stage != "installing" {
            await Task.yield()
        }
        try #require(navigator.loadingProgress.stage == "installing")
        try #require(navigator.requestReloadScene())
        await #expect(throws: SceneNavigationError.superseded) {
            try await first.value
        }
        for _ in 0..<5000 where navigator.loadingProgress.stage != "installing" {
            await Task.yield()
        }
        await world.runScheduler(.postUpdate)
        #expect(navigator.loadingProgress.stage == "ready")
    }

    private func install(in world: World) throws -> SceneNavigator {
        ScenePlugin(includesModel3D: false).setup(in: AppWorlds(main: world))
        let navigator = try #require(world.getResource(SceneNavigator.self))
        navigator.installInitialScene(Scene(name: "First"), make: { Scene(name: "Next") })
        return navigator
    }
}
