import Foundation
import Testing

@testable import AdaEditor

@Suite("Native session project snapshot")
struct EditorSessionSnapshotTests {
    private func withProject(
        system: AdaProjectBuildSystem = .adaScript,
        run: (URL) throws -> Void
    ) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        if system == .swiftpm { try write("import PackageDescription", "Package.swift", at: root) }
        try ProjectSystem.createDefaultProject(at: root, buildSystem: system)
        try write("class Main {}", "Sources/Main.ada", at: root)
        try write("format: ada.scene\nschemaVersion: 1\nentities: []\neditor:\n  marker: private-editor\n", "Assets/Scenes/Main.ascn", at: root)
        try run(root)
    }

    private func write(_ value: String, _ path: String, at root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(value.utf8).write(to: url)
    }

    @Test("sharing copies only portable files and strips local settings")
    func preservesPortableContent() throws {
        try withProject { root in
            try write("secret", "Docs/Attachments/photo.txt", at: root)
            try write("secret", "Docs/guide.txt", at: root)
            try write("secret", ".build/Sources/generated.ada", at: root)
            try write("secret", ".ada/chat.json", at: root)
            let metadataURL = ProjectSystem.metadataURL(forProjectAt: root)
            let original = try JSONSerialization.jsonObject(with: Data(contentsOf: metadataURL))
            var metadata = try #require(original as? [String: Any])
            metadata["ai"] = ["mcp": ["enabled": false], "providerKey": "private-key"]
            metadata["editor"] = ["startupScene": "Assets/Scenes/Main.ascn", "canary": "private-metadata"]
            metadata["run"] = ["executable": "private-task.exe", "environment": ["KEY": "private-environment"]]
            try JSONSerialization.data(withJSONObject: metadata).write(to: metadataURL)

            let snapshot = try EditorSessionSnapshot.read(from: root)
            #expect(Set(snapshot.project.files.keys) == [".ada/project.json", "Assets/Scenes/Main.ascn", "Sources/Main.ada", "Docs/guide.txt"])
            #expect(snapshot.skippedFileCount == 3)
            let clean = String(decoding: try #require(snapshot.project.files[".ada/project.json"]), as: UTF8.self)
            for marker in ["private-key", "private-metadata", "private-task.exe", "private-environment", "\"mcp\""] {
                #expect(!clean.contains(marker))
            }
            #expect(clean.contains("Assets/Scenes/Main.ascn"))
            let scene = String(decoding: try #require(snapshot.project.files["Assets/Scenes/Main.ascn"]), as: UTF8.self)
            #expect(scene.contains("entities"))
            #expect(!scene.contains("editor:"))
            #expect(!scene.contains("private-editor"))
        }
    }

    @Test("native projects are refused before a relay room is needed")
    func unsupportedProject() throws {
        try withProject(system: .swiftpm) { root in
            #expect(throws: EditorSessionSnapshotError.unsupportedProject) {
                try EditorSessionSnapshot.read(from: root)
            }
        }
    }

    @Test("snapshot limits include all portable project files")
    func byteLimit() throws {
        try withProject { root in
            let largeFile = root.appendingPathComponent("Assets/large.bin")
            try Data(count: EditorSessionAssembler.fileLimit + 1).write(to: largeFile)
            #expect(throws: EditorSessionSnapshotError.limitsExceeded) {
                try EditorSessionSnapshot.read(from: root)
            }
        }
    }
}
