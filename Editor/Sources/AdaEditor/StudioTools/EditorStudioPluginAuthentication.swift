#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// A provider sign-in declared by a network plugin. Studio opens `signIn` in the
/// system browser, exchanges the pasted authorization code at `token`, and keeps
/// the tokens in platform secure storage. Plugins only receive an opaque reference.
struct EditorStudioPluginAuthProvider: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let signIn: String
    let token: String
    let clientID: String
    let clientSecret: String?
    let parameters: [String: String]?
    let codeField: String?
    let origins: [String]
    let userAgent: String?

    func validate() throws {
        let printable: (String, Int) -> Bool = { value, limit in
            !value.isEmpty && value.utf8.count <= limit && value.unicodeScalars.allSatisfy { $0.isASCII && $0.value >= 0x20 && $0.value < 0x7F }
        }
        let identifier: (String) -> Bool = { value in
            (1...64).contains(value.utf8.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_-.".contains($0)) }
        }
        guard identifier(id), (1...64).contains(title.count), !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let signInURL = URL(string: signIn), EditorStudioPluginWorkbenchController.isPublicHTTPS(signInURL), signIn.utf8.count <= 2_048,
              let tokenURL = URL(string: token), EditorStudioPluginWorkbenchController.isPublicHTTPS(tokenURL), tokenURL.query == nil,
              printable(clientID, 256), clientSecret.map({ printable($0, 256) }) != false,
              (parameters?.count ?? 0) <= 8, parameters?.allSatisfy({ identifier($0.key) && printable($0.value, 256) }) != false,
              codeField.map(identifier) != false, userAgent.map({ printable($0, 256) }) != false,
              (1...8).contains(origins.count), origins.allSatisfy(Self.isOrigin) else {
            throw EditorStudioNetworkPolicy.Failure.pattern
        }
    }

    /// Bearer tokens attach only to an exact declared HTTPS origin.
    func binds(_ url: URL) -> Bool {
        guard EditorStudioPluginWorkbenchController.isPublicHTTPS(url), let host = url.host?.lowercased() else {
            return false
        }
        return origins.contains("https://" + host)
    }

    private static func isOrigin(_ value: String) -> Bool {
        guard let url = URL(string: value), EditorStudioPluginWorkbenchController.isPublicHTTPS(url),
              let host = url.host, value == "https://" + host.lowercased() else { return false }
        return true
    }

    /// Accepts the bare code or the JSON page shown by the provider's redirect.
    func authorizationCode(from pasted: String) -> String? {
        var text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 8_192 else {
            return nil
        }
        if text.first == "{", let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let code = object[codeField ?? "code"] as? String {
            text = code
        }
        guard (8...512).contains(text.utf8.count), text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.~".contains($0)) }) else {
            return nil
        }
        return text
    }
}

