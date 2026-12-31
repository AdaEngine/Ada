#if os(Windows) || os(Linux)
import Dispatch
import Foundation
#if os(Linux)
import Glibc
#endif

/// One supervised child per take. The session serializes transactions and each
/// request has one bounded response. Killing the child unblocks both pipe ends.
final class EditorSpeechWorker: Sendable {
    enum Failure: Error { case launch, protocolViolation, timeout, exited }

    private let input: FileHandle
    private let output: FileHandle
    private let io = DispatchQueue(label: "org.adaengine.voice.pipe", qos: .userInitiated)
    private let exit: Task<Int32, Never>
    #if os(Windows)
    private let process: EditorWindowsProcess
    #else
    private let process: Process
    #endif

    init(executable: URL, language: String) throws {
        let directory = executable.deletingLastPathComponent()
        #if os(Windows)
        let environment = ProcessInfo.processInfo.environment.filter {
            ["systemroot", "windir"].contains($0.key.lowercased())
        }
        let child = try EditorWindowsProcess(
            executable: executable,
            arguments: [language],
            directory: directory,
            environment: environment,
            superviseTree: true
        )
        process = child
        input = child.input
        output = child.output
        exit = Task {
            // The worker never writes diagnostic audio or text.
            try? child.error.close()
            for await status in child.exit { return status }
            return -1
        }
        #else
        let child = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        child.executableURL = executable
        child.currentDirectoryURL = directory
        child.arguments = [language]
        child.environment = [:]
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
        let completion = AsyncStream<Int32>.makeStream()
        child.terminationHandler = { process in
            completion.continuation.yield(process.terminationStatus)
            completion.continuation.finish()
        }
        try child.run()
        process = child
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        exit = Task {
            for await status in completion.stream { return status }
            return -1
        }
        #endif
    }

    func terminate() {
        guard process.isRunning else {
            return
        }
        #if os(Windows)
        process.terminate()
        #else
        let pid = process.processIdentifier
        if pid > 0 { _ = kill(getpgid(pid) == pid ? -pid : pid, SIGKILL) }
        #endif
    }

    func stop() async {
        terminate()
        _ = await exit.value
        await withCheckedContinuation { continuation in
            io.async { [input, output] in
                try? input.close()
                try? output.close()
                continuation.resume()
            }
        }
    }

    /// nil reads the initial greeting. Empty data drains the last words.
    func exchange(_ payload: Data?) async throws -> Data {
        guard (payload?.count ?? 0) <= 16_384 else { throw Failure.protocolViolation }
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask { [self] in
                    let data: Data = try await withCheckedThrowingContinuation { continuation in
                        io.async { [self] in
                            continuation.resume(with: Result { try transact(payload) })
                        }
                    }
                    if payload?.isEmpty == true, await exit.value != 0 { throw Failure.exited }
                    return data
                }
                group.addTask { [self] in
                    try await Task.sleep(for: .seconds(10))
                    terminate()
                    throw Failure.timeout
                }
                defer { group.cancelAll() }
                guard let response = try await group.next() else { throw Failure.exited }
                try Task.checkCancellation()
                return response
            }
        } onCancel: { self.terminate() }
    }

    private func transact(_ payload: Data?) throws -> Data {
        if let payload {
            var size = UInt32(payload.count).littleEndian
            var request = withUnsafeBytes(of: &size) { Data($0) }
            request.append(payload)
            try write(request)
        }
        let header = try readExactly(4)
        let count = header.reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard (1...262_144).contains(count) else { throw Failure.protocolViolation }
        return try readExactly(count)
    }

    private func readExactly(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let next = try output.read(upToCount: count - data.count), !next.isEmpty else {
                throw Failure.exited
            }
            data.append(next)
        }
        return data
    }

    private func write(_ data: Data) throws {
        #if os(Linux)
        // Keep a broken pipe local to this synchronous write, never change the
        // signal disposition for the rest of the editor or another worker.
        var mask = sigset_t()
        var old = sigset_t()
        sigemptyset(&mask)
        sigaddset(&mask, SIGPIPE)
        guard pthread_sigmask(SIG_BLOCK, &mask, &old) == 0 else { throw Failure.exited }
        defer {
            if sigismember(&old, SIGPIPE) == 0 {
                var timeout = timespec()
                _ = sigtimedwait(&mask, nil, &timeout)
            }
            pthread_sigmask(SIG_SETMASK, &old, nil)
        }
        #endif
        try input.write(contentsOf: data)
    }
}
#endif
