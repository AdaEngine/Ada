//
//  EditorSessionRelayClient.swift
//  AdaEditor
//
//  Creates and joins editor-purpose rooms on the Ada Cloud multiplayer relay.
//  Mirrors `EditorCommunityMultiplayerClient`, which creates game rooms.
//

import AdaMultiplayer
import Foundation

/// A room the relay has opened for this participant.
struct EditorSessionRoom: Sendable {
    let sessionID: UUID
    let peerID: UUID
    /// Present for the host only.
    let joinCode: String?
    let expiresAt: Date
    let relay: CloudRelayCredentials
    let role: NetworkRole
}

struct EditorSessionRelayError: Error, Equatable {
    let reason: EditorSessionEndReason
}

@MainActor
struct EditorSessionRelayClient {
    typealias API = @MainActor @Sendable (_ path: String, _ body: EditorCloudValue, _ authenticated: Bool) async throws -> EditorCloudValue

    let server: URL
    /// Replaces the Cloud account's request, for tests.
    var api: API?
    var isSignedIn: @MainActor @Sendable () -> Bool = { EditorCloudAccount.shared.accountID != nil }

    func create(now: Date = Date()) async throws -> EditorSessionRoom {
        try await room(path: "/multiplayer/sessions", body: ["purpose": "editor"], role: .host, now: now)
    }

    func join(code: String, now: Date = Date()) async throws -> EditorSessionRoom {
        guard let invite = EditorSessionInvite(code: code) else {
            throw EditorSessionRelayError(reason: .noSessionWithCode)
        }
        return try await room(path: "/multiplayer/join", body: ["purpose": "editor", "joinCode": .string(invite.code)], role: .peer, now: now)
    }

    private func room(path: String, body: EditorCloudValue, role: NetworkRole, now: Date) async throws -> EditorSessionRoom {
        guard isSignedIn() else { throw EditorSessionRelayError(reason: .notSignedIn) }
        let value: EditorCloudValue
        do {
            if let api {
                value = try await api(path, body, true)
            } else {
                let account = EditorCloudAccount.shared
                let separators = CharacterSet(charactersIn: "/")
                guard account.server.trimmingCharacters(in: separators) == server.absoluteString.trimmingCharacters(in: separators) else {
                    throw EditorSessionRelayError(reason: .notSignedIn)
                }
                value = try await account.request(path, method: "POST", body: body)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as EditorSessionRelayError {
            throw error
        } catch let EditorCloudAccount.CloudError.http(status, message) {
            let reason: EditorSessionEndReason = switch status {
            case 401: .notSignedIn
            case 404 where role == .peer && message != "Cloud request failed (404)": .noSessionWithCode
            case 409 where role == .peer && message == "Session is full": .full
            case 409 where role == .peer && message == "This code belongs to a different kind of session": .noSessionWithCode
            case 410 where role == .peer: .expired
            default: .relayUnavailable
            }
            throw EditorSessionRelayError(reason: reason)
        } catch {
            throw EditorSessionRelayError(reason: .relayUnavailable)
        }

        try Task.checkCancellation()
        let expires = value["expiresAt"].seconds
        let code = value["joinCode"].string.flatMap { EditorSessionInvite(code: $0)?.code }
        guard let session = value["sessionID"].string.flatMap(UUID.init(uuidString:)),
              let peer = value["peerID"].string.flatMap(UUID.init(uuidString:)),
              let ticket = value["connectionTicket"].string, !ticket.isEmpty, ticket.utf8.count <= 1024,
              let url = value["relayURL"].string.flatMap({ URL(string: $0) }), permitsRelay(url),
              expires.isFinite, expires > now.timeIntervalSince1970,
              value["purpose"].string.map({ $0 == "editor" }) ?? true,
              role == .peer || code != nil else {
            throw EditorSessionRelayError(reason: .relayUnavailable)
        }
        return EditorSessionRoom(
            sessionID: session, peerID: peer, joinCode: role == .host ? code : nil,
            expiresAt: Date(timeIntervalSince1970: expires), relay: .init(url: url, connectionTicket: ticket), role: role
        )
    }

    private func permitsRelay(_ url: URL) -> Bool {
        guard let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            return false
        }
        return url.scheme == "wss" || (url.scheme == "ws" && server.scheme == "http" && host == server.host
            && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host))
    }
}
