@testable import AdaEditor
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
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
