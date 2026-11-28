import AdaEngine
import AdaStudioCore
import Foundation
import Testing

@testable import AdaEditor

@Suite("External asset library")
struct EditorExternalAssetLibraryTests {
    private static let fab = "https://www.fab.com/listings/6d05505c-b139-4f89-bcf2-843a04ac1d9b"

    @Test func attachmentReplacementKeepsPreviousImportAndOriginal() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = EditorExternalAssetLibrary(project: root)
        let first = try await library.add(title: "Park bench", link: Self.fab + "?x=1")
        let duplicate = try await library.add(title: "Other name", link: Self.fab)
        #expect(first == duplicate)
        _ = try await library.add(title: "Bench props", link: "https://assetstore.unity.com/packages/3d/props/bench-1234")
        #expect(try await library.search("BENCH", store: .fab) == [first])
        #expect(try await library.search("bench", store: .unity).count == 1)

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

        let reopened = EditorExternalAssetLibrary(project: root)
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
        let library = EditorExternalAssetLibrary(project: root)
        _ = try await library.add(title: "Bench", link: Self.fab)
        let index = root.appendingPathComponent(".ada-external-assets/listings.json")
        let original = try String(contentsOf: index, encoding: .utf8)
        try original.replacingOccurrences(of: "www.fab.com", with: "unexpected.example").write(to: index, atomically: true, encoding: .utf8)
        await #expect(throws: EditorExternalAssetLibrary.Failure.self) { try await library.search() }
    }

    @Test @MainActor
    func newerArchiveDrivesSearchAndPreservesLegacyLibrary() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = EditorExternalAssetLibrary(project: root)
        let saved = try await original.add(title: "Park bench", link: Self.fab)
        let plugin = EditorStudioPluginManifest.assetLibraryID
        let manifest = Data(#"{"version":1,"id":"studio.external-asset-library","view":"externalAssets","actions":[]}"#.utf8)
        let entrypoint = Data("""
            @tool(id: "studio.external-asset-library", version: "1.0.0", api: 1, platforms: ["macos", "windows"], permissions: [])
            class Legacy { func activate(editor) {} }
            """.utf8)
        let old = root.appendingPathComponent("old.zip")
        try writePluginZIP([.init(path: "plugin.json", data: manifest), .init(path: "Legacy.ada", data: entrypoint)], to: old)
        _ = try EditorStudioPluginInstaller.install(old, in: root)

        let pluginSources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Plugins/ExternalAssetLibrary")
        let names = ["plugin.json", "Sources/AssetLibrary.ui", "Sources/ExternalAssetLibrary.ada", "Sources/LibraryController.ada"]
        let files = try names.map { name in StudioFile(path: name, data: try Data(contentsOf: pluginSources.appendingPathComponent(name))) }
        let current = root.appendingPathComponent("current.zip")
        try writePluginZIP(files, to: current)
        _ = try EditorStudioPluginInstaller.install(current, in: root)

        let storage = try EditorStudioPluginStorage(project: root, plugin: plugin)
        try storage.adoptLegacyLibraryIfNeeded()
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        let controller = try EditorStudioAssetGalleryController(definition: definition)
        let library = EditorExternalAssetLibrary(project: root, controller: controller)
        #expect(try await library.search("BENCH", store: .fab) == [saved])
        #expect(try await library.search("bench", store: .unity).isEmpty)
        #expect(try await library.add(title: "Duplicate", link: Self.fab + "?tracking=1") == saved)
        _ = try await library.add(title: "Unity bench", link: "https://assetstore.unity.com/packages/3d/bench-500")
        #expect(try await library.search("bench", store: .unity).count == 1)
        _ = try await library.add(title: "Éclair", link: "https://assetstore.unity.com/packages/3d/eclair-501")
        #expect(try await library.search("e\u{301}clair").count == 1)

        let new = root.appendingPathComponent("update.zip")
        let updated = try files.map { file in
            guard file.path == "Sources/ExternalAssetLibrary.ada" else {
                return file
            }
            let source = try #require(String(data: file.data, encoding: .utf8))
                .replacingOccurrences(of: "2.1.0", with: "2.1.1")
                .replacingOccurrences(of: "return matches;", with: "return [];")
            return StudioFile(path: file.path, data: Data(source.utf8))
        }
        try writePluginZIP(updated, to: new)
        _ = try EditorStudioPluginInstaller.install(new, in: root)
        let next = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        #expect(EditorStudioPluginInstaller.isManaged(next))
        let updatedLibrary = EditorExternalAssetLibrary(project: root, controller: try EditorStudioAssetGalleryController(definition: next))
        #expect(try await updatedLibrary.search("bench", store: .fab).isEmpty)
        #expect(try await updatedLibrary.listing(id: saved.id) == saved)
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
            (editorRoot.deletingLastPathComponent().appendingPathComponent("Plugins/ExternalAssetLibrary"), "studio.external-asset-library"),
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
        let library = try #require(host.externalAssets)
        _ = try await library.add(title: "Park bench", link: Self.fab)
        let turn = EditorStudioPluginTurn(host: host, isCurrentWorkspace: { true })
        let describe = try #require(turn.tools().first { $0.name == "editor_plugins_describe" })
        let description = try await json(describe, ["id": "studio.ai-example/status"])
        #expect(description["description"] == "Returns whether the example plugin is ready. Takes no arguments and makes no changes.")
        let tool = try #require(turn.tools().first { $0.name == "editor_plugins_invoke" })
        let example: EditorCloudValue = ["id": "studio.ai-example/status", "input": [:]]
        let status = try await json(tool, example)
        #expect(status["status"] == "ready")
        let result = try await json(tool, ["id": "studio.external-asset-library/search", "input": ["query": "bench", "store": "fab"]])
        let reference = try #require(result["assets"].array.first?["asset"].string)
        let detail: EditorCloudValue = ["id": "studio.external-asset-library/details", "input": ["asset": .string(reference)]]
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
