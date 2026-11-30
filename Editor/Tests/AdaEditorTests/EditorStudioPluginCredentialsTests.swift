import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Studio plugin credentials", .serialized)
struct EditorStudioPluginCredentialsTests {
    private static let fresh = #"{"access_token": "a1", "refresh_token": "r1", "expires_in": 3600}"#
    /// Expires inside the refresh margin, so the next bearer request must refresh.
    private static let shortLived = #"{"access_token": "a1", "refresh_token": "r1", "expires_in": 60}"#

    private final class MemorySecrets: Sendable {
        private let values = Mutex<[String: Data]>([:])

        var isEmpty: Bool {
            values.withLock { $0.isEmpty }
        }

        var store: EditorStudioPluginSecretStore {
            EditorStudioPluginSecretStore(
                read: { key in self.values.withLock { $0[key] } },
                write: { data, key in self.values.withLock { $0[key] = data } },
                delete: { key in _ = self.values.withLock { $0.removeValue(forKey: key) } }
            )
        }
    }

    private static func provider(token: String = "https://auth.fixture.invalid/token") throws -> EditorStudioPluginAuthProvider {
        let fields: [String: Any] = [
            "id": "fixture", "title": "Fixture", "signIn": "https://login.fixture.invalid/start",
            "token": token, "clientID": "client", "origins": ["https://fixture.invalid"]
        ]
        return try JSONDecoder().decode(EditorStudioPluginAuthProvider.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private static func reply(_ json: String, for request: URLRequest, status: Int = 200) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badServerResponse)
        }
        return (Data(json.utf8), response)
    }

    private static func signedIn(
        _ secrets: MemorySecrets,
        provider: EditorStudioPluginAuthProvider,
        exchange: @escaping EditorStudioPluginCredentials.Exchange
    ) async throws -> EditorStudioPluginCredentials {
        let credentials = EditorStudioPluginCredentials(
            plugin: "studio.fixture",
            provider: provider,
            store: secrets.store,
            exchange: exchange
        )
        _ = try await credentials.complete(pastedCode: "abcdef0123456789")
        return credentials
    }

    @Test func sessionIsBoundToTheProviderConfiguration() async throws {
        let secrets = MemorySecrets()
        let first = try await Self.signedIn(secrets, provider: Self.provider()) { request in
            try Self.reply(Self.fresh, for: request)
        }
        #expect(await first.status().signedIn)
        let other = EditorStudioPluginCredentials(
            plugin: "studio.fixture",
            provider: try Self.provider(token: "https://other.fixture.invalid/token"),
            store: secrets.store
        ) { request in
            try Self.reply(Self.fresh, for: request)
        }
        #expect(await other.status().signedIn == false)
    }

    @Test func transientRefreshFailureKeepsTheSession() async throws {
        let secrets = MemorySecrets()
        let calls = Mutex(0)
        let credentials = try await Self.signedIn(secrets, provider: Self.provider()) { request in
            let call = calls.withLock { value -> Int in
                value += 1
                return value
            }
            guard call == 1 else {
                throw URLError(.notConnectedToInternet)
            }
            return try Self.reply(Self.shortLived, for: request)
        }
        let target = try #require(URL(string: "https://fixture.invalid/p/file"))
        await #expect(throws: EditorStudioPluginCredentials.Failure.self) {
            _ = try await credentials.bearer(credentials.reference, for: target)
        }
        #expect(await credentials.status().signedIn)
        #expect(!secrets.isEmpty)
    }

    @Test func providerRejectionOfTheRefreshGrantSignsOut() async throws {
        let secrets = MemorySecrets()
        let calls = Mutex(0)
        let credentials = try await Self.signedIn(secrets, provider: Self.provider()) { request in
            let call = calls.withLock { value -> Int in
                value += 1
                return value
            }
            guard call == 1 else {
                return try Self.reply(#"{"errorMessage": "invalid grant"}"#, for: request, status: 400)
            }
            return try Self.reply(Self.shortLived, for: request)
        }
        let target = try #require(URL(string: "https://fixture.invalid/p/file"))
        await #expect(throws: EditorStudioPluginCredentials.Failure.self) {
            _ = try await credentials.bearer(credentials.reference, for: target)
        }
        #expect(await credentials.status().signedIn == false)
        #expect(secrets.isEmpty)
    }

    @Test func signOutDuringARefreshWins() async throws {
        let secrets = MemorySecrets()
        let calls = Mutex(0)
        let credentials = try await Self.signedIn(secrets, provider: Self.provider()) { request in
            let call = calls.withLock { value -> Int in
                value += 1
                return value
            }
            guard call == 1 else {
                try await Task.sleep(for: .milliseconds(300))
                return try Self.reply(Self.fresh, for: request)
            }
            return try Self.reply(Self.shortLived, for: request)
        }
        let target = try #require(URL(string: "https://fixture.invalid/p/file"))
        let refreshing = Task {
            try await credentials.bearer(credentials.reference, for: target)
        }
        try await Task.sleep(for: .milliseconds(100))
        await credentials.signOut()
        await #expect(throws: (any Error).self) {
            _ = try await refreshing.value
        }
        #expect(secrets.isEmpty)
        #expect(await credentials.status().signedIn == false)
    }

    #if os(Windows)
    @Test func windowsStoreRoundTripsASessionLargerThanOneCredential() throws {
        let target = "org.adaengine.studio.plugin/tests/" + UUID().uuidString
        defer { EditorStudioPluginSecretStore.platform.delete(target) }
        let value = Data(repeating: 0x41, count: 5_000)
        try EditorStudioPluginSecretStore.platform.write(value, target)
        #expect(try EditorStudioPluginSecretStore.platform.read(target) == value)
    }
    #endif
}
