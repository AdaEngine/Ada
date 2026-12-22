//
//  EditorSessionHardeningTests.swift
//  AdaEditorTests
//
//  Gaps found in the adopted prototype (research.md D2). Each test failed before
//  the fix in `EditorSessionProtocol.swift` / `EditorSessionGuest.swift`.
//

import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite("Session protocol hardening")
struct EditorSessionHardeningTests {
    private let host = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

    private func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    private func begin(_ type: String, revision: Int, files: [(String, Data)], removed: [String] = []) -> Data {
        json([
            "v": 1, "type": type, "revision": revision, "title": "Project",
            "files": files.map { ["path": $0.0, "size": $0.1.count, "sha256": sha($0.1)] as [String: Any] },
            "removed": removed
        ])
    }

    private func chunk(revision: Int, path: String, index: Int = 0, data: Data) -> Data {
        let header = json(["v": 1, "type": "snapshot.chunk", "revision": revision, "path": path, "index": index])
        var frame = Data([1])
        withUnsafeBytes(of: UInt32(header.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(header)
        frame.append(data)
        return frame
    }

    private func admittedGuest() -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: UUID(), name: "Anna")
        guest.connected(host: host)
        return guest
    }

    @Test("a revision at the top of the integer range does not trap the guest")
    func revisionOverflow() {
        var guest = admittedGuest()
        guest.receive(from: host, payload: begin("snapshot.begin", revision: Int.max, files: []))
        #expect(guest.state == .failed)
    }

    @Test("a revision above the browser's safe range is refused")
    func revisionAboveSafeRange() {
        var guest = admittedGuest()
        guest.receive(from: host, payload: begin("snapshot.begin", revision: 9_007_199_254_740_992, files: []))
        #expect(guest.state == .failed)
    }

    @Test("a path that differs only in case from an earlier file is refused")
    func caseCollisionAcrossRevisions() {
        var guest = admittedGuest()
        let first = Data("one".utf8)
        guest.receive(from: host, payload: begin("snapshot.begin", revision: 1, files: [("Sources/A.ada", first)]))
        guest.receive(from: host, payload: chunk(revision: 1, path: "Sources/A.ada", data: first))
        #expect(guest.state == .live)

        let second = Data("two".utf8)
        guest.receive(from: host, payload: begin("files.changed", revision: 2, files: [("Sources/a.ada", second)]))
        guest.receive(from: host, payload: chunk(revision: 2, path: "Sources/a.ada", data: second))
        #expect(guest.state == .failed)
    }

    @Test("replacing a file in a later revision still works")
    func laterRevisionReplacesFile() {
        var guest = admittedGuest()
        let first = Data("one".utf8)
        let second = Data("two".utf8)
        guest.receive(from: host, payload: begin("snapshot.begin", revision: 1, files: [("Sources/a.ada", first)]))
        guest.receive(from: host, payload: chunk(revision: 1, path: "Sources/a.ada", data: first))
        guest.receive(from: host, payload: begin("files.changed", revision: 2, files: [("Sources/a.ada", second)]))
        guest.receive(from: host, payload: chunk(revision: 2, path: "Sources/a.ada", data: second))
        #expect(guest.state == .live)
        #expect(guest.project?.files["Sources/a.ada"] == second)
    }

    @Test("an in-flight project allows one following revision while keeping a finite backlog")
    func pendingMemoryIsBounded() {
        var guest = admittedGuest()
        // Each message announces 64 MiB that never arrives.
        func announce(_ revision: Int, type: String) -> Data {
            json([
                "v": 1, "type": type, "revision": revision, "title": "Project",
                "files": (0..<4).map { ["path": "Assets/r\(revision)f\($0).bin", "size": 16 * 1024 * 1024, "sha256": "00"] as [String: Any] },
                "removed": [String]()
            ])
        }
        guest.receive(from: host, payload: announce(1, type: "snapshot.begin"))
        #expect(guest.state == .receiving)
        guest.receive(from: host, payload: announce(2, type: "files.changed"))
        #expect(guest.state == .receiving)
        guest.receive(from: host, payload: announce(3, type: "files.changed"))
        #expect(guest.state == .failed)
    }

    @Test("documents need their extension to follow a dot")
    func extensionNeedsDot() {
        #expect(!EditorSessionPath.isValid("Docs/md"))
        #expect(!EditorSessionPath.isValid("Docs/txt"))
        #expect(!EditorSessionPath.isValid("Assets/png"))
        #expect(EditorSessionPath.isValid("Docs/a.md"))
    }

    @Test("the chunk of a file announced in a different revision is not accepted")
    func chunkOfOtherRevision() {
        var assembler = try? EditorSessionAssembler(
            revision: 2, title: "t", files: [EditorSessionFileMeta(path: "Sources/a.ada", size: 3, sha256: "00")], removed: []
        )
        #expect(throws: EditorSessionError.self) {
            try assembler?.add(path: "Sources/b.ada", index: 0, data: Data(count: 3))
        }
    }
}
