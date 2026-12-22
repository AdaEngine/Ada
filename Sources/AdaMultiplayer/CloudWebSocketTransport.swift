import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

#if os(Windows)
private typealias CloudRelaySocket = WindowsRelayWebSocket
#elseif !os(WASI)
private typealias CloudRelaySocket = URLSessionWebSocketTask
#endif

/// Ticket returned by AdaEngine Cloud's create/join endpoints.
public struct CloudRelayCredentials: Sendable {
    public var url: URL
    public var connectionTicket: String

    public init(url: URL, connectionTicket: String) {
        self.url = url
        self.connectionTicket = connectionTicket
    }
}

struct CloudRelayHello: Codable, Sendable {
    var kind = "hello"
    var ticket: String
    var sessionID: UUID
    var peerID: UUID
    var role: NetworkRole
}

struct CloudRelayControl: Codable, Sendable {
    var kind: String
    var peerID: UUID?
    var message: String?
}

struct CloudRelayPacket: Codable, Sendable {
    var source: UUID?
    var target: String
    var peerID: UUID?
    var payload: Data
}

/// Reliable ordered transport backed by the AdaEngine Cloud WebSocket relay.
///
/// The connection ticket is sent as the first WebSocket message, never as part
/// of the URL. The relay reads only the outer routing envelope; `payload` is an
/// opaque AdaMultiplayer frame.
#if !os(WASI)
public actor CloudWebSocketTransport: MultiplayerTransport {
    public nonisolated let capabilities: MultiplayerTransportCapabilities = [.reliableOrdered]

    private let credentials: CloudRelayCredentials
    private let stream: AsyncStream<MultiplayerTransportEvent>
    private let continuation: AsyncStream<MultiplayerTransportEvent>.Continuation
    private let readyStream: AsyncStream<PeerID>
    private let readyContinuation: AsyncStream<PeerID>.Continuation
    private var connectionID: UUID?
    private var socket: CloudRelaySocket?
    private var receiveTask: Task<Void, Never>?

    public init(credentials: CloudRelayCredentials) {
        self.credentials = credentials
        let pair = AsyncStream<MultiplayerTransportEvent>.makeStream()
        self.stream = pair.stream
        self.continuation = pair.continuation
        let ready = AsyncStream<PeerID>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.readyStream = ready.stream
        self.readyContinuation = ready.continuation
    }

    /// The peers the relay has marked `ready`, as opposed to merely `connected`.
    ///
    /// The relay sends `ready` once a peer may receive routed packets. Events on
    /// ``eventStream()`` report both as `.connected`; a consumer that must tell
    /// them apart, such as a guest binding its host, reads this stream as well.
    public func readyPeers() -> AsyncStream<PeerID> {
        readyStream
    }

    public func eventStream() -> AsyncStream<MultiplayerTransportEvent> {
        stream
    }

    public func start(configuration: MultiplayerTransportConfiguration) async throws {
        guard connectionID == nil else {
            return
        }
        guard credentials.url.scheme == "wss" || credentials.url.scheme == "ws" else {
            throw MultiplayerError.invalidPayload
        }

        let id = UUID()
        connectionID = id
        do {
            #if os(Windows)
            let socket = try await WindowsRelayWebSocket.connect(to: credentials.url)
            #else
            let socket = URLSession.shared.webSocketTask(with: credentials.url)
            socket.resume()
            #endif
            guard connectionID == id else {
                Self.cancel(socket)
                throw CancellationError()
            }
            self.socket = socket
            try Task.checkCancellation()
            let hello = CloudRelayHello(
                ticket: credentials.connectionTicket,
                sessionID: configuration.sessionID.rawValue,
                peerID: configuration.localPeerID.rawValue,
                role: configuration.role
            )
            let encoded = try JSONEncoder().encode(hello)
            try await socket.send(.string(String(decoding: encoded, as: UTF8.self)))
            try Task.checkCancellation()
            guard connectionID == id else {
                throw CancellationError()
            }
            receiveTask = Task { [weak self] in
                await self?.receiveLoop(socket: socket, id: id)
            }
        } catch {
            if connectionID == id { await stop() }
            throw error
        }
    }

    public func send(_ payload: Data, to target: NetworkTarget) async throws {
        guard let socket else {
            throw MultiplayerError.notConnected
        }
        let route: (String, UUID?) = switch target {
        case .host: ("host", nil)
        case let .peer(peer): ("peer", peer.rawValue)
        case .allPeers: ("allPeers", nil)
        case let .allPeersExcept(peer): ("allPeersExcept", peer.rawValue)
        }
        let packet = CloudRelayPacket(
            source: nil,
            target: route.0,
            peerID: route.1,
            payload: payload
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        try await socket.send(.data(encoder.encode(packet)))
    }

    public func stop() async {
        receiveTask?.cancel()
        receiveTask = nil
        if let socket { Self.cancel(socket) }
        socket = nil
        connectionID = nil
    }

    private static func cancel(_ socket: CloudRelaySocket) {
        #if os(Windows)
        socket.cancel()
        #else
        socket.cancel(with: .normalClosure, reason: nil)
        #endif
    }

    private func receiveLoop(socket: CloudRelaySocket, id: UUID) async {
        do {
            while !Task.isCancelled {
                let message = try await socket.receive()
                guard !Task.isCancelled, connectionID == id else {
                    return
                }
                switch message {
                case let .string(text):
                    try receiveControl(Data(text.utf8))
                case let .data(data):
                    let packet = try JSONDecoder().decode(CloudRelayPacket.self, from: data)
                    guard let source = packet.source else {
                        throw MultiplayerError.invalidPayload
                    }
                    continuation.yield(
                        .received(source: PeerID(rawValue: source), payload: packet.payload)
                    )
                @unknown default:
                    throw MultiplayerError.invalidPayload
                }
            }
        } catch {
            guard !Task.isCancelled, connectionID == id else {
                return
            }
            continuation.yield(.failed(String(describing: error)))
        }
    }

    func receiveControl(_ data: Data) throws {
        let control = try JSONDecoder().decode(CloudRelayControl.self, from: data)
        switch control.kind {
        case "ready", "connected":
            guard let peer = control.peerID else {
                return
            }
            let id = PeerID(rawValue: peer)
            if control.kind == "ready" {
                readyContinuation.yield(id)
            }
            continuation.yield(.connected(id))
        case "disconnected":
            guard let peer = control.peerID else {
                return
            }
            continuation.yield(.disconnected(PeerID(rawValue: peer)))
        case "ended", "error":
            continuation.yield(.failed(control.message ?? "Cloud relay ended the session"))
        default:
            throw MultiplayerError.invalidPayload
        }
    }
}
#endif
