@_spi(AdaEngine) @testable import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
extension EditorSceneAssetCacheTests {
    @Test("Static bounds use glTF metadata, inherited transforms and authored visibility")
    func earlyBounds() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gltf")
        defer { try? FileManager.default.removeItem(at: url) }
        try """
        {"asset":{"version":"2.0"},"scenes":[{"nodes":[0]}],
         "nodes":[{"translation":[2,0,0],"children":[1]},{"mesh":0,"scale":[2,3,1]}],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}],"accessors":[{"min":[-1,-1,-1],"max":[1,1,1]}]}
        """.write(to: url, atomically: true, encoding: .utf8)
        let bounds = try #require(try EditorModelGuideBounds.read(url.path))
        #expect(bounds.center == Vector3(2, 0, 0))
        #expect(bounds.halfExtents == Vector3(2, 3, 1))
        let world = World()
        let parent = world.spawn("Parent")
        parent.components[Transform.self] = Transform(position: Vector3(0, 0, 4))
        let load = EditorSceneProgressiveLoad()
        for index in 0..<2 {
            let entity = world.spawn("Model")
            entity.components[Model3DSource.self] = .init(source: url.path)
            entity.components[BoundingComponent.self] = .init(bounds: .aabb(bounds))
            entity.components[Transform.self] = Transform(position: Vector3(1, 0, 0))
            if index == 1 { entity.components[Visibility.self] = .hidden }
            parent.addChild(entity)
            load.deferAssets(on: entity, name: "Model")
        }
        world.flush()
        load.makeGuides(using: .init())
        #expect(load.guides.count == 1)
        let guide = try #require(load.guides.values.first)
        #expect(guide.matrix.origin == Vector3(1, 0, 4))
        #expect(guide.bounds == bounds)
    }

    @Test("Malformed animation references and missing nested scenes leave valid owners intact")
    func partialFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try #"{"asset":{"version":"2.0"},"nodes":[{"name":"Tree"}],"scenes":[{"nodes":[0]}]}"#.write(
            to: root.appendingPathComponent("Tree.gltf"), atomically: true, encoding: .utf8
        )
        let model = EditorSceneModel(scene: .init(id: "test", name: "Test"), entities: [
            .init(
                id: "tree",
                name: "Tree",
                enabled: true,
                parent: nil,
                components: [EditorBuiltInComponentType.model3DSource: ["source": .string("Tree.gltf")]]
            ),
            .init(
                id: "bad",
                name: "Bad",
                enabled: true,
                parent: nil,
                components: [EditorBuiltInComponentType.model3DSource: ["source": .string("Tree.gltf"), "rigGraph": .string("wrong.txt")]]
            ),
            .init(
                id: "missing",
                name: "Missing",
                enabled: true,
                parent: nil,
                components: [EditorBuiltInComponentType.sceneInstance: ["scene": .string("Missing.ascn")]]
            )
        ])
        let viewport = EditorSceneViewportModel()
        let world = World()
        defer { viewport.disconnect() }
        viewport.configure(
            sceneContent: "diagnostics",
            model: model,
            sourceURL: root.appendingPathComponent("Test.ascn"),
            resourceRootURL: root,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in }
        )
        var finished: EditorSceneRuntimeLoadResult?
        var guides: [Int] = []
        let pose = Vector3(5, 6, 7)
        viewport.loadSceneWorld(
            world,
            onLoadingChanged: { _ in },
            onPreviewBatch: {
                guides.append(viewport.progressiveLoad?.guides.count ?? 0)
                viewport.threeDPosition = pose
            },
            onLoaded: { finished = $0 }
        )
        for _ in 0..<500 where finished == nil { try await Task.sleep(for: .milliseconds(10)) }
        let result = try #require(finished)
        #expect(result.entitiesByEditorID.count == 3)
        #expect(result.warningsByEditorID["bad"] != nil)
        #expect(result.warningsByEditorID["missing"] != nil)
        #expect(result.warningsByEditorID["tree"] == nil)
        #expect(viewport.runtimeEntity(for: "tree")?.components[Model3DSourceState.self]?.rootEntityID != nil)
        #expect(guides.first == 1)
        #expect(guides.last == 0)
        #expect(viewport.progressiveLoad == nil)
        #expect(viewport.threeDPosition == pose)
    }

    @Test("A loading preview guards workbench actions and preserves the underlying permission")
    func previewPermission() throws {
        let model = EditorSceneModel(scene: .init(id: "test", name: "Test"), entities: [])
        let document = EditorSceneDocument(
            id: "scene",
            title: "Test",
            relativePath: "Test.ascn",
            content: "scene",
            sceneModel: model,
            isDirty: true,
            loadSummary: .empty
        )
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: document.id)
        let first = UUID()
        let current = UUID()
        workbench.setPreviewLoading(true, id: document.id, owner: first)
        workbench.setPreviewLoading(true, id: document.id, owner: current)
        workbench.setPreviewLoading(false, id: document.id, owner: first)
        let locked = try #require(workbench.sceneDocument(id: document.id))
        #expect(locked.isReadOnly)
        workbench.open(.scene(document))
        #expect(workbench.sceneDocument(id: document.id)?.previewOwner == current)
        workbench.addEntity(to: document.id)
        workbench.updateSceneDocument(id: document.id) { $0.content = "edited" }
        workbench.replaceSceneDocument(document)
        #expect(!workbench.performDocumentHistory(redo: false))
        #expect(!workbench.saveSceneDocument(id: document.id))
        #expect(workbench.sceneDocument(id: document.id) == locked)
        #expect(workbench.sceneUndoHistory[document.id] == nil)
        workbench.setPreviewLoading(false, id: document.id, owner: current)
        #expect(workbench.sceneDocument(id: document.id) == document)
        var readOnly = document
        readOnly.isReadOnly = true
        workbench.openDocuments = [.scene(readOnly)]
        workbench.setPreviewLoading(true, id: document.id, owner: current)
        workbench.setPreviewLoading(false, id: document.id, owner: current)
        #expect(workbench.sceneDocument(id: document.id) == readOnly)
    }

    @Test("Scene loading ends when a frame of the current installation is published")
    func loadingWaitsForCurrentSceneFrame() async throws {
        var model = EditorSceneModel(
            scene: EditorSceneMetadata(id: "fixture", name: "Preview"),
            entities: (0..<129).map { index in
                EditorSceneEntity(id: "\(index)", name: "Owner \(index)", enabled: true, parent: nil, components: [:])
            }
        )
        let viewport = EditorSceneViewportModel()
        func configure(_ content: String, replacesDocument: Bool = false) {
            viewport.configure(
                sceneContent: content,
                model: model,
                replacesDocument: replacesDocument,
                onSelectionChanged: { _ in },
                onDocumentContentChanged: { _ in }
            )
        }
        configure("first scene")
        let world = World()
        var loading: [Bool] = []
        var installations = 0
        viewport.loadSceneWorld(world, waitsForLoadedSceneFrame: true, onLoadingChanged: { loading.append($0) }, onLoaded: { _ in installations += 1 })
        defer { viewport.disconnect() }

        #expect(viewport.prepareLoadedScenePresentation() == nil)
        for _ in 0..<400 where installations == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(installations == 1)
        #expect(loading == [true])
        let publishOld = try #require(viewport.prepareLoadedScenePresentation())

        model.entities[0].id = "replacement"
        configure("replacement scene", replacesDocument: true)
        for _ in 0..<400 where installations < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(installations == 2)
        let publishCurrent = try #require(viewport.prepareLoadedScenePresentation())
        publishOld()
        #expect(viewport.blocksEditing)
        #expect(loading == [true, true])
        publishCurrent()
        publishCurrent()
        #expect(loading == [true, true, false])
        #expect(!viewport.blocksEditing)
        #expect(viewport.prepareLoadedScenePresentation() == nil)
    }
}
