import AdaApp
import AdaECS
@testable import AdaEditor
import Testing

@MainActor
struct EditorViewportTeardownTests {
    @Test("An outstanding frame owns the scene until the viewport can disconnect safely")
    func disconnectWaitsForWorld() async throws {
        let app = AppWorlds(main: World())
        let viewport = EditorSceneViewportModel()
        viewport.loadSceneWorld(app.main, application: app, onLoadingChanged: { _ in }, onLoaded: { _ in })
        let task = try await app.withExclusiveWorldAccess {
            let pending = try #require(viewport.disconnectAfterFrame())
            await Task.yield()
            #expect(viewport.world === app.main)
            return pending
        }
        await task.value
        #expect(viewport.world == nil)
        #expect(viewport.sceneApplication == nil)
    }

    @Test("A pending disconnect cannot detach a pane that was reopened or replaced")
    func reopeningCancelsDisconnect() async throws {
        let first = AppWorlds(main: World())
        let next = AppWorlds(main: World())
        let viewport = EditorSceneViewportModel()
        viewport.loadSceneWorld(first.main, application: first, onLoadingChanged: { _ in }, onLoaded: { _ in })
        let hidden = try #require(viewport.disconnectAfterFrame())
        viewport.resumePresentation()
        await hidden.value
        #expect(viewport.world === first.main)
        let closed = try #require(viewport.disconnectAfterFrame())
        viewport.loadSceneWorld(next.main, application: next, onLoadingChanged: { _ in }, onLoaded: { _ in })
        await closed.value
        #expect(viewport.world === next.main)
        #expect(viewport.sceneApplication === next)
        viewport.disconnect()
    }
}
