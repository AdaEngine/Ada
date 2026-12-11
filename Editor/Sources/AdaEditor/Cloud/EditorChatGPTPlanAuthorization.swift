import Foundation

struct EditorChatGPTPlanAuthorization: Sendable {
    static let endpoint = "/ai/chatgpt-plan"
    static let authorizePath = "/v1/ai/chatgpt-plan/authorize"
    static let returnPath = "/v1/ai/chatgpt-plan/mobile-return"
    static let hosts: Set<String> = ["cloud.adaengine.org", "cloud-test.adaengine.org"]

    let id: String
    let authorizationURL: URL
    let host: String

    init(id: String, authorizationURL: URL, origin: String) throws {
        guard Self.validIdentifier(id), let origin = URLComponents(string: origin),
              let host = origin.host, Self.hosts.contains(host),
              Self.matches(origin, host: host),
              let url = URLComponents(url: authorizationURL, resolvingAgainstBaseURL: false),
              Self.matches(url, host: host), url.percentEncodedPath == Self.authorizePath
        else { throw Failure.invalidResponse }
        self.id = id
        self.authorizationURL = authorizationURL
        self.host = host
    }

    var attemptPath: String { Self.endpoint + "/attempts/" + id }

    func returnCode(from callback: URL) throws -> String {
        guard let url = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              Self.matches(url, host: host), url.percentEncodedPath == Self.returnPath,
              let items = url.queryItems, items.count == 2,
              items.first(where: { $0.name == "attempt" })?.value == id,
              let code = items.first(where: { $0.name == "code" })?.value, Self.validIdentifier(code)
        else { throw Failure.invalidResponse }
        return code
    }

    private static func matches(_ url: URLComponents, host: String) -> Bool {
        url.scheme == "https" && url.host == host && (url.port == nil || url.port == 443)
            && url.user == nil && url.password == nil && url.fragment == nil
    }

    static func validIdentifier(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    enum Failure: LocalizedError {
        case invalidResponse

        var errorDescription: String? { "Unexpected ChatGPT authorization response." }
    }
}
