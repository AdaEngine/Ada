import Foundation

/// The same manifest policy authorizes initial requests, redirects and resumed transfers.
struct EditorStudioNetworkPolicy: Codable, Sendable {
    enum Method: String, Codable, Sendable { case get = "GET", post = "POST" }
    enum Operation: String, Codable, Sendable { case json, download }

    struct Rule: Codable, Sendable {
        let url: String
        let methods: Set<Method>
        let operations: Set<Operation>
        private let destination: Destination

        enum CodingKeys: String, CodingKey { case url, methods, operations }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            url = try values.decode(String.self, forKey: .url)
            methods = try values.decode(Set<Method>.self, forKey: .methods)
            operations = try values.decode(Set<Operation>.self, forKey: .operations)
            destination = try Destination(url, pattern: true)
            guard !methods.isEmpty, !operations.isEmpty, !operations.contains(.download) || methods == [.get] else {
                throw Failure.pattern
            }
        }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(url, forKey: .url)
            try values.encode(methods.sorted { $0.rawValue < $1.rawValue }, forKey: .methods)
            try values.encode(operations.sorted { $0.rawValue < $1.rawValue }, forKey: .operations)
        }

        func covers(_ other: Self, method: Method, operation: Operation) -> Bool {
            methods.contains(method) && operations.contains(operation) && destination.covers(other.destination)
        }

        func allows(_ request: Destination, method: Method, operation: Operation) -> Bool {
            methods.contains(method) && operations.contains(operation) && destination.covers(request)
        }

        var display: String {
            let method = methods.map(\.rawValue).sorted().joined(separator: ", ")
            let operation = operations.map(\.rawValue).sorted().joined(separator: ", ")
            return "\(method) \(url) (\(operation))"
        }
    }

    enum Failure: LocalizedError {
        case pattern
        case denied(String, Operation)

        var errorDescription: String? {
            switch self {
            case .pattern: "Invalid Studio plugin network URL rule."
            case let .denied(host, operation): "Studio plugin network access denied for \(host) (\(operation.rawValue))."
            }
        }
    }

    let rules: [Rule]
    /// Optional provider sign-in. Any change to it requires renewed consent.
    let authentication: EditorStudioPluginAuthProvider?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        rules = try values.decode([Rule].self, forKey: .rules)
        authentication = try values.decodeIfPresent(EditorStudioPluginAuthProvider.self, forKey: .authentication)
        guard rules.count <= 32 else { throw Failure.pattern }
        if let authentication {
            try authentication.validate()
            guard let token = URL(string: authentication.token) else { throw Failure.pattern }
            try authorize(token, method: .post, operation: .json)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(rules, forKey: .rules)
        try values.encodeIfPresent(authentication, forKey: .authentication)
    }

    enum CodingKeys: String, CodingKey { case rules, authentication }

    func covers(_ requested: Self) -> Bool {
        guard requested.authentication == nil || requested.authentication == authentication else {
            return false
        }
        return requested.rules.allSatisfy { rule in
            rule.methods.allSatisfy { method in
                rule.operations.allSatisfy { operation in
                    rules.contains { $0.covers(rule, method: method, operation: operation) }
                }
            }
        }
    }

    func authorize(_ url: URL, method: Method, operation: Operation) throws {
        guard let destination = try? Destination(url.absoluteString, pattern: false),
              rules.contains(where: { $0.allows(destination, method: method, operation: operation) }) else {
            throw Failure.denied(url.host ?? "invalid host", operation)
        }
    }

    static func sameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = try? Destination(lhs.absoluteString, pattern: false),
              let right = try? Destination(rhs.absoluteString, pattern: false) else {
            return false
        }
        return left.host == right.host && left.port == right.port
    }

    struct Destination: Sendable {
        let host: [Substring]
        let port: Int
        let path: [String]
        let hostWildcard: Bool
        let pathWildcard: Bool

        init(_ raw: String, pattern: Bool) throws {
            guard raw.utf8.count <= (pattern ? 512 : 16_384), !raw.contains("\\"),
                  raw.hasPrefix("https://"), !raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
                throw Failure.pattern
            }
            let wildcard = pattern && raw.hasPrefix("https://*.")
            let url = wildcard ? "https://" + raw.dropFirst(10) : raw
            guard let parts = URLComponents(string: url), parts.user == nil, parts.password == nil,
                  parts.fragment == nil, !pattern || parts.query == nil,
                  let hostname = parts.host?.lowercased(), hostname.utf8.count <= 253 else { throw Failure.pattern }
            let labels = hostname.split(separator: ".", omittingEmptySubsequences: false)
            let effectivePort = parts.port ?? 443
            guard labels.count >= 2, labels.allSatisfy(Self.isDNSLabel), labels.last?.contains(where: \.isLetter) == true,
                  (1...65_535).contains(effectivePort), !wildcard || EditorStudioPublicSuffixList.permitsWildcard(hostname) else {
                throw Failure.pattern
            }
            let encoded = parts.percentEncodedPath
            let descendants = pattern && encoded.hasSuffix("/**")
            let exactPath = descendants ? String(encoded.dropLast(3)) : encoded
            guard !pattern || !exactPath.contains("*") else { throw Failure.pattern }
            var segments: [String] = []
            if !exactPath.isEmpty {
                guard exactPath.hasPrefix("/") else { throw Failure.pattern }
                for segment in exactPath.dropFirst().split(separator: "/", omittingEmptySubsequences: false) {
                    guard let decoded = segment.removingPercentEncoding, decoded != ".", decoded != "..",
                          !decoded.contains("/"), !decoded.contains("\\"), !decoded.contains("%"),
                          !decoded.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Failure.pattern }
                    segments.append(decoded)
                }
            }
            if segments == [""] { segments = [] }
            guard !descendants || segments.allSatisfy({ !$0.isEmpty }) else { throw Failure.pattern }
            host = labels
            port = effectivePort
            path = segments
            hostWildcard = wildcard
            pathWildcard = descendants
        }

        private static func isDNSLabel(_ label: Substring) -> Bool {
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" &&
                label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }

        func covers(_ other: Self) -> Bool {
            guard port == other.port else {
                return false
            }
            let hostsMatch: Bool
            if hostWildcard, !other.hostWildcard {
                hostsMatch = other.host.count == host.count + 1 && other.host.dropFirst().elementsEqual(host)
            } else {
                hostsMatch = host == other.host && hostWildcard == other.hostWildcard
            }
            guard hostsMatch else {
                return false
            }
            if pathWildcard {
                return other.path.starts(with: path) && (other.pathWildcard || other.path.count > path.count || path.isEmpty)
            }
            return !other.pathWildcard && path == other.path
        }
    }
}

