import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct EditorCommunityGame: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let description: String
    let tags: [String]
    let likes: Int64
    let coverURL: URL?
    let screenshotURLs: [URL]
    let playURL: URL
    var runtime: Runtime = .web
    var isPreview = false
    var apiVersion = 1
    enum Runtime: Hashable, Sendable {
        case web
        case adaScript(releaseID: String)
    }

    func matches(_ query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        let text = ([title, description] + tags).joined(separator: " ")
        return terms.allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

/// Public game discovery uses no account credentials and never requests draft pages.
struct EditorCommunityClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    let server: URL
    private let customTransport: Transport?

    init(server: URL, transport: Transport? = nil) {
        self.server = server
        self.customTransport = transport
    }

    func transport(
        _ request: URLRequest,
        received: (@Sendable (Int) -> Void)? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        if let customTransport {
            let result = try await customTransport(request)
            received?(result.0.count)
            return result
        }
        return try await EditorCommunityHTTP.fetch(request, received: received)
    }

    func games(now: Date = Date()) async throws -> [EditorCommunityGame] {
        var request = URLRequest(url: server.appendingPathComponent("v1/catalog"))
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport(request)
        guard response.statusCode == 200 else { throw CommunityError.http(response.statusCode) }
        let value = try JSONDecoder().decode(EditorCloudValue.self, from: data)
        guard case .array(let pages) = value else { throw CommunityError.invalidResponse }
        var seen = Set<String>()
        return pages.compactMap { page in
            guard let game = game(page, now: now), seen.insert(game.id).inserted else {
                return nil
            }
            return game
        }
    }

    func game(id: String, now: Date = Date()) async throws -> EditorCommunityGame {
        guard UUID(uuidString: id) != nil else { throw CommunityError.invalidResponse }
        var request = URLRequest(url: server.appendingPathComponent("v1/catalog").appendingPathComponent(id))
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport(request)
        guard response.statusCode != 404 && response.statusCode != 410 else { throw CommunityError.unavailable }
        guard response.statusCode == 200 else { throw CommunityError.http(response.statusCode) }
        let page = try JSONDecoder().decode(EditorCloudValue.self, from: data)
        guard let game = game(page, now: now), game.id == id else { throw CommunityError.unavailable }
        return game
    }

    private func game(_ page: EditorCloudValue, now: Date) -> EditorCommunityGame? {
        let publication = page["publication"]
        guard page["published"].bool == true, page["blocked"].bool != true,
              publication["revoked"].bool != true,
              let id = page["id"].string, UUID(uuidString: id) != nil,
              let title = page["title"].string, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let address = publication["url"].string, let playURL = webURL(address) else {
            return nil
        }
        if publication["mode"].string == "ugc" {
            guard publication["approved"].bool == true, publication["expiresAt"] == .null,
                  publication["releaseId"].string != nil else {
                return nil
            }
        } else {
            guard publication["mode"].string == "catalog", publication["expiresAt"].seconds > now.timeIntervalSince1970 else {
                return nil
            }
        }
        let runtime: EditorCommunityGame.Runtime
        switch publication["runtime"]["kind"].string {
        case nil, "web": runtime = .web
        case "adascript":
            guard [1, 2].contains(publication["runtime"]["apiVersion"].int ?? 0),
                  publication["runtime"]["manifestPath"].string == "ada-manifest.json",
                  let release = publication["uploadId"].string ?? publication["releaseId"].string,
                  UUID(uuidString: release) != nil else { return nil }
            runtime = .adaScript(releaseID: release)
        default: return nil
        }
        return EditorCommunityGame(
            id: id,
            title: title,
            description: page["description"].string ?? "",
            tags: page["tags"].array.compactMap(\.string),
            likes: max(0, page["likes"].int ?? 0),
            coverURL: mediaURL(page["cover"].string),
            screenshotURLs: page["screenshots"].array.compactMap { mediaURL($0.string) },
            playURL: playURL,
            runtime: runtime,
            apiVersion: Int(publication["runtime"]["apiVersion"].int ?? 1)
        )
    }

    private func mediaURL(_ id: String?) -> URL? {
        guard let id, UUID(uuidString: id) != nil else {
            return nil
        }
        var url = URLComponents(url: server.appendingPathComponent("v1/media").appendingPathComponent(id), resolvingAgainstBaseURL: false)
        url?.queryItems = [URLQueryItem(name: "format", value: "png")]
        return url?.url
    }

    private func webURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.host != nil,
              url.scheme == "https" || (url.scheme == "http" && server.scheme == "http" && url.host == server.host && ["127.0.0.1", "localhost", "::1"].contains(url.host ?? "")),
              url.user == nil, url.password == nil else {
            return nil
        }
        return url
    }

    enum CommunityError: LocalizedError {
        case invalidResponse
        case http(Int)
        case unavailable
        var errorDescription: String? {
            switch self {
            case .invalidResponse: "The community catalog returned an invalid response."
            case .http: "The community catalog is unavailable. Please try again."
            case .unavailable: "This world is no longer available. Refresh the community to see current worlds."
            }
        }
    }
}
