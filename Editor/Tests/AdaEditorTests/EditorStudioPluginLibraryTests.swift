import AdaAssets
import AdaStudioCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Testing

@testable import AdaEditor

@Suite("Studio plugin collections")
struct EditorStudioPluginLibraryTests {
    private static let model = "https://models.example/items/park-bench"
    private static let demo = EditorStudioPluginLibrary.Store(rawValue: "demo")
    private static let archive = EditorStudioPluginLibrary.Store(rawValue: "archive")

    @MainActor
    private func makeLibrary(_ root: URL) throws -> EditorStudioPluginLibrary {
        let id = EditorStudioCollectionFixture.id
        let tools = root.appendingPathComponent("Tools", isDirectory: true)
        let target = tools.appendingPathComponent(id, isDirectory: true)
        if !FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: EditorStudioCollectionFixture.directory, to: target)
        }
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        let controller = try EditorStudioPluginWorkbenchController(definition: definition)
        return EditorStudioPluginLibrary(project: root, controller: controller, pluginID: id)
    }

    @Test func attachmentReplacementKeepsPreviousImportAndOriginal() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await makeLibrary(root)
        let first = try await library.add(title: "Park bench", link: Self.model + "?x=1")
        let duplicate = try await library.add(title: "Other name", link: Self.model)
        #expect(first == duplicate)
        _ = try await library.add(title: "Bench props", link: "https://archive.example/items/bench-props")
        #expect(try await library.search("BENCH", store: Self.demo) == [first])
        #expect(try await library.search("bench", store: Self.archive).count == 1)

        let model = root.appendingPathComponent("bench.glb")
        let assets = root.appendingPathComponent("Assets", isDirectory: true)
        try modelBytes(width: 1).write(to: model)
        try await library.attach(model, listing: first.id, cover: false)
        let imported = try await library.modelImport(listing: first.id, assets: assets)
        #expect(try await library.modelImport(listing: first.id, assets: assets) == imported)
        try modelBytes(width: 2).write(to: model)
        try await library.attach(model, listing: first.id, cover: false)
        let replacement = try await library.modelImport(listing: first.id, assets: assets)
        #expect(imported != replacement)
        #expect(try Data(contentsOf: imported) != Data(contentsOf: replacement))
        try await library.removeModel(listing: first.id)

        let reopened = try await makeLibrary(root)
        try await reopened.reconcile()
        let saved = try #require(await reopened.listing(id: first.id))
        #expect(await reopened.modelURL(for: saved) == nil)
        for url in [model, imported, replacement] {
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func corruptedLibraryCannotProvideAnUntrustedStoreURL() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await makeLibrary(root)
        _ = try await library.add(title: "Bench", link: Self.model)
        let index = root.appendingPathComponent(".ada-plugin-data/studio.collection-fixture/listings.json")
        let original = try String(contentsOf: index, encoding: .utf8)
        try original.replacingOccurrences(of: "models.example", with: "unexpected.example").write(to: index, atomically: true, encoding: .utf8)
        await #expect(throws: EditorStudioPluginLibrary.Failure.self) { try await library.search() }
    }

    @Test @MainActor
    func newerArchiveDrivesSearchAndPreservesLegacyLibrary() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let plugin = EditorStudioCollectionFixture.id
        let saved = EditorStudioPluginLibrary.Listing(
            id: UUID(),
            store: try #require(Self.demo),
            key: "park-bench",
            url: try #require(URL(string: Self.model)),
            title: "Park bench"
        )
        let legacy = root.appendingPathComponent(".ada-collection-fixture", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: false)
        try JSONEncoder().encode([saved]).write(to: legacy.appendingPathComponent("listings.json"))
        let manifest = Data(#"{"version":1,"id":"studio.collection-fixture","actions":[]}"#.utf8)
        let entrypoint = Data("""
            @tool(id: "studio.collection-fixture", version: "1.0.0", api: 1, platforms: ["macos", "windows"], permissions: [])
            class Legacy { func activate(editor) {} }
            """.utf8)
        let old = root.appendingPathComponent("old.zip")
        try writePluginZIP([.init(path: "plugin.json", data: manifest), .init(path: "Legacy.ada", data: entrypoint)], to: old)
        _ = try EditorStudioPluginInstaller.install(old, in: root)
        // Reproduce a managed package already installed by an older Studio.
        let oldDirectory = root.appendingPathComponent("Tools").appendingPathComponent(plugin)
        let oldManifest = Data(#"{"version":1,"id":"studio.collection-fixture","view":"collectionFixture","actions":[]}"#.utf8)
        try oldManifest.write(to: oldDirectory.appendingPathComponent("plugin.json"))
        let receipt = [
            "Legacy.ada": Data(SHA256.hash(data: entrypoint)).base64EncodedString(),
            "plugin.json": Data(SHA256.hash(data: oldManifest)).base64EncodedString()
        ]
        try JSONEncoder().encode(receipt).write(to: oldDirectory.appendingPathComponent(".install-receipt.json"))

        let pluginSources = EditorStudioCollectionFixture.directory
        let names = ["plugin.json", "Sources/Workbench.ui", "Sources/Tool.ada"]
        let files = try names.map { name in StudioFile(path: name, data: try Data(contentsOf: pluginSources.appendingPathComponent(name))) }
        let current = root.appendingPathComponent("current.zip")
        try writePluginZIP(files, to: current)
        _ = try EditorStudioPluginInstaller.install(current, in: root)

        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        let controller = try EditorStudioPluginWorkbenchController(definition: definition)
        let library = EditorStudioPluginLibrary(project: root, controller: controller, pluginID: plugin)
        #expect(try await library.search("BENCH", store: Self.demo) == [saved])
        #expect(try await library.search("bench", store: Self.archive).isEmpty)
        #expect(try await library.add(title: "Duplicate", link: Self.model + "?tracking=1") == saved)
        _ = try await library.add(title: "Archive bench", link: "https://archive.example/items/bench")
        #expect(try await library.search("bench", store: Self.archive).count == 1)
        _ = try await library.add(title: "Éclair", link: "https://archive.example/items/eclair")
        #expect(try await library.search("e\u{301}clair").count == 1)

        let invalid = root.appendingPathComponent("invalid.zip")
        let malformed = try files.map { file in
            if file.path.hasSuffix(".ada") {
                let source = try #require(String(data: file.data, encoding: .utf8))
                return StudioFile(path: file.path, data: Data(source.replacingOccurrences(of: "3.0.0", with: "3.1.0").utf8))
            }
            guard file.path.hasSuffix(".ui") else {
                return file
            }
            var layout = try #require(JSONSerialization.jsonObject(with: file.data) as? [String: Any])
            var scene = try #require(layout["scene"] as? [String: Any])
            scene["root"] = [
                "id": "condition", "type": "If", "arguments": ["condition": ["value": false]],
                "children": [["id": "inactive", "type": "StudioText", "arguments": ["unknown": ["value": true]]]]
            ]
            layout["scene"] = scene
            return StudioFile(path: file.path, data: try JSONSerialization.data(withJSONObject: layout))
        }
        try writePluginZIP(malformed, to: invalid)
        #expect(throws: EditorStudioPluginManifest.Failure.self) { try EditorStudioPluginInstaller.install(invalid, in: root) }
        #expect(try EditorStudioToolDiscovery.discover(at: root).first?.schema.version == "3.0.0")

        let new = root.appendingPathComponent("update.zip")
        let updated = try files.map { file in
            if file.path == "plugin.json" {
                return file
            }
            let source = try #require(String(data: file.data, encoding: .utf8))
            let updated = file.path.hasSuffix(".ada")
                ? source.replacingOccurrences(of: "3.0.0", with: "3.1.0").replacingOccurrences(of: "return matches;", with: "return [];")
                : source.replacingOccurrences(of: "fixture.collection.add", with: "fixture.collection.change")
            return StudioFile(path: file.path, data: Data(updated.utf8))
        }
        try writePluginZIP(updated, to: new)
        _ = try EditorStudioPluginInstaller.install(new, in: root)
        let next = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        #expect(EditorStudioPluginInstaller.isManaged(next))
        let updatedLibrary = EditorStudioPluginLibrary(project: root, controller: try EditorStudioPluginWorkbenchController(definition: next), pluginID: plugin)
        #expect(try await updatedLibrary.search("bench", store: Self.demo).isEmpty)
        #expect(try await updatedLibrary.listing(id: saved.id) == saved)
        var renderedIdentifiers = Set<String>()
        updatedLibrary.controller.layout.scene.root.visit {
            if let identifier = $0.arguments["identifier"]?.value?.string { renderedIdentifiers.insert(identifier) }
        }
        #expect(renderedIdentifiers.contains("fixture.collection.change"))
        _ = try EditorStudioCollectionSession(host: nil, library: updatedLibrary)
        controller.access.retire()
        await #expect(throws: EditorStudioPluginManifest.Failure.self) { try await library.search() }
        #expect(throws: EditorStudioPluginManifest.Failure.self) { try controller.access.commit { true } }
        try EditorStudioPluginInstaller.uninstall(next, in: root)
        #expect(try EditorStudioToolDiscovery.discover(at: root).isEmpty)
        #expect(try await updatedLibrary.listing(id: saved.id) == saved)
    }

    private func writePluginZIP(_ files: [StudioFile], to url: URL) throws {
        let staging = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: staging) }
        for file in files {
            let url = staging.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: url)
        }
        let process = Process()
        #if os(Windows)
        process.executableURL = URL(fileURLWithPath: EditorHostTools.executable("python"))
        #else
        process.executableURL = URL(fileURLWithPath: EditorHostTools.executable("python3"))
        #endif
        process.currentDirectoryURL = staging
        let archiveScript = """
            import sys, zipfile
            with zipfile.ZipFile(sys.argv[1], "x") as archive:
                for path in sys.argv[2:]:
                    archive.write(path, path)
            """
        process.arguments = ["-c", archiveScript, url.path] + files.map(\.path)
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    @Test @MainActor
    func activatesBothPluginKindsAndRevokesCapturedAITurns() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let editor = EditorViewModel(project: .init(name: "Plugin fixture", path: root.path), autosaveDelay: .seconds(60))
        let defaults = try #require(UserDefaults(suiteName: "ExternalAssetLibrary-\(UUID())"))
        let host = EditorStudioToolHost(defaults: defaults)
        host.open(projectURL: root, editor: editor)
        defer { host.close() }
        let editorRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let payloads = [
            (EditorStudioCollectionFixture.directory, EditorStudioCollectionFixture.id),
            (editorRoot.appendingPathComponent("Documentation/Examples/StudioTools/AIExample"), "studio.ai-example")
        ]
        let tools = root.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        for (folder, id) in payloads {
            try FileManager.default.copyItem(at: folder, to: tools.appendingPathComponent(id, isDirectory: true))
            host.reload()
            #expect(host.error == nil)
            host.enable(id)
            let permission = try #require(host.permissionRequest)
            host.approve(permission.id)
            #expect(host.enabledIDs.contains(id))
            host.setPluginAI(id, allowed: true)
        }
        let library = try #require(host.activePluginLibrary)
        _ = try await library.add(title: "Park bench", link: "https://third.example/items/bench")
        let turn = EditorStudioPluginTurn(host: host, isCurrentWorkspace: { true })
        let describe = try #require(turn.tools().first { $0.name == "editor_plugins_describe" })
        let description = try await json(describe, ["id": "studio.ai-example/status"])
        #expect(description["description"] == "Returns whether the example plugin is ready. Takes no arguments and makes no changes.")
        let tool = try #require(turn.tools().first { $0.name == "editor_plugins_invoke" })
        let example: EditorCloudValue = ["id": "studio.ai-example/status", "input": [:]]
        let status = try await json(tool, example)
        #expect(status["status"] == "ready")
        let result = try await json(tool, ["id": "studio.collection-fixture/search", "input": ["query": "bench", "store": "third"]])
        let reference = try #require(result["assets"].array.first?["asset"].string)
        let detail: EditorCloudValue = ["id": "studio.collection-fixture/details", "input": ["asset": .string(reference)]]
        #expect(try await json(tool, detail)["name"] == "Park bench")
        let otherTurn = EditorStudioPluginTurn(host: host, isCurrentWorkspace: { true })
        let otherTool = try #require(otherTurn.tools().first { $0.name == "editor_plugins_invoke" })
        await #expect(throws: EditorStudioPluginManifest.Failure.self) { try await json(otherTool, detail) }
        host.setPluginAI("studio.ai-example", allowed: false)
        host.setPluginAI("studio.ai-example", allowed: true)
        await #expect(throws: EditorStudioPluginManifest.Failure.self) { try await json(tool, example) }
    }

    private func json(_ tool: EditorCloudAgentTool, _ input: EditorCloudValue) async throws -> EditorCloudValue {
        try await JSONDecoder().decode(EditorCloudValue.self, from: Data(tool.invoke(input).utf8))
    }

    private func makeProject() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ExternalAssetLibrary-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func modelBytes(width: Float) throws -> Data {
        let mesh = ProceduralGeometry.box(width: width, height: 1, depth: 1)
        let model = ProceduralModel(materials: [.init(name: "Wood")], nodes: [.init(name: "Bench", mesh: mesh)])
        return try GLBWriter().encode(model)
    }
}

enum EditorStudioCollectionFixture {
    static let id = "studio.collection-fixture"
    static var directory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/CollectionPlugin", isDirectory: true)
    }
}
