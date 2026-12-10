import Foundation
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Native session save stability")
struct EditorSessionChangesTests {
    private final class Source: Sendable {
        private let versions: Mutex<[EditorSessionSnapshot]>

        init(_ content: [String]) {
            versions = Mutex(content.map {
                EditorSessionSnapshot(
                    project: .init(title: "Project", files: ["Sources/Main.ada": Data($0.utf8)]),
                    skippedFileCount: 0
                )
            })
        }

        func read() throws -> EditorSessionSnapshot {
            try versions.withLock {
                guard !$0.isEmpty else { throw EditorSessionSnapshotError.invalidProject }
                return $0.removeFirst()
            }
        }
    }

    @Test("a file that changes during the debounce is held until the next save")
    func waitsForStableBytes() async throws {
        let source = Source(["partial", "complete", "complete", "complete"])
        let reader = EditorSessionProjectReader(read: source.read, wait: {})
        #expect(try await reader.stableSnapshot() == nil)
        #expect(try await reader.stableSnapshot()?.project.files["Sources/Main.ada"] == Data("complete".utf8))
    }
}