/// Holds plugin sign-in sessions in Keychain, Windows Credential Manager or Android secure storage.
actor EditorStudioPluginCredentials {
    #if os(Android)
    // Keep JNI mutations on Android's UI looper without suspending session updates.
    nonisolated var unownedExecutor: UnownedSerialExecutor { MainActor.shared.unownedExecutor }
    #endif

    enum Failure: LocalizedError {
        case signedOut, code, provider(String), storage, network

        var errorDescription: String? {
            switch self {
            case .signedOut: "Sign in again to continue."
            case .code: "Paste the authorization code shown after sign-in."
            case let .provider(message): "The sign-in service rejected the request: " + message
            case .storage: "Secure credential storage is unavailable on this platform."
            case .network: "The sign-in service could not be reached. Try again."
            }
        }
    }

    struct Session: Codable, Sendable {
        var access: String
        var refresh: String?
        var expires: Date
        var name: String?
    }

    typealias Exchange = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    let provider: EditorStudioPluginAuthProvider
    private let target: String
    private let exchange: Exchange
    private let store: EditorStudioPluginSecretStore
    private var cached: Session?
    private var refreshing: Task<Session, any Error>?
    private var generation = 0
    let reference = UUID()

    init(plugin: String, provider: EditorStudioPluginAuthProvider, store: EditorStudioPluginSecretStore = .platform, exchange: @escaping Exchange) {
        self.provider = provider
        // A changed endpoint, client or origin set never reuses a session stored for another configuration.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let digest = SHA256.hash(data: (try? encoder.encode(provider)) ?? Data()).prefix(12).map { String(format: "%02x", $0) }.joined()
        target = "org.adaengine.studio.plugin/" + plugin + "/" + provider.id + "/" + digest
        self.store = store
        self.exchange = exchange
    }

    var signInURL: URL? { URL(string: provider.signIn) }

    /// Returns the signed-in display name, or nil when no session is stored.
    func status() -> (signedIn: Bool, name: String?) {
        let session = try? load()
        return (session != nil, session?.name)
    }

    func complete(pastedCode: String) async throws -> String? {
        guard let code = provider.authorizationCode(from: pastedCode) else { throw Failure.code }
        let started = generation
        let session = try await request(["grant_type": "authorization_code", "code": code])
        guard started == generation else {
            throw Failure.signedOut
        }
        // A newly signed-in session supersedes any refresh that is still in flight.
        generation += 1
        try save(session)
        return session.name
    }

    func signOut() {
        generation += 1
        refreshing?.cancel()
        refreshing = nil
        cached = nil
        #if os(Android)
        MainActor.assumeIsolated { store.delete(target) }
        #else
        store.delete(target)
        #endif
    }

    /// Resolves a bearer for `url`. The reference must match and the origin must be bound.
    func bearer(_ requested: UUID, for url: URL) async throws -> String {
        guard requested == reference, provider.binds(url) else { throw EditorStudioNetworkPolicy.Failure.denied(url.host ?? "", .json) }
        guard let session = try load() else { throw Failure.signedOut }
        if session.expires.timeIntervalSinceNow > 600 {
            return session.access
        }
        guard let refresh = session.refresh else {
            signOut()
            throw Failure.signedOut
        }
        if let refreshing {
            do {
                return try await refreshing.value.access
            } catch {
                throw (try? load()) == nil ? Failure.signedOut : Failure.network
            }
        }
        let started = generation
        let task = Task { try await self.request(["grant_type": "refresh_token", "refresh_token": refresh]) }
        refreshing = task
        defer { if started == generation { refreshing = nil } }
        do {
            let renewed = try await task.value
            // A sign-out while the refresh was in flight wins over the renewed tokens.
            guard started == generation else { throw Failure.signedOut }
            try save(renewed)
            return renewed.access
        } catch Failure.provider {
            // The provider rejected the refresh grant, so the stored session is no longer valid.
            if started == generation { signOut() }
            throw Failure.signedOut
        } catch Failure.signedOut {
            throw Failure.signedOut
        } catch {
            // Transport failures keep the session for a later retry.
            throw Failure.network
        }
    }

    private func load() throws -> Session? {
        if let cached {
            return cached
        }
        guard let data = try store.read(target) else {
            return nil
        }
        let session = try JSONDecoder().decode(Session.self, from: data)
        cached = session
        return session
    }

    private func save(_ session: Session) throws {
        let data = try JSONEncoder().encode(session)
        #if os(Android)
        try MainActor.assumeIsolated { try store.write(data, target) }
        #else
        try store.write(data, target)
        #endif
        cached = session
    }

    private func request(_ grant: [String: String]) async throws -> Session {
        guard let url = URL(string: provider.token) else { throw Failure.storage }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let agent = provider.userAgent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        var fields = provider.parameters ?? [:]
        fields.merge(grant) { _, grant in grant }
        if let secret = provider.clientSecret {
            let basic = Data((provider.clientID + ":" + secret).utf8).base64EncodedString()
            request.setValue("Basic " + basic, forHTTPHeaderField: "Authorization")
        } else {
            fields["client_id"] = provider.clientID
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.keys.sorted().map { key in
            key + "=" + (fields[key]?.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await exchange(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as EditorStudioNetworkPolicy.Failure {
            throw failure
        } catch {
            throw Failure.network
        }
        if (500...599).contains(response.statusCode) || response.statusCode == 429 { throw Failure.network }
        guard data.count <= 65_536, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.provider("The sign-in service returned an invalid response.")
        }
        guard (200...299).contains(response.statusCode), let access = object["access_token"] as? String, (1...16_384).contains(access.utf8.count) else {
            let message = (object["errorMessage"] as? String) ?? (object["error_description"] as? String) ?? "Sign-in failed (HTTP \(response.statusCode))."
            throw Failure.provider(String(message.prefix(240)))
        }
        let expires: Date
        if let text = object["expires_at"] as? String, let date = Self.date(text) {
            expires = date
        } else if let seconds = object["expires_in"] as? Double {
            expires = Date(timeIntervalSinceNow: min(seconds, 86_400 * 30))
        } else {
            expires = Date(timeIntervalSinceNow: 3_600)
        }
        let name = (object["displayName"] as? String).map { String($0.prefix(64)) }
        let refresh = (object["refresh_token"] as? String).flatMap { $0.utf8.count <= 16_384 ? $0 : nil }
        return Session(access: access, refresh: refresh, expires: expires, name: name)
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

/// Platform secure storage for plugin sessions. Tests inject an in-memory store.
struct EditorStudioPluginSecretStore: Sendable {
    let read: @Sendable (String) throws -> Data?
    #if os(Android)
    let write: @MainActor @Sendable (Data, String) throws -> Void
    let delete: @MainActor @Sendable (String) -> Void
    #else
    let write: @Sendable (Data, String) throws -> Void
    let delete: @Sendable (String) -> Void
    #endif

    static let platform = Self(
        read: { target in
            #if canImport(Security)
            var query = keychainQuery(target)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw EditorStudioPluginCredentials.Failure.storage }
            return value as? Data
            #elseif os(Windows)
            return try windowsRead(target)
            #elseif os(Android)
            return AndroidStudioCredentials.load(key: target)
            #else
            throw EditorStudioPluginCredentials.Failure.storage
            #endif
        },
        write: { data, target in
            #if canImport(Security)
            let query = keychainQuery(target)
            let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if status == errSecItemNotFound {
                var added = query
                added[kSecValueData as String] = data
                added[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                guard SecItemAdd(added as CFDictionary, nil) == errSecSuccess else { throw EditorStudioPluginCredentials.Failure.storage }
            } else if status != errSecSuccess {
                throw EditorStudioPluginCredentials.Failure.storage
            }
            #elseif os(Windows)
            try windowsWrite(data, target)
            #elseif os(Android)
            try AndroidStudioCredentials.save(data, key: target)
            #else
            throw EditorStudioPluginCredentials.Failure.storage
            #endif
        },
        delete: { target in
            #if canImport(Security)
            SecItemDelete(keychainQuery(target) as CFDictionary)
            #elseif os(Windows)
            windowsDelete(target)
            #elseif os(Android)
            try? AndroidStudioCredentials.delete(key: target)
            #endif
        }
    )

    #if os(Windows)
    /// Credential Manager limits one generic credential to 2,560 bytes, so long OAuth
    /// sessions are stored as numbered parts behind a part count.
    private static let windowsPart = 2_048

    private static func windowsRead(_ target: String) throws -> Data? {
        guard let header = try EditorWindowsCloudCredentials.read(target: target),
              let count = String(bytes: header, encoding: .utf8).flatMap(Int.init), (1...16).contains(count) else { return nil }
        var data = Data()
        for index in 0..<count {
            guard let part = try EditorWindowsCloudCredentials.read(target: target + "#" + String(index)) else {
                return nil
            }
            data.append(part)
        }
        return data
    }

    private static func windowsWrite(_ data: Data, _ target: String) throws {
        let count = max(1, (data.count + windowsPart - 1) / windowsPart)
        guard count <= 16 else { throw EditorStudioPluginCredentials.Failure.storage }
        windowsDelete(target)
        for index in 0..<count {
            let start = index * windowsPart
            let part = data.subdata(in: start..<min(data.count, start + windowsPart))
            try EditorWindowsCloudCredentials.write(part, target: target + "#" + String(index))
        }
        try EditorWindowsCloudCredentials.write(Data(String(count).utf8), target: target)
    }

    private static func windowsDelete(_ target: String) {
        EditorWindowsCloudCredentials.delete(target: target)
        for index in 0..<16 { EditorWindowsCloudCredentials.delete(target: target + "#" + String(index)) }
    }
    #endif

    #if canImport(Security)
    private static func keychainQuery(_ target: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "org.adaengine.studio.plugin", kSecAttrAccount as String: target]
    }
    #endif
}
