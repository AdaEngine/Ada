import Foundation

/// Snapshot reads run away from the editor actor and are compared across a save burst.
actor EditorSessionProjectReader {
    private let read: @Sendable () throws -> EditorSessionSnapshot
    private let wait: @Sendable () async throws -> Void

    init(
        read: @escaping @Sendable () throws -> EditorSessionSnapshot,
        wait: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(150)) }
    ) {
        self.read = read
        self.wait = wait
    }

    init(root: URL) {
        self.init(read: { try EditorSessionSnapshot.read(from: root) })
    }

    func stableSnapshot() async throws -> EditorSessionSnapshot? {
        let first = try read()
        try await wait()
        try Task.checkCancellation()
        let second = try read()
        return first == second ? second : nil
    }
}
