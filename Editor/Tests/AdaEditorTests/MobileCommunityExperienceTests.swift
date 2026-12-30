@_spi(Internal) import AdaApp
@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaInput
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@MainActor
@Suite(.serialized)
struct MobileCommunityExperienceTests {
    @Test(arguments: [false, true])
    func menusBlockLocalInputAndPauseSoloOnly(online: Bool) async throws {
        let worlds = AppWorlds(main: World())
        worlds.main.addSchedulers(.startup, .preUpdate, .update, .postUpdate)
        worlds.updateScheduler = .update
        worlds.addPlugin(InputPlugin())
        try await worlds.build()
        let controls = MobileCommunityControls()
        controls.attach(worlds, online: online)
        var ticks = 0
        worlds.onPlaytestSimulationMeasured = { _ in ticks += 1 }
        try await worlds.update()
        let baseline = ticks
        controls.show(.menu)
        try await worlds.update()
        let gated = try #require(worlds.main.getResource(Input.self))
        #expect(!gated.isGameplayInputEnabled)
        #expect(ticks == baseline + (online ? 1 : 0))
        controls.show(.settings)
        controls.trailing = true
        #expect(controls.back())
        #expect(controls.page == .menu)
        #expect(controls.back())
        #expect(controls.page == .game)
        try await worlds.update()
        #expect(worlds.main.getResource(Input.self)?.isGameplayInputEnabled == true)
        #expect(!controls.back())
        controls.detach(ending: false)
        #expect(controls.trailing)
        controls.detach(ending: true)
        #expect(!controls.trailing)
        #expect(worlds.preparePlaytestInput == nil)
    }

    @Test func backCancelsLoadBeforeDismissalFinishes() async {
        let controls = MobileCommunityControls()
        let (started, ready) = AsyncStream<Void>.makeStream()
        var lateResponse: CheckedContinuation<Void, Never>?
        var launched = false
        let request = controls.startLoad {
            await withCheckedContinuation { resume in
                lateResponse = resume
                ready.finish()
            }
            if !Task.isCancelled {
                launched = true
            }
        }
        for await _ in started {}
        #expect(!controls.back())
        #expect(request.isCancelled)
        lateResponse?.resume()
        await request.value
        #expect(!launched)
    }

    @Test func catalogDistinguishesFirstFrameFromEmptyResponse() async throws {
        let server = try #require(URL(string: "https://example.com"))
        let model = EditorCommunityModel(client: EditorCommunityClient(server: server) { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data("[]".utf8), response)
        })
        #expect(!model.hasLoaded)
        await model.reload()
        #expect(model.hasLoaded)
        #expect(model.games.isEmpty)
    }

    @Test func mountedMenuAndSettingsReturnToGameplay() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Community overlay")))
        }
        let game = EditorCommunityGame(
            id: UUID().uuidString,
            title: "Test",
            description: "",
            tags: [],
            likes: 0,
            coverURL: nil,
            screenshotURLs: [],
            playURL: try #require(URL(string: "https://example.com/"))
        )
        let controls = MobileCommunityControls()
        var restarts = 0
        var exits = 0
        let view = UIContainerView(rootView: MobileCommunityOverlay(
            controls: controls,
            game: game,
            room: nil,
            restart: { restarts += 1 },
            leave: { exits += 1 }
        ).theme(.mobileStudio))
        view.frame = Rect(x: 0, y: 0, width: 360, height: 680)
        view.bounds.size = view.frame.size
        func tap(_ name: String) async throws {
            for _ in 0..<6 {
                await Task.yield()
                view.update(1 / 60)
                view.layoutIfNeeded()
            }
            _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Player." + name))
        }
        try await tap("Menu")
        try await tap("Settings")
        try await tap("Right")
        #expect(controls.trailing)
        try await tap("Done")
        try await tap("Resume")
        #expect(controls.page == .game)
        try await tap("Menu")
        try await tap("Restart")
        try await tap("Close")
        #expect(restarts == 1)
        #expect(exits == 1)
    }
}
