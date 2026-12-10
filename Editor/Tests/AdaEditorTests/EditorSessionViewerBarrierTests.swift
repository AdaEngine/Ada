@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Native session viewer barrier")
struct EditorSessionViewerBarrierTests {
    @Test("scene loading keeps a viewer runtime without an AdaScript factory")
    func preservesScriptlessRuntime() throws {
        let root = FileManager.default.temporaryDirectory
        let world = World()
        EditorSceneViewportView.installUIRuntime(in: world, resourceRoot: root, catalog: .standard, sessionViewer: true)
        let before = try #require(world.getResource(UIComponentRuntimeResource.self)?.runtime)
        #expect(before.scriptFactory == nil)
        let source = "format: ada.scene\nschemaVersion: 1\nentities: []\n"
        _ = EditorSceneFileLoader.load(content: source, into: world, loadsScriptableObjects: false, loadsPhysicsBodies: false, resourceRootURL: root)
        let after = try #require(world.getResource(UIComponentRuntimeResource.self)?.runtime)
        #expect(before === after)
        #expect(after.scriptFactory == nil)
    }

    @Test("a nested scene outside the session assets is refused by the common file resolver")
    func confinesNestedScenes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let assets = root.appendingPathComponent("Assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let parent = assets.appendingPathComponent("Parent.ascn")
        let inside = assets.appendingPathComponent("Child.ascn")
        let outside = root.appendingPathComponent("Outside.ascn")
        let scene = Data("format: ada.scene\nschemaVersion: 1\nentities: []\n".utf8)
        try scene.write(to: inside)
        try scene.write(to: outside)
        EditorSessionSceneAssets.$activeRoot.withValue(assets) {
            #expect(EditorSceneFileLoader.resolveSceneReference("Child.ascn", relativeTo: parent, resourceRootURL: assets)?.lastPathComponent == "Child.ascn")
            #expect(EditorSceneFileLoader.resolveSceneReference("../Outside.ascn", relativeTo: parent, resourceRootURL: assets) == nil)
            #expect(EditorSceneFileLoader.resolveSceneReference(outside.absoluteString, relativeTo: parent, resourceRootURL: assets) == nil)
        }
    }

    @Test("prepared asset paths stay inside the session resource root")
    func rewritesOnlyContainedAssetPaths() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let assets = root.appendingPathComponent("Assets", isDirectory: true)
        let model = assets.appendingPathComponent("Mesh.vox")
        let outside = root.appendingPathComponent("Mesh.vox")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: model)
        try Data().write(to: outside)
        try EditorSessionSceneAssets.$activeRoot.withValue(assets) {
            let preparedPath = try EditorSessionSceneAssets.assetPath(model.path + "#voxel")
            #expect(preparedPath == "@res://Mesh.vox#voxel")
            #expect(throws: EditorSessionError.invalidData) {
                try EditorSessionSceneAssets.assetPath(outside.path)
            }
        }
    }
}
