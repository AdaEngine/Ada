#if canImport(CStudioSystem)
import AdaScripting
import CStudioSystem
import Dispatch
import Foundation

/// The queue serializes TLS state, writes and bounded read polls. The only
/// concurrent operation is the atomic cancellation flag in CStudioSystem.
private final class EditorSocketStream: @unchecked Sendable {
    typealias Failure = EditorSystemError

    enum Packet: Sendable { case pending, accepted, closed, data(Data) }

    private let queue = DispatchQueue(label: "org.adaengine.plugin.socket")
    private let handle: OpaquePointer

    init() throws {
        guard let handle = ada_net_create() else { throw Failure.unavailable }
        self.handle = handle
    }

    deinit { unsafe ada_net_destroy(handle) }
    func cancel() { unsafe ada_net_cancel(handle) }

    private func perform<T: Sendable>(_ operation: @escaping @Sendable (OpaquePointer) throws -> T) async throws -> T {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    continuation.resume(returning: try operation(handle))
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private static func check(_ code: Int32) throws {
        switch Int(code) {
        case ADA_OS_OK: break
        case ADA_OS_DENIED: throw Failure.denied
        case ADA_OS_LIMIT: throw Failure.limit
        case ADA_OS_TIMEOUT: throw Failure.timeout
        case ADA_OS_CLOSED: throw Failure.closed
        case ADA_OS_CANCELLED: throw CancellationError()
        default: throw Failure.transport
        }
    }

    func open(_ peer: EditorSystemManifest.Peer) async throws {
        let mode: Int
        switch (peer.direction, peer.transport) {
        case (.listen, _): mode = ADA_NET_LISTEN
        case (.bind, _): mode = ADA_NET_BIND
        case (_, .udp): mode = ADA_NET_UDP
        case (_, .tls), (_, .wss): mode = ADA_NET_TLS
        default: mode = ADA_NET_STREAM
        }
        try await perform { handle in
            try unsafe Self.check(ada_net_open(handle, peer.host, UInt16(peer.port), Int32(mode)))
        }
    }

    func send(_ bytes: Data) async throws {
        try await perform { handle in
            let result = bytes.withUnsafeBytes { data in
                unsafe ada_net_send(handle, data.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count))
            }
            try Self.check(result)
        }
    }

    func receive() async throws -> Packet {
        try await perform { handle in
            var buffer = Data(count: 65_536)
            var size: UInt32 = 0
            let result = buffer.withUnsafeMutableBytes { bytes in
                unsafe ada_net_receive(handle, bytes.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count), &size)
            }
            switch Int(result) {
            case ADA_NET_AGAIN: return .pending
            case ADA_NET_ACCEPTED: return .accepted
            case ADA_OS_CLOSED: return .closed
            default:
                try Self.check(result)
                buffer.count = Int(size)
                return .data(buffer)
            }
        }
    }
}

actor EditorSystemSockets {
    typealias Value = AdaScriptSystemValue
    typealias Failure = EditorSystemError
    typealias Peer = EditorSystemManifest.Peer

    private struct Connection {
        let stream: EditorSocketStream
        let web: Bool
        var remaining = 64 * 1_024 * 1_024
        var closing: Task<Void, any Error>?
    }

    private var connections: [UUID: Connection] = [:]
    private var reservations = 0

    func execute(_ job: EditorSystemJob) async throws -> Value {
        if let id = job.arguments.first?.ticket {
            return try await control(job, id: id)
        }
        guard let peer = job.access.manifest.peers?.first(where: { $0.id == job.arguments.first?.string }),
              job.operation == "sockets." + peer.direction.rawValue else { throw Failure.denied }
        guard reservations < 8 else { throw Failure.limit }
        let stream = try EditorSocketStream()
        reservations += 1
        defer {
            reservations -= 1
            connections[job.id] = nil
            stream.cancel()
        }
        return try await withTaskCancellationHandler {
            try await stream.open(peer)
            var frames = EditorSocketFrames()
            let web = peer.transport == .ws || peer.transport == .wss
            if web {
                try await job.access.check()
                try await stream.send(frames.request(peer))
                let deadline = ContinuousClock.now.advanced(by: .seconds(10))
                handshake: while ContinuousClock.now < deadline {
                    switch try await stream.receive() {
                    case .pending: continue
                    case .data(let data):
                        if try frames.upgrade(data) { break handshake }
                    default: throw Failure.response
                    }
                }
                guard ContinuousClock.now < deadline else { throw Failure.timeout }
            }
            try await job.access.check()
            connections[job.id] = Connection(stream: stream, web: web)
            try await job.emit(.ready)
            try await pump(job, stream: stream, web: web, frames: frames)
            try await connections[job.id]?.closing?.value
            return .null
        } onCancel: { stream.cancel() }
    }

    private func pump(_ job: EditorSystemJob, stream: EditorSocketStream, web: Bool, frames initial: EditorSocketFrames) async throws {
        var frames = initial
        var remaining = 64 * 1_024 * 1_024
        var events = 65_536
        let deadline = ContinuousClock.now.advanced(by: .seconds(3_600))
        while connections[job.id]?.closing == nil {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            if web, let output = try frames.next() {
                switch output {
                case .message(let value): try await job.emit(.data, value)
                case .reply(let frame): try await stream.send(frame)
                case .close(let frame):
                    try await stream.send(frame)
                    return
                }
                continue
            }
            let packet = try await stream.receive()
            guard connections[job.id]?.closing == nil else {
                return
            }
            switch packet {
            case .pending: continue
            case .closed:
                if web { throw Failure.interrupted }
                return
            case .accepted:
                try await job.emit(.progress, .string("accepted"))
            case .data(let data):
                guard remaining >= data.count, events > 0 else { throw Failure.limit }
                remaining -= data.count
                events -= 1
                if web {
                    try frames.append(data)
                } else { try await job.emit(.data, .bytes(data)) }
            }
        }
    }

    private func control(_ job: EditorSystemJob, id: UUID) async throws -> Value {
        guard var connection = connections[id], connection.closing == nil else { throw Failure.expired }
        if job.operation == "sockets.close" {
            let closing = Task { [connection] in
                if connection.web {
                    try await connection.stream.send(EditorSocketFrames.encode(Data([3, 232]), opcode: 8))
                }
            }
            connections[id]?.closing = closing
            try await closing.value
            return .bool(true)
        }
        let bytes: Data
        if job.operation == "sockets.sendText", let text = job.arguments[1].string, connection.web {
            bytes = try EditorSocketFrames.encode(Data(text.utf8), opcode: 1)
        } else if job.operation == "sockets.send", let data = job.arguments[1].data {
            bytes = connection.web ? try EditorSocketFrames.encode(data, opcode: 2) : data
        } else { throw Failure.denied }
        guard bytes.count <= connection.remaining else { throw Failure.limit }
        connection.remaining -= bytes.count
        connections[id] = connection
        try await connection.stream.send(bytes)
        return .bool(true)
    }
}
#endif
