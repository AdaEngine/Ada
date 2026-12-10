@testable import AdaMultiplayer
import Foundation
import Testing

@Suite("Cloud relay control frames")
struct CloudWebSocketTransportTests {
    private let peer = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

    private func transport() -> CloudWebSocketTransport {
        CloudWebSocketTransport(
            credentials: CloudRelayCredentials(url: URL(string: "wss://relay.example.test/v1/relay")!, connectionTicket: "ticket")
        )
    }

    private func control(_ kind: String, peer: UUID?) -> Data {
        var fields = ["kind": kind]
        if let peer {
            fields["peerID"] = peer.uuidString
        }
        return (try? JSONSerialization.data(withJSONObject: fields)) ?? Data()
    }

    private func next<T: Sendable>(_ stream: AsyncStream<T>) async -> T? {
        await withTaskGroup(of: T?.self) { tasks in
            tasks.addTask {
                var iterator = stream.makeAsyncIterator()
                return await iterator.next()
            }
            tasks.addTask {
                try? await Task.sleep(for: .seconds(1))
                return nil
            }
            let result = await tasks.next()
            tasks.cancelAll()
            return result.flatMap { $0 }
        }
    }

    @Test("ready is reported as connected and as ready")
    func readyIsDistinguishable() async throws {
        let transport = transport()
        let events = await transport.eventStream()
        let ready = await transport.readyPeers()
        try await transport.receiveControl(control("ready", peer: peer))
        guard case let .connected(connected)? = await next(events) else {
            Issue.record("ready must still surface as a connected event")
            return
        }
        #expect(connected.rawValue == peer)
        #expect(await next(ready)?.rawValue == peer)
    }

    @Test("connected is not ready")
    func connectedIsNotReady() async throws {
        let transport = transport()
        let events = await transport.eventStream()
        let ready = await transport.readyPeers()
        try await transport.receiveControl(control("connected", peer: peer))
        guard case let .connected(first)? = await next(events) else {
            Issue.record("connected must surface as a connected event")
            return
        }
        #expect(first.rawValue == peer)
        #expect(await next(ready) == nil)
    }

    @Test("a ready frame without a peer is ignored")
    func readyWithoutPeer() async throws {
        let transport = transport()
        let ready = await transport.readyPeers()
        try await transport.receiveControl(control("ready", peer: nil))
        #expect(await next(ready) == nil)
    }
}

#if os(Windows)
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_WINDOWS_RELAY_TEST_URL"] != nil))
struct WindowsRelayFrameTests {
    private func endpoint() throws -> URL {
        let address = try #require(ProcessInfo.processInfo.environment["ADAENGINE_WINDOWS_RELAY_TEST_URL"])
        return try #require(URL(string: address))
    }

    @Test
    func exchangesLargeAndFragmentedFrames() async throws {
        let connection = CloudWebSocketTransport(credentials: .init(url: try endpoint(), connectionTicket: "fixture-ticket"))
        let events = await connection.eventStream()
        try await connection.start(configuration: .init(role: .peer, sessionID: SessionID(), localPeerID: PeerID()))
        let result = try await withThrowingTaskGroup(of: Data?.self) { tasks in
            tasks.addTask {
                for await event in events {
                    switch event {
                    case .connected:
                        try await connection.send(Data(repeating: 255, count: 96 * 1024), to: .host)
                    case let .received(_, payload):
                        return payload
                    case let .failed(message):
                        Issue.record(Comment(rawValue: message))
                        return nil
                    case .disconnected:
                        return nil
                    }
                }
                return nil
            }
            tasks.addTask {
                try await Task.sleep(for: .seconds(5))
                return nil
            }
            defer { tasks.cancelAll() }
            return try await tasks.next().flatMap { $0 }
        }
        await connection.stop()
        #expect(result == Data(repeating: 102, count: 96 * 1024))
    }

    @Test
    func cancelsPendingReceive() async throws {
        let socket = try await WindowsRelayWebSocket.connect(to: endpoint())
        let reader = Task { try await socket.receive() }
        try await Task.sleep(for: .milliseconds(50))
        reader.cancel()
        await #expect(throws: CancellationError.self) {
            try await reader.value
        }
    }
}
#endif
