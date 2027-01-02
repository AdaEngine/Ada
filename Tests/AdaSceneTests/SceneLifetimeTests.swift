import AdaECS
@testable import AdaScene
import Foundation
import Testing

@Suite("Scene installation lifetimes", .serialized)
struct SceneLifetimeTests {
    private final class Observer: @unchecked Sendable {
        private let lock = NSLock()
        private var changes = 0
        var retirements: Int { lock.withLock { changes } }

        func watch(_ navigator: SceneNavigator) {
            navigator.onSceneWillReplace { [weak navigator, self] in
                #expect(navigator?.currentInstallation == nil)
                lock.withLock { changes += 1 }
            }
        }
    }

    @Test @MainActor
    func initialAndFactoryReplacement() async throws {
        let world = World()
        let navigator = SceneNavigator(world: world)
        let observer = Observer()
        observer.watch(navigator)
        #expect(navigator.currentInstallation == nil)
        navigator.installInitialScene(Scene(name: "Same")) { Scene(name: "Same") }
        let first = try #require(navigator.currentInstallation)
        #expect(observer.retirements == 0)
        #expect(navigator.currentScenePath == nil)
        let prefab = world.spawn("Prefab") {}
        navigator.trackSceneEntity(prefab.id)
        #expect(navigator.currentInstallation === first)
        try await world.withSimulationFrame {
            let frame = try #require(world.currentFrame)
            navigator.installInitialScene(Scene(name: "Same")) { Scene(name: "Same") }
            #expect(observer.retirements == 1)
            #expect(world.currentFrame === frame)
            let second = try #require(navigator.currentInstallation)
            #expect(first !== second)
            #expect(navigator.requestReloadScene())
            try await installPending(navigator, world: world)
            #expect(navigator.currentInstallation !== second)
            #expect(world.currentFrame === frame)
        }
        #expect(observer.retirements == 2)
    }

    @Test @MainActor
    func onlyCommittedRequestsChangeTheInstallation() async throws {
        let world = World()
        let navigator = SceneNavigator(world: world)
        let observer = Observer()
        observer.watch(navigator)
        navigator.setSceneLoader { name in
            if name == "missing" { throw SceneNavigationError.noCurrentScene }
            return Scene(name: name)
        }
        navigator.requestReplaceScene(with: "level")
        try await installPending(navigator, world: world)
        let first = try #require(navigator.currentInstallation)
        #expect(navigator.currentScenePath == "level")
        navigator.requestReplaceScene(with: "discarded")
        try await awaitPreparation(navigator)
        await #expect(throws: (any Error).self) {
            try await navigator.replaceScene(with: "missing")
        }
        navigator.applyPending(in: world)
        #expect(navigator.currentInstallation === first)
        #expect(navigator.currentScenePath == "level")
        #expect(observer.retirements == 0)
        navigator.requestReplaceScene(with: "level")
        try await awaitPreparation(navigator)
        #expect(navigator.currentInstallation === first)
        navigator.applyPending(in: world)
        let second = try #require(navigator.currentInstallation)
        #expect(navigator.currentScenePath == "level")
        #expect(first !== second)
        #expect(observer.retirements == 1)
    }

    @MainActor
    private func awaitPreparation(_ navigator: SceneNavigator) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while navigator.loadingProgress.stage != "installing", ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(navigator.loadingProgress.stage == "installing")
    }

    @MainActor
    private func installPending(_ navigator: SceneNavigator, world: World) async throws {
        try await awaitPreparation(navigator)
        navigator.applyPending(in: world)
        try #require(navigator.currentInstallation != nil)
    }
}