private enum EditorStudioPublicSuffixList {
    private struct Rules: Sendable {
        var exact: Set<String> = []
        var wildcard: Set<String> = []
        var exception: Set<String> = []
    }

    private static let rules: Rules? = {
        guard let url = Bundle.module.url(forResource: "public_suffix_list", withExtension: "dat", subdirectory: "Assets/Network"),
              let list = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var result = Rules()
        for line in list.split(whereSeparator: \.isNewline) where !line.hasPrefix("//") {
            let rule = line.trimmingCharacters(in: .whitespaces)
            let prefix = rule.hasPrefix("*.") ? 2 : rule.hasPrefix("!") ? 1 : 0
            guard let name = URL(string: "https://" + rule.dropFirst(prefix))?.host?.lowercased() else { continue }
            switch prefix {
            case 2: result.wildcard.insert(name)
            case 1: result.exception.insert(name)
            default: result.exact.insert(name)
            }
        }
        return result
    }()

    static func permitsWildcard(_ base: String) -> Bool {
        guard let rules else {
            return false
        }
        if rules.exception.contains(base) {
            return true
        }
        guard !rules.exact.contains(base), let dot = base.firstIndex(of: ".") else {
            return false
        }
        return !rules.wildcard.contains(String(base[base.index(after: dot)...]))
    }
}
