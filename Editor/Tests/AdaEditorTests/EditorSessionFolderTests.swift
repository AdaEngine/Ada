import Foundation
import Testing

@testable import AdaEditor

@Suite("Native session temporary folder")
struct EditorSessionFolderTests {
    private func testRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(String(UUID().uuidString.prefix(8)), isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    @Test("a view-only copy can receive updates and is removed when the viewer leaves")
    func writesUpdatesAndCleansUp() async throws {
        let root = try testRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try EditorSessionFolder.create(in: root)
        let file = "Sources/Main.ada"
        let first = [file: Data("first".utf8)]
        try folder.write(first, replacing: [:])
        #expect(try Data(contentsOf: folder.url.appendingPathComponent(file)) == first[file])
        let update = ["README.md": Data("read me".utf8)]
        try folder.write(update, replacing: first)
        #expect(!FileManager.default.fileExists(atPath: folder.url.appendingPathComponent(file).path))
        #expect(try Data(contentsOf: folder.url.appendingPathComponent("README.md")) == update["README.md"])
        try await folder.removeWithRetry()
        #expect(!FileManager.default.fileExists(atPath: folder.url.path))
    }

    @Test("a bad path is rejected before any project file is written")
    func validatesBeforeWriting() throws {
        let root = try testRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try EditorSessionFolder.create(in: root)
        let files = ["Sources/Main.ada": Data(), "../private.txt": Data("forbidden".utf8)]
        #expect(throws: EditorSessionFolderError.invalidData) { try folder.write(files, replacing: [:]) }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("private.txt").path))
        #expect(!FileManager.default.fileExists(atPath: folder.url.appendingPathComponent("Sources/Main.ada").path))
    }

    @Test("launch cleanup keeps live workspaces and removes abandoned copies")
    func sweepsOrphans() throws {
        let root = try testRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let active = try EditorSessionFolder.create(in: root)
        let missingMarker = root.appendingPathComponent("abcdef12", isDirectory: true)
        try FileManager.default.createDirectory(at: missingMarker, withIntermediateDirectories: false)
        EditorSessionFolder.sweep(in: root) { $0 == ProcessInfo.processInfo.processIdentifier }
        #expect(FileManager.default.fileExists(atPath: active.url.path))
        #expect(!FileManager.default.fileExists(atPath: missingMarker.path))
        EditorSessionFolder.sweep(in: root) { _ in false }
        #expect(!FileManager.default.fileExists(atPath: active.url.path))
    }
}
