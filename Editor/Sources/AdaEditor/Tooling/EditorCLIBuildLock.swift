#if os(macOS) || os(Windows) || os(Linux)
#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#else
import WinSDK
#endif
import Foundation

/// An advisory lock releases automatically on process exit, including SIGKILL.
struct EditorCLIBuildLock {
    #if os(Windows)
    private let handle: HANDLE

    init(at url: URL, purpose: String = "build", contentionError: (any Error)? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let path = Array(url.path.replacingOccurrences(of: "/", with: "\\").utf16) + [0]
        let handle = path.withUnsafeBufferPointer {
            CreateFileW($0.baseAddress, DWORD(GENERIC_READ) | DWORD(GENERIC_WRITE), 0, nil, DWORD(OPEN_ALWAYS), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else {
            if GetLastError() == DWORD(ERROR_SHARING_VIOLATION), let contentionError { throw contentionError }
            throw EditorCLIError.environment("Cannot acquire the \(purpose) lock: \(url.path)")
        }
        self.handle = handle
    }

    func release() { CloseHandle(handle) }
    #else
    private let descriptor: Int32

    init(at url: URL, purpose: String = "build", contentionError: (any Error)? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw EditorCLIError.environment("Cannot open the \(purpose) lock: \(url.path)") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let reason = errno
            close(descriptor)
            if reason == EWOULDBLOCK, let contentionError { throw contentionError }
            throw EditorCLIError.environment("Cannot acquire the \(purpose) lock: \(url.path)")
        }
        self.descriptor = descriptor
    }

    func release() {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
    #endif
}
#endif
