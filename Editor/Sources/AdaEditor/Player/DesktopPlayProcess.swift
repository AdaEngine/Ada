#if os(macOS) || os(Linux)
#if os(macOS)
import Darwin
#else
import Glibc
#endif
import Foundation

/// A single game process. Foundation closes the child's pipe ends in the
/// parent after spawn, so EOF also signals that Studio has disappeared.
final class DesktopPlayProcess: Sendable {
    private let process: Process
    let input: FileHandle
    let output: FileHandle
    let error: FileHandle
    let exit: AsyncStream<Int32>

    var processIdentifier: Int32 { process.processIdentifier }
    var isRunning: Bool { process.isRunning }

    init(executable: URL, arguments: [String], environment: [String: String], directory: URL? = nil) throws {
        let task = Process()
        task.executableURL = executable
        task.arguments = arguments
        task.environment = environment
        task.currentDirectoryURL = directory
        let commands = Pipe()
        let replies = Pipe()
        let diagnostics = Pipe()
        task.standardInput = commands
        task.standardOutput = replies
        task.standardError = diagnostics
        input = commands.fileHandleForWriting
        output = replies.fileHandleForReading
        error = diagnostics.fileHandleForReading
        // A crash between checking readiness and writing Stop must not kill Studio.
        #if os(macOS)
        guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        #else
        _ = unsafe Glibc.signal(SIGPIPE, SIG_IGN)
        #endif
        let (stream, continuation) = AsyncStream<Int32>.makeStream()
        exit = stream
        task.terminationHandler = { child in
            continuation.yield(child.terminationStatus)
            continuation.finish()
        }
        process = task
        try task.run()
    }

    func terminate() {
        if process.isRunning { process.terminate() }
    }
}
#endif
