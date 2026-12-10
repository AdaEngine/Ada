//
//  EditorSessionRelayClientTests.swift
//  AdaEditorTests
//

import AdaMultiplayer
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Session relay client")
struct EditorSessionRelayClientTests {
    private struct Call: Equatable {
        var path: String
        var purpose: String?
        var joinCode: String?
        var authenticated: Bool
    }

    private final class Recorder: @unchecked Sendable {
        var calls: [Call] = []
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let local = URL(string: "http://127.0.0.1:48102")!
    private let cloud = URL(string: "https://cloud.example.test")!

    private func response(
        code: String? = "K7QM4ZPX",
        relay: String = "wss://relay.example.test/v1/relay",
        ticket: String = "ticket",
        expires: Double = 1_800_007_200
    ) -> EditorCloudValue {
        var value: EditorCloudValue = [
            "sessionID": .string("11111111-1111-1111-1111-111111111111"),
            "peerID": .string("22222222-2222-2222-2222-222222222222"),
            "connectionTicket": .string(ticket),
            "relayURL": .string(relay),
            "expiresAt": .number(expires)
        ]
        if let code, case var .object(fields) = value {
            fields["joinCode"] = .string(code)
            value = .object(fields)
        }
        return value
    }

    private func client(
        server: URL? = nil,
        signedIn: Bool = true,
        recorder: Recorder = Recorder(),
        reply: @escaping @MainActor @Sendable () throws -> EditorCloudValue
    ) -> EditorSessionRelayClient {
        var client = EditorSessionRelayClient(server: server ?? cloud)
        client.isSignedIn = { signedIn }
        client.api = { path, body, authenticated in
            recorder.calls.append(
                Call(path: path, purpose: body["purpose"].string, joinCode: body["joinCode"].string, authenticated: authenticated)
            )
            return try reply()
        }
        return client
    }

    @Test("create asks for an editor room with the account")
    func createDeclaresEditorPurpose() async throws {
        let recorder = Recorder()
        let room = try await client(recorder: recorder) { response() }.create(now: now)
        #expect(recorder.calls == [Call(path: "/multiplayer/sessions", purpose: "editor", joinCode: nil, authenticated: true)])
        #expect(room.joinCode == "K7QM4ZPX")
        #expect(room.role == .host)
        #expect(room.relay.connectionTicket == "ticket")
    }

    @Test("join normalizes the code and still needs the account")
    func joinNormalizesCode() async throws {
        let recorder = Recorder()
        let room = try await client(recorder: recorder) { response(code: nil) }.join(code: "k7qm-4zpx", now: now)
        #expect(recorder.calls == [Call(path: "/multiplayer/join", purpose: "editor", joinCode: "K7QM4ZPX", authenticated: true)])
        #expect(room.role == .peer)
    }

    @Test("a malformed code never reaches the relay")
    func badCodeIsRefusedLocally() async {
        let recorder = Recorder()
        await #expect(throws: EditorSessionRelayError(reason: .noSessionWithCode)) {
            _ = try await client(recorder: recorder) { response() }.join(code: "SHORT", now: now)
        }
        #expect(recorder.calls.isEmpty)
    }

    @Test("signed out: no request is made")
    func signedOut() async {
        let recorder = Recorder()
        await #expect(throws: EditorSessionRelayError(reason: .notSignedIn)) {
            _ = try await client(signedIn: false, recorder: recorder) { response() }.create(now: now)
        }
        await #expect(throws: EditorSessionRelayError(reason: .notSignedIn)) {
            _ = try await client(signedIn: false, recorder: recorder) { response() }.join(code: "K7QM4ZPX", now: now)
        }
        #expect(recorder.calls.isEmpty)
    }

    @Test("Cloud answers map to specific reasons")
    func statusMapping() async {
        await #expect(throws: EditorSessionRelayError(reason: .noSessionWithCode)) {
            _ = try await client { throw EditorCloudAccount.CloudError.http(404, "no") }.join(code: "K7QM4ZPX", now: now)
        }
        await #expect(throws: EditorSessionRelayError(reason: .relayUnavailable)) {
            _ = try await client { throw EditorCloudAccount.CloudError.http(404, "no") }.create(now: now)
        }
        await #expect(throws: EditorSessionRelayError(reason: .relayUnavailable)) {
            _ = try await client { throw EditorCloudAccount.CloudError.http(503, "down") }.join(code: "K7QM4ZPX", now: now)
        }
        await #expect(throws: EditorSessionRelayError(reason: .notSignedIn)) {
            _ = try await client { throw EditorCloudAccount.CloudError.http(401, "no") }.create(now: now)
        }
    }

    @Test("a room that fails validation is refused")
    func responseValidation() async {
        let bad: [EditorCloudValue] = [
            response(relay: "ws://relay.example.test/v1/relay"),
            response(relay: "wss://user:pass@relay.example.test/v1/relay"),
            response(relay: "wss://relay.example.test/v1/relay?x=1"),
            response(ticket: ""),
            response(ticket: String(repeating: "t", count: 1025)),
            response(expires: 1_700_000_000),
            response(code: "SHORT")
        ]
        for value in bad {
            await #expect(throws: EditorSessionRelayError(reason: .relayUnavailable)) {
                _ = try await client { value }.create(now: now)
            }
        }
    }

    @Test("a plain socket is accepted only for a local test server")
    func localRelay() async throws {
        let room = try await client(server: local) { response(relay: "ws://127.0.0.1:48100/v1/relay") }.create(now: now)
        #expect(room.relay.url.scheme == "ws")
        await #expect(throws: EditorSessionRelayError(reason: .relayUnavailable)) {
            _ = try await client(server: cloud) { response(relay: "ws://127.0.0.1:48100/v1/relay") }.create(now: now)
        }
    }
}
