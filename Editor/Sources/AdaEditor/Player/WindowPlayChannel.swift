#if os(macOS) || os(Windows) || os(Linux)
#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#endif
import Dispatch
import Foundation

struct WindowPlayError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Newline-delimited messages on the private pipes inherited by a single player.
/// A per-launch marker separates replies from ordinary game output.
struct WindowPlayMessage: Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case profileCommand, profileUpdate, openPerformance
        case ready, logs, selection, stop, reload, capture, screenshot, scenario, audioMixer, result, failure
    }

    var kind: Kind
    var id: UUID?
    var body: Data?
    var detail: String?
}

struct WindowPlayFramer {
    static let maximum = 32 * 1024 * 1024
    let marker: Data
    private var buffer = Data()

    init(session: UUID) {
        marker = Data(("AdaPlay/" + session.uuidString + "/").utf8)
    }

    func encode(_ message: WindowPlayMessage) throws -> Data {
        let bytes = try JSONEncoder().encode(message)
        guard bytes.count + marker.count <= Self.maximum else {
            throw WindowPlayError(message: "Play message is too large.")
        }
        // A log without a final newline must not swallow a protocol message.
        return Data([10]) + marker + bytes + Data([10])
    }

    mutating func receive(_ data: Data, handle: (WindowPlayMessage) -> Void, log: (String) -> Void) throws {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]
            guard line.count <= Self.maximum else { throw WindowPlayError(message: "Play line too large.") }
            if line.starts(with: marker) {
                handle(try JSONDecoder().decode(WindowPlayMessage.self, from: line.dropFirst(marker.count)))
            } else if !line.isEmpty {
                log(String(bytes: line, encoding: .utf8) ?? String(bytes: line, encoding: .isoLatin1) ?? line.description)
            }
            buffer.removeSubrange(...end)
        }
        guard buffer.count <= Self.maximum else { throw WindowPlayError(message: "Unterminated Play message.") }
    }
}

final class WindowPlayChannel: Sendable {
    // Reserve the reply pipe for protocol messages. Buffered stdout from
    // app code and Metal traces must not split a large capture or reload.
    static let replies: FileHandle = {
        #if os(macOS) || os(Linux)
            let descriptor = dup(STDOUT_FILENO)
            guard descriptor >= 0 else {
                return .standardOutput
            }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            #if os(macOS)
                _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
            #else
                _ = unsafe Glibc.signal(SIGPIPE, SIG_IGN)
            #endif
            _ = dup2(STDERR_FILENO, STDOUT_FILENO)
            return handle
        #else
            return .standardOutput
        #endif
    }()

    let session: UUID
    private let output: FileHandle
    private let writer = DispatchQueue(label: "org.adaengine.play.write")

    init(session: UUID, output: FileHandle) {
        self.session = session
        self.output = output
    }

    func send(_ message: WindowPlayMessage, failed: @escaping @Sendable (String) -> Void) {
        writer.async { [session, output] in
            do {
                try output.write(contentsOf: WindowPlayFramer(session: session).encode(message))
            } catch {
                failed(error.localizedDescription)
            }
        }
    }

    func read(
        _ input: FileHandle,
        receive: @escaping @MainActor @Sendable (WindowPlayMessage) -> Void,
        log: @escaping @MainActor @Sendable (String) -> Void,
        closed: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async { [session] in
            var framer = WindowPlayFramer(session: session)
            do {
                while true {
                    let bytes = input.availableData
                    if bytes.isEmpty { break }
                    try framer.receive(bytes) { message in
                        DispatchQueue.main.async { receive(message) }
                    } log: { line in
                        DispatchQueue.main.async { log(line) }
                    }
                }
                DispatchQueue.main.async { closed(nil) }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async { closed(message) }
            }
        }
    }
}
#endif
