@_spi(Internal) import AdaApp
@_spi(AdaEngine) @testable import AdaEngine
@_spi(Internal) @testable import AdaRender
import Foundation
import Synchronization
import Testing

@testable import AdaEditor

@MainActor
@Suite("Preview asset ownership", .serialized)
struct EditorSceneAssetCacheTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    @Test("Repeated references and scene reloads import once; removed assets are released")
    func repeatedReferences() async throws {
        let root = try directory()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter))
        defer { try? FileManager.default.removeItem(at: root); GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader()) }
        let source = try modelFile(in: root)
        let scene = sceneModel(source: source.lastPathComponent, count: 3)
        let world = World()
        let url = root.appendingPathComponent("Main.ascn")
        let first = EditorSceneFileLoader.load(model: scene, into: world, sourceURL: url, resourceRootURL: root)
        #expect(first.warnings.isEmpty)
        #expect(counter.value.withLock { $0 } == 1)
        var retained = world.getResource(EditorSceneAssetCache.self)
        weak var asset = retained?.models.values.first?.asset
        #expect(asset != nil)
        retained = nil
        for id in first.entitiesByEditorID.values { world.removeEntity(id, recursively: true) }
        world.flush()
        let second = EditorSceneFileLoader.load(model: scene, into: world, sourceURL: url, resourceRootURL: root)
        #expect(second.warnings.isEmpty)
        #expect(counter.value.withLock { $0 } == 1)
        for id in second.entitiesByEditorID.values { world.removeEntity(id, recursively: true) }
        world.flush()
        _ = EditorSceneFileLoader.load(model: sceneModel(source: nil, count: 1), into: world)
        #expect(world.getResource(EditorSceneAssetCache.self)?.models.isEmpty == true)
        #expect(asset == nil)
    }

    @Test("Owners exist before imports, shared instances appear together and survive the final import")
    func progressiveViewport() async throws {
        let root = try directory()
        let counter = ImportCounter()
        counter.allowed.withLock { $0 = 0 }
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter))
        let viewport = EditorSceneViewportModel()
        defer {
            counter.allowed.withLock { $0 = Int.max }
            viewport.disconnect()
            GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader())
            try? FileManager.default.removeItem(at: root)
        }
        let source = try modelFile(in: root)
        try FileManager.default.copyItem(at: source, to: root.appendingPathComponent("Z.gltf"))
        var model = sceneModel(source: source.lastPathComponent, count: 4)
        model.entities[3].components[EditorBuiltInComponentType.model3DSource] = ["source": .string("Z.gltf")]
        viewport.configure(
            sceneContent: "progressive",
            model: model,
            sourceURL: root.appendingPathComponent("Main.ascn"),
            resourceRootURL: root,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in }
        )
        let world = World()
        var finished: EditorSceneRuntimeLoadResult?
        var loading = false
        viewport.loadSceneWorld(world, onLoadingChanged: { loading = $0 }, onLoaded: { finished = $0 })
        for _ in 0..<500 where counter.value.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        let owners = viewport.entitiesByEditorID
        #expect(owners.count == 4)
        #expect(loading)
        func ready(_ key: String) -> Bool {
            guard let id = owners[key], let entity = world.getEntityByID(id),
                  let state = entity.components[Model3DSourceState.self] else { return false }
            return state.error == nil
        }
        #expect(!ready("0"))
        counter.allowed.withLock { $0 = 1 }
        for _ in 0..<500 where counter.value.withLock({ $0 }) < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ready("0") && ready("1") && ready("2"))
        #expect(!ready("3"))
        #expect(loading && finished == nil)
        counter.allowed.withLock { $0 = 2 }
        for _ in 0..<500 where finished == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ready("3"))
        #expect(!loading)
        #expect(finished?.entitiesByEditorID == owners)
        #expect(finished?.warnings.isEmpty == true)
        #expect(counter.value.withLock { $0 } == 2)
    }

    @Test("The editing viewport imports asynchronously and ignores a closed viewport's result")
    func responsiveViewportAndCancellation() async throws {
        let root = try directory()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter, delay: true))
        defer { try? FileManager.default.removeItem(at: root); GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader()) }
        let source = try modelFile(in: root)
        let model = sceneModel(source: source.lastPathComponent, count: 2)
        let viewport = EditorSceneViewportModel()
        viewport.configure(
            sceneContent: "fixture",
            model: model,
            sourceURL: root.appendingPathComponent("Main.ascn"),
            resourceRootURL: root,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in }
        )
        let world = World()
        var finished: EditorSceneRuntimeLoadResult?
        viewport.loadSceneWorld(world, onLoadingChanged: { _ in }, onLoaded: { finished = $0 })
        try await Task.sleep(for: .milliseconds(30))
        #expect(finished == nil, "The main actor must run while the importer is still waiting")
        for _ in 0..<100 where finished == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(finished?.warnings.isEmpty == true)
        #expect(finished?.entitiesByEditorID.count == 2)
        #expect(counter.value.withLock { $0 } == 1)
        viewport.disconnect()

        let closed = EditorSceneViewportModel()
        closed.configure(
            sceneContent: "fixture",
            model: model,
            sourceURL: root.appendingPathComponent("Main.ascn"),
            resourceRootURL: root,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in }
        )
        var staleCallback = false
        let abandoned = World()
        closed.loadSceneWorld(abandoned, onLoadingChanged: { _ in }, onLoaded: { _ in staleCallback = true })
        closed.disconnect()
        try await Task.sleep(for: .milliseconds(250))
        #expect(!staleCallback)
        #expect(abandoned.getResource(EditorSceneAssetCache.self) == nil)
    }

    @Test("Models share identical imported textures; color interpretation and samplers stay distinct")
    func sharedTextures() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let png = try Image(width: 2, height: 2, color: .red).pngData()
        func load(_ name: String, wrap: Int = 10497, image: Data? = nil) async throws -> AssetHandle<ModelAsset3D> {
            let url = root.appendingPathComponent(name + ".gltf")
            let document: [String: Any] = [
                "asset": ["version": "2.0"], "scenes": [["nodes": []]],
                "images": [["uri": "data:image/png;base64," + (image ?? png).base64EncodedString()]],
                "samplers": [["wrapS": wrap]], "textures": [["source": 0, "sampler": 0]],
                "materials": [["pbrMetallicRoughness": ["baseColorTexture": ["index": 0]], "normalTexture": ["index": 0]]]
            ]
            try JSONSerialization.data(withJSONObject: document).write(to: url)
            return try await AssetsManager.load(ModelAsset3D.self, at: url.path)
        }
        let a = try await load("A")
        let b = try await load("B")
        let c = try await load("C", wrap: 33071)
        let first = try #require(a.asset.materials.first as? PBRMaterial)
        let second = try #require(b.asset.materials.first as? PBRMaterial)
        let clamped = try #require(c.asset.materials.first as? PBRMaterial)
        #expect(first !== second)
        #expect(first.baseColorTexture != nil)
        #expect(first.baseColorTexture === second.baseColorTexture)
        #expect(first.normalTexture === second.normalTexture)
        #expect(first.baseColorTexture !== first.normalTexture)
        #expect(first.baseColorTexture !== clamped.baseColorTexture)
        let changed = try await load("Changed", image: Image(width: 2, height: 2, color: .blue).pngData())
        let edited = try #require(changed.asset.materials.first as? PBRMaterial)
        #expect(first.baseColorTexture !== edited.baseColorTexture)
        weak var released: Texture2D?
        do {
            let ephemeral = try await load("Ephemeral", image: Image(width: 2, height: 2, color: .green).pngData())
            let material = try #require(ephemeral.asset.materials.first as? PBRMaterial)
            released = material.baseColorTexture
            #expect(released != nil)
        }
        #expect(released == nil, "The shared texture index must not retain a GPU texture after its owners disappear")
    }

    @Test("Replacing a scene during entity installation removes every cancelled entity")
    func replacePartiallyInstalledScene() async throws {
        var large = sceneModel(source: nil, count: 5_000)
        for index in large.entities.indices {
            large.entities[index].components[EditorBuiltInComponentType.transform] =
                EditorComponentRegistry.defaultPayload(for: EditorBuiltInComponentType.transform)
        }
        let viewport = EditorSceneViewportModel()
        viewport.configure(sceneContent: "large", model: large, onSelectionChanged: { _ in }, onDocumentContentChanged: { _ in })
        let world = World()
        let application = AppWorlds(main: world)
        var loaded: [EditorSceneRuntimeLoadResult] = []
        viewport.loadSceneWorld(world, application: application, onLoadingChanged: { _ in }, onLoaded: { loaded.append($0) })
        for _ in 0..<1_000 where world.getEntities().isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        #expect(!world.getEntities().isEmpty)
        #expect(loaded.isEmpty, "The replacement must interrupt a partially installed scene")
        var replacement = sceneModel(source: nil, count: 1)
        replacement.entities[0].id = "replacement"
        viewport.configure(sceneContent: "replacement", model: replacement, onSelectionChanged: { _ in }, onDocumentContentChanged: { _ in })
        for _ in 0..<1_000 where loaded.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(loaded.count == 1)
        #expect(loaded.first?.entitiesByEditorID.keys.sorted() == ["replacement"])
        #expect(world.getEntities().count == 1)
        viewport.disconnect()
    }

    @Test("Local model preparation keeps ready edits, restores parenting and cancels removed owners")
    func liveEditAssetPreparation() async throws {
        let root = try directory()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter, delay: true))
        defer { try? FileManager.default.removeItem(at: root); GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader()) }
        let source = try modelFile(in: root)
        let cancelledFile = root.appendingPathComponent("Cancelled.gltf")
        try FileManager.default.copyItem(at: source, to: cancelledFile)
        let viewport = EditorSceneViewportModel()
        let world = World()
        let application = AppWorlds(main: world)
        defer { viewport.disconnect() }
        var loading: [Bool] = []
        let sceneURL = root.appendingPathComponent("Preview.ascn")
        var original = sceneModel(source: nil, count: 2)
        let transform = EditorBuiltInComponentType.transform
        original.entities[0].components[transform] = EditorComponentRegistry.defaultPayload(for: transform)
        func configure(_ model: EditorSceneModel, revision: Int, history: Bool = false) {
            viewport.configure(
                sceneContent: "revision-\(revision)",
                model: model,
                sourceURL: sceneURL,
                resourceRootURL: root,
                isHistoryChange: history,
                onSelectionChanged: { _ in },
                onDocumentContentChanged: { _ in }
            )
        }
        func waitFor(_ ready: @MainActor () -> Bool) async throws {
            for _ in 0..<500 where !ready() { try await Task.sleep(for: .milliseconds(4)) }
            try #require(ready())
        }
        configure(original, revision: 0)
        viewport.loadSceneWorld(world, application: application, onLoadingChanged: { loading.append($0) }, onLoaded: { _ in })
        let unaffected = try #require(viewport.runtimeEntity(for: "0"))
        let child = try #require(viewport.runtimeEntity(for: "1"))
        loading.removeAll()

        var edited = original
        edited.entities[1].parent = "parent"
        edited.entities[1].enabled = false
        edited.entities.append(.init(id: "parent", name: "New model", enabled: true, parent: nil, components: [
            EditorBuiltInComponentType.model3DSource: ["source": .string(source.lastPathComponent)]
        ]))
        configure(edited, revision: 1)
        try await waitFor { !child.isActive && counter.value.withLock { $0 } == 1 }
        #expect(child.components[Visibility.self] == .hidden)
        #expect(viewport.runtimeEntity(for: "parent") == nil)
        var pose = original.entities[0].components[transform] ?? [:]
        pose["position"] = .array([.int(4), .int(0), .int(0)])
        viewport.syncRuntimeTransform(editorID: "0", payload: pose)

        try await waitFor { child.parent != nil }
        let parent = try #require(viewport.runtimeEntity(for: "parent"))
        #expect(child.parent === parent)
        #expect(unaffected.components[Transform.self]?.position.x == 4)
        #expect(viewport.runtimeEntity(for: "0") === unaffected)
        #expect(!parent.children.isEmpty)
        #expect(loading.isEmpty)

        configure(original, revision: 2, history: true)
        try await waitFor { viewport.runtimeEntity(for: "parent") == nil && child.isActive }
        #expect(child.parent == nil)
        #expect(child.components[Visibility.self] == .visible)
        #expect(world.getResource(EditorSceneAssetCache.self)?.models.isEmpty == true)

        var abandoned = original
        abandoned.entities.append(.init(id: "cancelled", name: "Cancelled model", enabled: true, parent: nil, components: [
            EditorBuiltInComponentType.model3DSource: ["source": .string(cancelledFile.lastPathComponent)]
        ]))
        configure(abandoned, revision: 3)
        try await waitFor { counter.value.withLock { $0 } == 2 }
        configure(original, revision: 4, history: true)
        try await Task.sleep(for: .milliseconds(250))
        #expect(viewport.runtimeEntity(for: "cancelled") == nil)
        #expect(world.getResource(EditorSceneAssetCache.self)?.models.isEmpty == true)
        #expect(loading.isEmpty)
    }

    @Test("A changed model file is reimported and a broken model does not block the other entities")
    func changedAndBrokenFiles() async throws {
        let root = try directory()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter))
        defer { try? FileManager.default.removeItem(at: root); GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader()) }
        let source = try modelFile(in: root)
        let url = root.appendingPathComponent("Main.ascn")
        let scene = sceneModel(source: source.lastPathComponent, count: 2)
        let first = try await EditorSceneAssetCache.prepare(model: scene, sourceURL: url, resourceRootURL: root)
        let edited = try String(contentsOf: source, encoding: .utf8).replacingOccurrences(of: "Imported", with: "Replacement node")
        try edited.write(to: source, atomically: true, encoding: .utf8)
        let replacement = try await EditorSceneAssetCache.prepare(model: scene, sourceURL: url, resourceRootURL: root, reusing: first)
        #expect(replacement.models.values.first?.asset.nodes.first?.name == "Replacement node")
        #expect(counter.value.withLock { $0 } == 2)
        try "invalid model".write(to: source, atomically: true, encoding: .utf8)
        let broken = try await EditorSceneAssetCache.prepare(model: scene, sourceURL: url, resourceRootURL: root, reusing: replacement)
        let world = World()
        world.insertResource(broken)
        let result = EditorSceneFileLoader.load(model: scene, into: world, sourceURL: url, resourceRootURL: root)
        #expect(result.entitiesByEditorID.count == 2)
        #expect(result.warnings.count == 2)
        #expect(counter.value.withLock { $0 } == 3, "Installation reports the prepared error without retrying the broken import on the UI actor")
    }

    @Test("Installing a model releases the worker's previous collection of prepared handles")
    func progressiveSnapshotLifetime() async throws {
        let root = try directory()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter))
        defer {
            GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader())
            try? FileManager.default.removeItem(at: root)
        }
        let source = try modelFile(in: root)
        let other = root.appendingPathComponent("Other.gltf")
        try FileManager.default.copyItem(at: source, to: other)
        let url = root.appendingPathComponent("Main.ascn")
        let scene = sceneModel(source: source.lastPathComponent, count: 1)
        let world = World()
        let pending = EditorSceneProgressiveLoad()
        _ = try await EditorSceneFileLoader.loadIncrementally(
            model: scene, into: world, sourceURL: url, resourceRootURL: root, progressive: pending
        )
        var both = sceneModel(source: source.lastPathComponent, count: 2)
        both.entities[1].components[EditorBuiltInComponentType.model3DSource] = ["source": .string(other.lastPathComponent)]
        var prepared = try await EditorSceneAssetCache.prepare(model: both, sourceURL: url, resourceRootURL: root)
        weak var unused = prepared.models[other.resolvingSymlinksInPath().standardizedFileURL.path]?.asset
        try #require(unused != nil)
        let path = source.resolvingSymlinksInPath().standardizedFileURL.path
        let ready = pending.ready(for: path, cache: prepared).owners
        try #require(ready.count == 1)
        pending.install(ready[0], cache: prepared)
        prepared.retain(paths: [path])
        #expect(unused == nil)
        let result = try #require(pending.result?())
        #expect(result.warnings.isEmpty)
        #expect(result.assetPathsByEditorID["0"] == [path])
        withExtendedLifetime(world) {}
    }

    @Test("Resolving shared models keeps the scene root, reports missing files and expires with the batch")
    func modelResolutionScope() throws {
        let project = try directory()
        defer { try? FileManager.default.removeItem(at: project) }
        let assets = project.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        _ = try modelFile(in: project)
        let scene = assets.appendingPathComponent("Test.ascn")
        var models = EditorModelResource.Batch(sourceURL: scene, resourceRootURL: assets)
        #expect(throws: (any Error).self) { try models.resolve("Model.gltf") }
        let file = try modelFile(in: assets)
        let canonical = file.resolvingSymlinksInPath().standardizedFileURL.path
        for path in ["Model.gltf", "@res://Model.gltf", "Model.gltf"] {
            #expect(try models.resolve(path).path == canonical)
        }
        #expect(throws: (any Error).self) { try models.resolve("@res://../Model.gltf") }
        #expect(throws: (any Error).self) { try models.resolve("../Model.gltf") }

        try FileManager.default.removeItem(at: file)
        models = .init(sourceURL: scene, resourceRootURL: assets)
        #expect(throws: (any Error).self) { try models.resolve("@res://Model.gltf") }
    }

    @Test("Wide scene parenting preserves sibling order, links to later parents, and diagnostics")
    func wideSceneLinks() async throws {
        let world = World()
        var scene = sceneModel(source: nil, count: 520)
        let root = try #require(scene.entities.last?.id)
        for index in 0..<516 { scene.entities[index].parent = root }
        scene.entities[0].parent = "1"
        scene.entities[516].parent = "absent"
        scene.entities[517].parent = "517"
        let result = try await EditorSceneFileLoader.loadIncrementally(model: scene, into: world, sourceURL: nil, resourceRootURL: nil)
        let rootID = try #require(result.entitiesByEditorID[root])
        let parent = try #require(world.getEntityByID(rootID))
        let childIDs = parent.children.compactMap { result.editorIDsByEntityID[$0.id] }
        #expect(childIDs == (1..<516).map { String($0) })
        #expect(parent.children.allSatisfy { $0.parent?.id == rootID })
        let first = try #require(parent.children.first)
        #expect(first.children.count == 1)
        #expect(first.children.first?.id == result.entitiesByEditorID["0"])
        #expect(result.warningsByEditorID["516"]?.count == 1)
        #expect(result.warningsByEditorID["517"]?.count == 1)
        #expect(result.warnings.count == 2)
    }

    @Test("Pending guides include each visible parent transform and stop at hidden ancestors")
    func nestedGuideTransforms() throws {
        let world = World()
        let load = EditorSceneProgressiveLoad()
        var nodes: [Entity] = []
        for index in 0..<512 {
            let item = world.spawn("Pending \(index)")
            item.components[Transform.self] = Transform(position: [1, 0, 0])
            item.components[Model3DSource.self] = .init(source: "A.glb")
            if index == 384 { item.components[Visibility.self] = .hidden }
            nodes.last?.addChild(item)
            load.deferAssets(on: item, name: "Pending \(index)")
            nodes.append(item)
        }
        world.flush()
        load.makeGuides(using: EditorSceneAssetCache())
        #expect(load.guides.count == 384)
        for (index, node) in nodes.prefix(384).enumerated() {
            let guide = try #require(load.guides[node.id])
            #expect(guide.matrix.origin.x == Float(index + 1))
        }
        #expect(load.guides[nodes[384].id] == nil)
        #expect(load.guides[nodes[511].id] == nil)

        nodes[128].components[Visibility.self] = .hidden
        load.makeGuides(using: EditorSceneAssetCache())
        #expect(load.guides.count == 128)
        #expect(load.guides[nodes[128].id] == nil)
        #expect(load.guides[nodes[383].id] == nil)

        nodes[127].addChild(nodes[0])
        load.makeGuides(using: EditorSceneAssetCache())
        #expect(load.guides.isEmpty)
    }

    @Test("An intermediate LOD dependency changes progress without redrawing an identical guide")
    func partialLevelOfDetail() async throws {
        let viewport = EditorSceneViewportModel()
        let world = World()
        defer { viewport.disconnect() }
        var batches = 0
        viewport.loadSceneWorld(world, onLoadingChanged: { _ in }, onPreviewBatch: { batches += 1 }, onLoaded: { _ in })
        let load = EditorSceneProgressiveLoad()
        let entity = world.spawn("Pending LOD")
        entity.components[Model3DSource.self] = .init(source: "A.glb", lod: .init(sources: ["B.glb", "C.glb"]))
        load.deferAssets(on: entity, name: "Pending LOD")
        let cache = EditorSceneAssetCache()
        load.makeGuides(using: cache)
        var attached = 0
        load.attach = { _, _ in attached += 1 }
        let initial = batches
        for path in ["B.glb", "C.glb"] {
            try await viewport.attachReadyAssets(load, path: path, cache: cache, world: world)
        }
        #expect(batches == initial)
        #expect(attached == 0)
        #expect(load.guides.count == 1)
        try await viewport.attachReadyAssets(load, path: "A.glb", cache: cache, world: world)
        #expect(attached == 1)
        #expect(batches == initial + 1)
        #expect(load.guides.isEmpty)
    }

    @Test("Resource progress counts distinct imported files rather than scene references")
    func resourceLoadingProgress() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try modelFile(in: root)
        let recorder = ResourceProgressRecorder()
        let cache = try await EditorSceneAssetCache.prepare(
            model: sceneModel(source: source.lastPathComponent, count: 5),
            sourceURL: root.appendingPathComponent("Main.ascn"),
            resourceRootURL: root,
            onProgress: { progress in await recorder.append(progress) }
        )
        #expect(cache.models.count == 1)
        #expect(recorder.values.first?.completed == 0)
        #expect(recorder.values.last?.completed == 1)
        #expect(recorder.values.allSatisfy { $0.total == 1 && $0.completed <= $0.total })
        #expect(recorder.values.last?.resourceName == source.lastPathComponent)
    }

    @Test("Preview preparation owns model lightmaps until the models are removed")
    func preparedModelLightmapOwnership() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try modelFile(in: root)
        let sidecar = root.appendingPathComponent("Baked.lightmaps")
        let manifest = """
        {"version":1,"encoding":"diffuse-irradiance-over-pi","modelFile":"\(source.lastPathComponent)","materials":{}}
        """
        try manifest.write(to: sidecar, atomically: true, encoding: .utf8)
        var scene = sceneModel(source: source.lastPathComponent, count: 2)
        let reference = "@res://\(sidecar.lastPathComponent)"
        scene.entities[0].components[EditorBuiltInComponentType.model3DSource]?["lightmapSource"] = .string(reference)
        let url = root.appendingPathComponent("Main.ascn")
        let lightmapPath = try EditorSceneFileLoader.lightmapPath(reference, relativeTo: url, resourceRootURL: root)
        let prepared = try await EditorSceneAssetCache.prepare(model: scene, sourceURL: url, resourceRootURL: root)
        let handle = try #require(prepared.lightmaps[lightmapPath])
        #expect(handle.asset.modelFile == source.lastPathComponent)

        let world = World()
        world.insertResource(prepared)
        let installed = EditorSceneFileLoader.load(model: scene, into: world, sourceURL: url, resourceRootURL: root)
        #expect(installed.warnings.isEmpty)
        #expect(world.getResource(EditorSceneAssetCache.self)?.lightmaps.count == 1)
        _ = EditorSceneFileLoader.load(model: sceneModel(source: nil, count: 1), into: world)
        #expect(world.getResource(EditorSceneAssetCache.self)?.lightmaps.isEmpty == true)
    }

    @Test("Open a selected large scene through the editing viewport", .enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_PREVIEW_BENCHMARK"] != nil))
    func realPreviewBenchmark() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["ADAEDITOR_PREVIEW_BENCHMARK"])
        let url = URL(fileURLWithPath: path)
        let assets = url.deletingLastPathComponent().deletingLastPathComponent()
        let counter = ImportCounter()
        GLTFLoaderResolver.shared.setLoader(CountingLoader(counter: counter))
        defer { GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader()) }
        let start = ContinuousClock.now
        var firstPreview: ContinuousClock.Instant?
        var previewBatches = 0
        var phase = "document"
        var slowPhase = phase
        var ticks = 0
        var gap = Duration.zero
        var previous = start
        let ticker = Task { @MainActor in
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(20))
                let now = ContinuousClock.now
                let interval = previous.duration(to: now)
                if interval > gap {
                    gap = interval
                    slowPhase = phase
                }
                previous = now
                ticks += 1
            }
        }
        defer { ticker.cancel() }
        let item = EditorProjectSidebarViewModel.Item(
            id: url.path,
            disclosure: "",
            icon: "",
            title: url.lastPathComponent,
            relativePath: url.lastPathComponent,
            level: 0,
            isActive: false,
            isFolder: false,
            kind: .scene
        )
        let document = EditorViewModel.document(for: item)
        let requested = ContinuousClock.now
        let workbench = EditorWorkbenchViewModel(openDocuments: [document], activeDocumentID: document.id)
        for _ in 0..<3_000 where workbench.activeSceneDocument?.isLoading == true {
            try await Task.sleep(for: .milliseconds(20))
        }
        let loaded = try #require(workbench.activeSceneDocument)
        let model = try #require(loaded.sceneModel)
        let decoded = ContinuousClock.now
        phase = "configuration"
        let viewport = EditorSceneViewportModel()
        let world = World()
        viewport.configure(
            sceneContent: loaded.content,
            model: model,
            sourceURL: url,
            resourceRootURL: assets,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in }
        )
        defer { viewport.disconnect() }
        let configured = ContinuousClock.now
        func install() async -> EditorSceneRuntimeLoadResult {
            phase = "owners"
            return await withCheckedContinuation { continuation in
                viewport.loadSceneWorld(
                    world,
                    onLoadingChanged: { _ in },
                    onLoadingProgress: { phase = String(describing: $0.phase) },
                    onPreviewBatch: {
                        if firstPreview == nil { firstPreview = .now }
                        previewBatches += 1
                    },
                    onLoaded: { continuation.resume(returning: $0) }
                )
            }
        }
        let result = await install()
        let finished = ContinuousClock.now
        if previous.duration(to: finished) > gap {
            gap = previous.duration(to: finished)
            slowPhase = phase
        }
        let coldGap = gap
        let coldTicks = ticks
        let coldPhase = slowPhase
        let first = firstPreview ?? finished
        let batches = previewBatches
        #expect(!viewport.blocksEditing)
        #expect(result.entitiesByEditorID.count == model.entities.count)
        #expect(!result.warnings.contains { $0.hasPrefix("Failed to load model") || $0.hasPrefix("Failed to load Spine") })
        #expect(ticks > 0)
        #expect(gap < .seconds(2), "Installation must not freeze the UI for several seconds")
        let cache = try #require(world.getResource(EditorSceneAssetCache.self))
        #expect(counter.value.withLock { $0 } == cache.models.count)
        let editor = EditorViewModel(workbench: workbench)
        let navigation = ContinuousClock.now
        editor.openProjectItem(item)
        let navigated = ContinuousClock.now
        #expect(workbench.activeSceneDocument?.sceneModel == model)
        #expect(workbench.activeSceneDocument?.isLoading == false)
        let coldImports = counter.value.withLock { $0 }
        firstPreview = nil
        gap = .zero
        let warm = ContinuousClock.now
        previous = warm
        let reused = await install()
        let reloaded = ContinuousClock.now
        let warmGap = max(gap, previous.duration(to: reloaded))
        #expect(reused.entitiesByEditorID.count == model.entities.count)
        #expect(counter.value.withLock { $0 } == coldImports)
        #expect(!viewport.blocksEditing)
        let report: [String: Any] = [
            "scene": path, "documentRequestSeconds": seconds(start.duration(to: requested)),
            "decodeSeconds": seconds(start.duration(to: decoded)),
            "configurationSeconds": seconds(decoded.duration(to: configured)),
            "firstPreviewBatchSeconds": seconds(start.duration(to: first)), "batches": batches,
            "previewSeconds": seconds(start.duration(to: finished)), "maximumMainActorGapSeconds": seconds(coldGap),
            "slowPhase": coldPhase, "existingTabSeconds": seconds(navigation.duration(to: navigated)),
            "warmFirstPreviewBatchSeconds": seconds(warm.duration(to: firstPreview ?? reloaded)),
            "warmPreviewSeconds": seconds(warm.duration(to: reloaded)), "warmMainActorGapSeconds": seconds(warmGap),
            "mainActorTicks": coldTicks, "authoredEntities": result.entitiesByEditorID.count,
            "runtimeEntities": result.entityCount, "modelImports": counter.value.withLock { $0 },
            "retainedModels": cache.models.count, "warnings": result.warnings,
            "scope": "Production file/document/decode and editing viewport load with the headless renderer; GPU presentation is checked separately"
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        print(try #require(String(bytes: data, encoding: .utf8)))
        if let output = ProcessInfo.processInfo.environment["ADAEDITOR_PREVIEW_BENCHMARK_REPORT"] {
            try data.write(to: URL(fileURLWithPath: output))
        }
    }

    @Test("Editing keeps collider data in the document while Play installs physics bodies")
    func previewPhysicsOwnership() async throws {
        var model = sceneModel(source: nil, count: 1)
        model.entities[0].components[EditorBuiltInComponentType.physicsBody3D] =
            EditorComponentRegistry.defaultPayload(for: EditorBuiltInComponentType.physicsBody3D)
        let viewport = EditorSceneViewportModel()
        viewport.configure(sceneContent: "physics fixture", model: model, onSelectionChanged: { _ in }, onDocumentContentChanged: { _ in })
        let preview = World()
        var result: EditorSceneRuntimeLoadResult?
        viewport.loadSceneWorld(preview, onLoadingChanged: { _ in }, onLoaded: { result = $0 })
        let id = try #require(result?.entitiesByEditorID["0"])
        #expect(preview.getEntityByID(id)?.components[PhysicsBody3DComponent.self] == nil)
        #expect(viewport.sceneModel?.entities[0].components[EditorBuiltInComponentType.physicsBody3D] != nil)
        let play = World()
        let played = EditorSceneFileLoader.load(model: model, into: play)
        let playID = try #require(played.entitiesByEditorID["0"])
        #expect(play.getEntityByID(playID)?.components[PhysicsBody3DComponent.self] != nil)
        viewport.disconnect()
    }

    @Test("Fast JSON scenes preserve the typed envelope and every entity's component values")
    func sceneJSONParity() throws {
        var model = sceneModel(source: nil, count: 2)
        model.entities[0].components["fixture.large-values"] = [
            "values": .array([
                .null, .bool(true), .int(-12), .uint(.max), .double(1.25), .string("true"),
                .object(["vector": .array([.double(0), .double(-0.25)])])
            ])
        ]
        model.entities[1].components["fixture.other"] = ["title": .string("Осень"), "enabled": .bool(false)]
        let data = try JSONEncoder().encode(model)
        let content = try #require(String(bytes: data, encoding: .utf8))
        let fast = try EditorSceneModel.decode(from: content)
        let conventional = try JSONDecoder().decode(EditorSceneModel.self, from: data)
        #expect(fast == conventional)
    }

    @Test("A real large document opens without decoding on the UI actor and closing cancels installation")
    func responsiveDocumentOpen() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        var model = sceneModel(source: nil, count: 1)
        model.entities[0].components["fixture.geometry"] = [
            "vertices": .array((0..<30_000).map {
                .object(["x": .double(Double($0) * 0.01), "y": .double(0), "z": .double(-0.25)])
            })
        ]
        let url = root.appendingPathComponent("Main.ascn")
        try JSONEncoder().encode(model).write(to: url)
        let item = EditorProjectSidebarViewModel.Item(
            id: url.path,
            disclosure: "",
            icon: "",
            title: url.lastPathComponent,
            relativePath: "Main.ascn",
            level: 0,
            isActive: false,
            isFolder: false,
            kind: .scene
        )
        let start = ContinuousClock.now
        guard case let .scene(document) = EditorViewModel.document(for: item) else {
            Issue.record("Expected a scene document")
            return
        }
        #expect(start.duration(to: .now) < .milliseconds(500))
        #expect(document.isLoading)
        #expect(document.sceneModel == nil)
        #expect(EditorAgentSceneContext(document: document)?.selectedEntityID == nil)
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: document.id)
        #expect(workbench.saveSceneDocument(id: document.id))
        var edits = 0
        workbench.onDocumentEdited = { _ in edits += 1 }
        var ticks = 0
        for _ in 0..<1_000 where workbench.activeSceneDocument?.isLoading == true {
            try await Task.sleep(for: .milliseconds(10))
            ticks += 1
        }
        #expect(ticks > 0)
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.count == 1)
        #expect(workbench.activeSceneDocument?.errorMessage == nil)
        #expect(workbench.activeSceneDocument?.isLoading == false)
        #expect(edits == 0)
        #expect(workbench.sceneUndoHistory[document.id] == nil)
        workbench.open(.scene(document))
        workbench.closeDocument(id: document.id)
        try await Task.sleep(for: .milliseconds(50))
        #expect(workbench.openDocuments.isEmpty)
    }

    private func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Preview assets \(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func modelFile(in root: URL) throws -> URL {
        let url = root.appendingPathComponent("Model.gltf")
        try """
        {"asset":{"version":"2.0"},"nodes":[{"name":"Imported"}],"scenes":[{"nodes":[0]}],"scene":0}
        """.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func sceneModel(source: String?, count: Int) -> EditorSceneModel {
        EditorSceneModel(scene: EditorSceneMetadata(id: "fixture", name: "Preview"), entities: (0..<count).map { index in
            EditorSceneEntity(
                id: "\(index)",
                name: "Owner \(index)",
                enabled: true,
                parent: nil,
                components: source.map { [EditorBuiltInComponentType.model3DSource: ["source": .string($0)]] } ?? [:]
            )
        })
    }

    private final class ImportCounter: Sendable {
        let value = Mutex(0)
        let allowed = Mutex(Int.max)
    }

    private struct CountingLoader: GLTFLoader {
        let counter: ImportCounter
        var delay = false
        func load(url: URL) async throws -> GLTFImportResult {
            let index = counter.value.withLock { $0 += 1; return $0 }
            for _ in 0..<1000 where counter.allowed.withLock({ $0 }) < index {
                try await Task.sleep(for: .milliseconds(10))
            }
            if delay { try await Task.sleep(for: .milliseconds(150)) }
            return try await NativeGLTFLoader().load(url: url)
        }
    }
}

@MainActor
private final class ResourceProgressRecorder {
    var values: [EditorSceneLoadingProgress] = []
    func append(_ progress: EditorSceneLoadingProgress) { values.append(progress) }
}
