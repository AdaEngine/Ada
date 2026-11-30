import Foundation
import Testing

@testable import AdaEditor

@Suite("Studio plugin packages")
struct EditorStudioPluginTests {
    @Test func acceptsLegacyAndSourcesLayoutsAndRejectsAliases() throws {
        let legacy = try manifest(workbench: "Gallery.ui")
        try legacy.validatePackagePaths(["plugin.json", "Example.ada", "Gallery.ui"])
        let nested = try manifest(workbench: "Sources/Gallery.ui")
        try nested.validatePackagePaths(["plugin.json", "Sources/Example.ada", "Sources/Gallery.ui"])

        for invalid in ["Sources/../Gallery.ui", "Sources/Other/Gallery.ui", "sources/Gallery.ui", "Sources\\Gallery.ui", "Sources/CON.ui"] {
            #expect(throws: EditorStudioPluginManifest.Failure.self) { try manifest(workbench: invalid) }
        }
        for invalid in [
            ["plugin.json", "Example.ada", "Sources/Gallery.ui"],
            ["plugin.json", "Sources/Example.ada", "Sources/example.ada", "Sources/Gallery.ui"],
            ["plugin.json", "Sources/Example.ada", "Sources/Other.ui"]
        ] {
            #expect(throws: EditorStudioPluginManifest.Failure.self) { try nested.validatePackagePaths(invalid) }
        }
    }

    private func manifest(workbench: String) throws -> EditorStudioPluginManifest {
        let object: [String: Any] = ["id": "studio.layout-test", "version": 2, "actions": [], "workbench": workbench]
        return try EditorStudioPluginManifest.decode(JSONSerialization.data(withJSONObject: object))
    }

    @Test func capabilityChangesInvalidateTheDiscoveredRevision() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("Tools/example", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try """
            @tool(id: "studio.example", name: "Example", version: "1.0.0", api: 1, platforms: ["macos", "windows"], permissions: [])
            class Example { func activate(editor) {} }
            """.write(to: folder.appendingPathComponent("Example.ada"), atomically: true, encoding: .utf8)
        let manifest = folder.appendingPathComponent("plugin.json")
        try #"{"version":1,"id":"studio.example","actions":[]}"#.write(to: manifest, atomically: true, encoding: .utf8)
        let before = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        try #"{"id":"studio.example","version":1,"actions":[]}"#.write(to: manifest, atomically: true, encoding: .utf8)
        let after = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        #expect(before.signature != after.signature)
    }
}
