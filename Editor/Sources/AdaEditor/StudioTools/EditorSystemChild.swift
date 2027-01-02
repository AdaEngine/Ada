#if canImport(CStudioSystem)
import CStudioSystem
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Dispatch
import Foundation
import Synchronization

/// One child, supervised from creation through the last pipe read. Blocking pipe
/// operations use dedicated queues, leaving the editor and Swift executor free.
final class EditorSystemChild: Sendable {
    typealias Failure = EditorSystemError

    private let input: FileHandle
    private let output: FileHandle
    private let error: FileHandle
    private let writes = DispatchQueue(label: "org.adaengine.plugin.input")
    private let stdout = DispatchQueue(label: "org.adaengine.plugin.output")
    private let stderr = DispatchQueue(label: "org.adaengine.plugin.error")
    private let stop: @Sendable () -> Void
    let exit: Task<Int32, Never>

    #if (os(Windows) || os(Linux)) && arch(x86_64)
    /// Re-enter Studio itself. No package or script can name the helper.
    static func nativeHelper() throws -> EditorSystemChild {
        guard let studio = Bundle.main.executableURL else { throw Failure.unavailable }
        let current = studio.resolvingSymlinksInPath()
        let url = try Self.helperExecutable(current)
        return try EditorSystemChild(
            executable: url,
            expected: nil,
            arguments: [EditorNativeProtocol.marker],
            directory: url.deletingLastPathComponent(),
            reentering: url == current
        )
    }

    private static func helperExecutable(_ main: URL) throws -> URL {
        let current = main.resolvingSymlinksInPath()
        // SwiftPM links the host into a runner that lacks Studio's entry point.
        // Re-entering that runner would start the entire suite in the child.
        guard current.pathExtension == "xctest" || current.lastPathComponent == "AdaEditorPackageTests.exe" else {
            return current
        }
        #if os(Windows)
        let name = "AdaEditor.exe"
        #else
        let name = "AdaEditor"
        #endif
        let sibling = current.deletingLastPathComponent().appendingPathComponent(name)
        guard FileManager.default.isExecutableFile(atPath: sibling.path) else { throw Failure.unavailable }
        return sibling
    }
    #endif

    /// Hold the file used for hashing through launch. Windows denies write and
    /// delete sharing. Linux executes the opened inode using /proc/self/fd.
    convenience init(executable: URL, digest: String, arguments: [String], directory: URL) throws {
        try self.init(executable: executable, expected: digest, arguments: arguments, directory: directory, reentering: false)
    }

    private init(executable: URL, expected: String?, arguments: [String], directory: URL, reentering: Bool) throws {
        var file: OpaquePointer?
        let opened = unsafe ada_fs_read(executable.deletingLastPathComponent().path, executable.lastPathComponent, 0, &file)
        guard opened == 0, let file else { throw Failure.changed }
        defer { unsafe ada_fs_close(file) }
        // A release can be larger than the cap for a user-selected binary.
        // Never hash the running Studio image twice just to compare it to itself.
        if let expected {
            try Self.verify(file, digest: expected)
        }
        try Task.checkCancellation()
        #if os(Windows)
        // The helper needs the same Swift runtime search path as Studio.
        // Ordinary approved programs always receive the smaller environment.
        let keys = expected == nil ? ["systemroot", "windir", "path"] : ["systemroot", "windir"]
        let environment = ProcessInfo.processInfo.environment.filter { keys.contains($0.key.lowercased()) }
        let process = try EditorWindowsProcess(
            executable: executable,
            arguments: arguments,
            directory: directory,
            environment: environment,
            superviseTree: true
        )
        input = process.input
        output = process.output
        error = process.error
        stop = { process.terminate() }
        exit = Task.detached {
            defer { process.terminate() }
            for await code in process.exit { return code }
            return -1
        }
        #else
        var vector: [UInt8] = []
        for argument in arguments {
            guard !argument.utf8.contains(0) else { throw Failure.invalid }
            vector.append(contentsOf: argument.utf8)
            vector.append(0)
        }
        let launchMode: Int32 = reentering ? 1 : (expected == nil ? 2 : 0)
        var child = ada_child()
        let result = vector.withUnsafeBufferPointer { bytes in
            unsafe ada_child_launch(ada_fs_descriptor(file), executable.path, directory.path, bytes.baseAddress, bytes.count, launchMode, &child)
        }
        guard result == 0 else { throw Failure.unavailable }
        input = FileHandle(fileDescriptor: child.input, closeOnDealloc: true)
        output = FileHandle(fileDescriptor: child.output, closeOnDealloc: true)
        error = FileHandle(fileDescriptor: child.error, closeOnDealloc: true)
        let pid = child.pid
        let lifetime = ProcessGroup()
        stop = { lifetime.stop(pid) }
        exit = Task.detached {
            await withCheckedContinuation { completion in
                DispatchQueue.global(qos: .utility).async {
                    ada_child_wait(pid)
                    completion.resume(returning: lifetime.reap(pid))
                }
            }
        }
        #endif
    }

    private static func verify(_ file: OpaquePointer, digest: String) throws {
        var hasher = SHA256()
        var size = 0
        var buffer = [UInt8](repeating: 0, count: 262_144)
        while true {
            try Task.checkCancellation()
            var count: UInt32 = 0
            let length = UInt32(buffer.count)
            guard unsafe ada_fs_next(file, &buffer, length, &count) == 0 else { throw Failure.changed }
            if count == 0 { break }
            size += Int(count)
            guard size <= 512 * 1_048_576 else { throw Failure.limit }
            hasher.update(data: Data(buffer.prefix(Int(count))))
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard size > 0, actual == digest else { throw Failure.changed }
    }

    #if !os(Windows)
    private final class ProcessGroup: Sendable {
        private let reaped = Mutex(false)

        func stop(_ pid: Int32) {
            reaped.withLock { done in if !done { ada_child_stop(pid) } }
        }

        func reap(_ pid: Int32) -> Int32 {
            reaped.withLock { done in
                ada_child_stop(pid)
                done = true
                return ada_child_reap(pid)
            }
        }
    }
    #endif

    deinit { stop() }

    func terminate() { stop() }

    func read(errorStream: Bool = false) async throws -> Data {
        let handle = errorStream ? error : output
        let queue = errorStream ? stderr : stdout
        return try await withCheckedThrowingContinuation { completion in
            queue.async {
                #if os(Windows)
                completion.resume(returning: handle.availableData)
                #else
                var chunk = [UInt8](repeating: 0, count: 16_384)
                var count: UInt32 = 0
                let result = unsafe ada_child_read(handle.fileDescriptor, &chunk, 16_384, &count)
                if result == 0 {
                    completion.resume(returning: Data(chunk.prefix(Int(count))))
                } else {
                    completion.resume(throwing: Failure.io)
                }
                #endif
            }
        }
    }

    func send(_ bytes: Data?) async throws {
        try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
            writes.async { [input] in
                completion.resume(with: Result {
                    guard let bytes else {
                        try input.close()
                        return
                    }
                    #if os(Windows)
                    try input.write(contentsOf: bytes)
                    #else
                    let result = bytes.withUnsafeBytes { data in
                        unsafe ada_child_write(input.fileDescriptor, data.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count))
                    }
                    guard result == 0 else { throw Failure.closed }
                    #endif
                })
            }
        }
    }
}
#endif
