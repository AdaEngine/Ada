@testable import AdaEditor
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import MCP
import Testing

@Suite struct EditorAssetStoreTests {
    @Test func routesOnlyStoreAssetUUIDs() throws {
        let id = "fd12c886-1d2d-4e0c-a317-dff9d098ce2d"
        let valid = try #require(URL(string: "adaeditor://store/asset/" + id))
        #expect(EditorAssetStoreClient.assetID(from: valid) == id)
        for raw in [
            "adaeditor://store/asset/" + id + "?url=https://example.com",
            "adaeditor://store/asset/" + id + "#fragment",
            "adaeditor://store/asset/not-a-uuid",
            "adaeditor://store/asset/" + id + "/",
            "adaeditor://user@store/asset/" + id,
            "adaeditor://store:443/asset/" + id,
            "adaeditor://cloud/asset/" + id,
            "https://store/asset/" + id,
        ] {
            let url = try #require(URL(string: raw))
            #expect(EditorAssetStoreClient.assetID(from: url) == nil)
        }
    }

    @Test func storeTitlesAndAuthorsUseDisplayWhitespace() throws {
        let data = Data(#"""
        {"id":"fd12c886-1d2d-4e0c-a317-dff9d098ce2d","title":" Walk\nAnimation\t ",
         "authorName":"Fixture\tName\u0001","category":"animations","license":"CC0-1.0","bytes":64}
        """#.utf8)
        let asset = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: data)
        #expect(asset.isValid)
        #expect(asset.title == "Walk Animation")
        #expect(asset.authorName == "Fixture Name\u{FFFD}")
    }

    @Test func declaresPackageKindAndHandlesOlderListings() throws {
        let decoder = JSONDecoder()
        let base: [String: String] = [
            "id": "fd12c886-1d2d-4e0c-a317-dff9d098ce2d", "title": "Forest", "authorName": "Creator",
            "category": "textures", "license": "MIT"
        ]
        func listing(_ category: String, kind: String? = nil) throws -> EditorAssetStoreClient.Asset {
            var metadata: [String: Any] = base
            metadata["category"] = category
            metadata["assetType"] = kind
            metadata["bytes"] = 64
            return try decoder.decode(EditorAssetStoreClient.Asset.self, from: JSONSerialization.data(withJSONObject: metadata))
        }
        #expect(try listing("textures").packageKind == .assetPack)
        #expect(try listing("tools").packageKind == .addon)
        #expect(try listing("templates").packageKind == .projectTemplate)
        #expect(try listing("scripts", kind: "addon").packageKind == .addon)
        #expect(try listing("tools", kind: "asset-pack").packageKind == .assetPack)
        #expect(try listing("textures", kind: "future-format").packageKind == .downloadOnly)
    }

    @Test func rejectsInvalidSearchBeforeNetworking() async {
        await #expect(throws: EditorAssetStoreClient.StoreError.self) {
            try await EditorAssetStoreClient().search(query: "x", category: nil, sort: "unknown")
        }
        await #expect(throws: EditorAssetStoreClient.StoreError.self) {
            try await EditorAssetStoreClient().search(query: "", category: nil, limit: 101)
        }
        await #expect(throws: EditorAssetStoreClient.StoreError.self) {
            try await EditorAssetStoreClient().search(query: "", category: nil, offset: -1)
        }
    }

    #if canImport(FoundationNetworking)
    @Test func mcpRoleSearchRejectsMalformedHardFilters() async throws {
        let session = rankedFixtureSession()
        defer { session.invalidateAndCancel() }
        let origin = try #require(URL(string: "https://ranked.fixture.invalid"))
        let client = EditorAssetStoreClient(baseURL: origin, session: session)
        let malformed: [[String: Value]] = [
            ["query": "platform", "verifiedTarget": true],
            ["query": "platform", "format": []],
            ["query": "platform", "verifiedTargt": "studio-1.0-windows-png"],
            ["query": "platform", "limit": "3"]
        ]
        for arguments in malformed {
            let response = await EditorAgentStoreTools.handle(name: "editor.store.search_role", arguments: arguments, client: client)
            #expect(response?.isError == true)
        }
    }

    @Test func rankedSearchUsesScopedMetadataAndRoute() async throws {
        let session = rankedFixtureSession()
        defer { session.invalidateAndCancel() }
        let origin = try #require(URL(string: "https://ranked.fixture.invalid"))
        let client = EditorAssetStoreClient(baseURL: origin, session: session)
        let page = try await client.rankedSearch(.init(query: "platform", format: "png", limit: 3))
        #expect(page.semanticParticipated)
        #expect(!page.legacyFallback)
        #expect(page.items.first?.searchMetadata?.roles == ["platform"])
        #expect(page.items.first?.compatibility.evidence?.first?.target == "studio-1.0-windows-png")
    }

    @Test func legacyRankedSearchDoesNotDropStrictFiltersOrHideOutages() async throws {
        let session = rankedFixtureSession()
        defer { session.invalidateAndCancel() }
        let oldOrigin = try #require(URL(string: "https://legacy.fixture.invalid"))
        let old = EditorAssetStoreClient(baseURL: oldOrigin, session: session)
        let page = try await old.rankedSearch(.init(query: "platform"))
        #expect(page.legacyFallback)
        #expect(!page.semanticParticipated)
        #expect(page.items.first?.compatibility.status == "unknown")
        await #expect(throws: EditorAssetStoreClient.StoreError.self) {
            try await old.rankedSearch(.init(query: "platform", verifiedTarget: "studio-1.0-windows-png"))
        }

        let outageOrigin = try #require(URL(string: "https://outage.fixture.invalid"))
        let outage = EditorAssetStoreClient(baseURL: outageOrigin, session: session)
        await #expect(throws: EditorAssetStoreClient.StoreError.self) {
            try await outage.rankedSearch(.init(query: "platform"))
        }
    }

    private func rankedFixtureSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StoreRankedFixture.self]
        return URLSession(configuration: configuration)
    }

    @Test func requestsPNGWhenStoreDefaultsToWebP() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StoreArtworkFixture.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let origin = try #require(URL(string: "https://fixture.invalid"))
        let client = EditorAssetStoreClient(baseURL: origin, session: session)

        let artwork = try await client.artwork(id: UUID())

        #expect(artwork == StoreArtworkFixture.pngSignature)
    }
    #endif
}

#if canImport(FoundationNetworking)
private final class StoreRankedFixture: URLProtocol {
    static let listing = #"{"id":"fd12c886-1d2d-4e0c-a317-dff9d098ce2d","title":"Platform","authorName":"Ada","category":"2d","license":"CC0-1.0","bytes":42}"#

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            return
        }
        let status: Int
        let payload: String
        switch (url.host, url.path, request.httpMethod) {
        case ("ranked.fixture.invalid", "/v1/store/search/v1", "POST"):
            status = 200
            let item = Self.listing.dropLast() + """
                ,"searchMetadata":{"roles":["platform"],"provenance":"publisher-declared"},
                "compatibility":{"status":"scoped","evidence":[{"target":"studio-1.0-windows-png",
                "status":"verified","source":"fixture","checkedAt":"2026-12-15"}]}}
                """
            payload = "{\"items\":[\(item)],\"semanticParticipated\":true}"
        case ("legacy.fixture.invalid", "/v1/store/search/v1", "POST"):
            status = 404
            payload = "{}"
        case ("outage.fixture.invalid", "/v1/store/search/v1", "POST"):
            status = 503
            payload = "{}"
        case (_, "/v1/store/assets", "GET"):
            status = 200
            payload = "{\"items\":[\(Self.listing)],\"total\":1,\"offset\":0}"
        default:
            status = 400
            payload = "{}"
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class StoreArtworkFixture: URLProtocol {
    static let pngSignature = Data([137, 80, 78, 71, 13, 10, 26, 10])

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let options = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let png = options?.contains(URLQueryItem(name: "format", value: "png")) == true
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: png ? Self.pngSignature : Data("RIFF....WEBP".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
