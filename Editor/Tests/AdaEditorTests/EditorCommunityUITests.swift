@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@MainActor
@Suite("Community AdaUI", .serialized)
struct EditorCommunityUITests {
    private let firstID = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    private let secondID = "cccccccc-cccc-cccc-cccc-cccccccccccc"

    private func page(id: String, title: String, likes: Int64) -> EditorCloudValue {
        [
            "id": .string(id), "title": .string(title), "description": "A world from another player", "tags": ["Adventure"],
            "published": true, "likes": .integer(likes),
            "publication": ["mode": "ugc", "approved": true, "releaseId": "release", "url": "https://game.example.com/"]
        ]
    }

    private func client() throws -> EditorCommunityClient {
        let pages = [page(id: firstID, title: "Moon Garden", likes: 12), page(id: secondID, title: "Star Runner", likes: 42)]
        let list = try JSONEncoder().encode(EditorCloudValue.array(pages))
        let detail = try JSONEncoder().encode(pages[0])
        return EditorCommunityClient(server: try #require(URL(string: "https://cloud.example.com"))) { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (url.path == "/v1/catalog" ? list : detail, response)
        }
    }

    private func container<Content: View>(_ content: Content) -> UIContainerView<Content> {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            let worlds = AppWorlds(main: World(name: "CommunityUITests"))
            RenderWorldPlugin().setup(in: worlds)
        }
        let container = UIContainerView(rootView: content)
        container.frame = Rect(x: 0, y: 0, width: 640, height: 900)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        return container
    }

    @Test func emptyCommunityOffersOneRefreshWithoutFilters() async throws {
        let server = try #require(URL(string: "https://cloud.example.com"))
        let model = EditorCommunityModel(client: EditorCommunityClient(server: server) { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data("[]".utf8), response)
        })
        await model.reload()
        let view = container(EditorCommunityView(model: model).theme(.mobileStudio))
        #expect(view.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Community.Search")).isEmpty)
        #expect(view.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Community.Sort.Popular")).isEmpty)
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Refresh"))
    }

    @Test func clearingUnmatchedSearchPreservesSort() async throws {
        let model = EditorCommunityModel(client: try client())
        await model.reload()
        model.popularFirst = true
        model.query = "Nonexistent"
        let view = container(EditorCommunityView(model: model).theme(.mobileStudio))
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.ClearSearch"))
        #expect(model.query.isEmpty)
        #expect(model.results.first?.title == "Star Runner")
    }

    @Test func sortAndSearchUseSharedControls() async throws {
        let model = EditorCommunityModel(client: try client())
        await model.reload()
        let view = container(EditorCommunityView(model: model).theme(.adaEditor))
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Sort.Popular"))
        #expect(model.popularFirst)
        #expect(model.results.first?.title == "Star Runner")
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Search"))
        view.onTextInputEvent(TextInputEvent(window: .empty, text: "moon", action: .insert, time: 0))
        #expect(model.query == "moon")
        #expect(model.results.map(\.title) == ["Moon Garden"])
    }

    @Test func cardOpensSharedDetailNavigation() async throws {
        let model = EditorCommunityModel(client: try client())
        await model.reload()
        let view = container(EditorCommunityView(model: model).theme(.adaEditor))
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Game." + firstID))
        for _ in 0..<3 {
            await Task.yield()
            view.update(1 / 60)
            view.layoutIfNeeded()
        }
        _ = try view.uiNode(matching: .accessibilityIdentifier("AdaEditor.Community.Detail"))
        _ = try view.uiNode(matching: .accessibilityIdentifier("AdaEditor.Community.Play"))
    }

    @Test func playRechecksPublicationBeforePlatformAction() async throws {
        @MainActor final class Opened { var urls: [URL] = [] }
        let opened = Opened()
        let model = EditorCommunityModel(client: try client())
        await model.reload()
        let game = try #require(model.games.first)
        let view = container(EditorCommunityDetailView(game: game, client: model.client, playingGame: .constant(nil)) { url in
            opened.urls.append(url)
            return true
        }.theme(.adaEditor))
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Play"))
        for _ in 0..<100 {
            if !opened.urls.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(opened.urls == [game.playURL])
    }

    @Test func nativePlayPresentsRecheckedGameAndReturnsToDetail() async throws {
        @MainActor final class Selection { var game: EditorCommunityGame? }
        let selection = Selection()
        let playing = Binding(get: { selection.game }, set: { selection.game = $0 })
        let release = UUID().uuidString
        var current = page(id: firstID, title: "Current release", likes: 1)
        current["publication"]["releaseId"] = .string(release)
        current["publication"]["runtime"] = ["kind": "adascript", "apiVersion": 2, "manifestPath": "ada-manifest.json"]
        let metadata = try JSONEncoder().encode(current)
        let client = EditorCommunityClient(server: try #require(URL(string: "https://cloud.example.com"))) { request in
            let url = try #require(request.url)
            let status = url.path.hasPrefix("/v1/catalog/") ? 200 : 404
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (metadata, response)
        }
        let original = try await self.client().games()
        let game = try #require(original.first)
        let view = container(
            EditorCommunityDetailView(game: game, client: client, playingGame: playing) { _ in
                Issue.record("The rechecked publication is native")
                return false
            }
            .communityPlayer(item: playing, client: client)
            .theme(.adaEditor)
        )
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Community.Play"))
        for _ in 0..<100 where selection.game == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(selection.game?.runtime == .adaScript(releaseID: release))
        #expect(selection.game?.title == "Current release")
        for _ in 0..<40 {
            view.update(1 / 60)
            view.layoutIfNeeded()
        }
        let close = UINodeSelector.accessibilityIdentifier("AdaEditor.Community.Player.Close")
        _ = try view.uiTapNode(matching: close)
        #expect(selection.game == nil)
        for _ in 0..<40 {
            view.update(1 / 60)
            view.layoutIfNeeded()
        }
        #expect(view.uiFindNodes(matching: close).isEmpty)
        _ = try view.uiNode(matching: .accessibilityIdentifier("AdaEditor.Community.Play"))
    }
}
