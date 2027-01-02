@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

/// A code document with the inline reference rows that Studio normally
/// receives from language services. Keep their menus and hit targets active.
func studioReferenceDocument() -> EditorTextDocument {
    let groups = (0..<120).map { index in
        let range = EditorSourceRange(start: .init(line: index, character: 4), end: .init(line: index, character: 9))
        let location = EditorSourceReference(uri: "file:///HUD.ada", filePath: "Sources/HUD.ada", range: range)
        return EditorReferenceGroup(name: "item\(index)", declaration: range, locations: [location])
    }
    return EditorTextDocument(
        id: "source",
        title: "HUD.ada",
        relativePath: "Sources/HUD.ada",
        language: .ada,
        content: (0..<200).map { "var item\($0) = \($0)" }.joined(separator: "\n"),
        referenceGroups: groups
    )
}

/// Wall time for real input and layout on the main actor. These samples exclude display and GPU time.
@MainActor
@Suite("Studio responsiveness", .serialized, .enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_RESPONSIVENESS"] == "1"))
struct EditorResponsivenessBenchmarks {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Studio responsiveness")))
        }
    }

    @Test(arguments: [false, true])
    func workspaceMotion(scene: Bool) async throws {
        let model = EditorViewModel(project: nil)
        let document: EditorWorkbenchDocument
        if scene {
            let fixture = try wideScene(count: 1_000)
            document = .scene(EditorSceneDocument(
                id: "scene:Main.ascn",
                title: "Main.ascn",
                relativePath: "Main.ascn",
                content: fixture.content,
                sceneModel: fixture.scene,
                isDirty: false,
                loadSummary: .init(entityCount: fixture.scene.entities.count, warnings: [])
            ))
        } else {
            document = .text(studioReferenceDocument())
        }
        model.workbench.openDocuments = [document]
        model.workbench.activeDocumentID = document.id
        model.toolStrip.activeRightTool = "inspector"
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 1_920, height: 1_080)
        container.bounds.size = container.frame.size
        func tick() async {
            await Task.yield()
            container.update(1.0 / 120.0)
            container.layoutIfNeeded()
        }
        for _ in 0..<12 { await tick() }

        for panel in ["Left", "Right", "Bottom"] {
            let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Workspace.Resize\(panel)")
            let handle = try container.uiNode(matching: selector)
            let start = Point(handle.absoluteFrame.midX, handle.absoluteFrame.midY)
            func send(_ phase: MouseEvent.Phase, to point: Point) {
                container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            }
            send(.began, to: start)
            await tick()
            var samples: [Duration] = []
            let countersEnabled = UILayoutDebugCounters.isEnabled
            UILayoutDebugCounters.isEnabled = true
            defer { UILayoutDebugCounters.isEnabled = countersEnabled }
            UILayoutDebugCounters.reset()
            var miss: Float = 0
            let steps = Array(1...40) + Array((0..<40).reversed())
            for step in steps {
                let delta = Float(step * 2) * (panel == "Left" ? 1 : -1)
                let point = start + (panel == "Bottom" ? Point(0, delta) : Point(delta, 0))
                let began = ContinuousClock.now
                send(.changed, to: point)
                await tick()
                samples.append(began.duration(to: .now))
                let frame = try container.uiNode(matching: selector).absoluteFrame
                miss = max(miss, abs(panel == "Bottom" ? frame.midY - point.y : frame.midX - point.x))
            }
            let work = UILayoutDebugCounters.snapshot
            send(.ended, to: start)
            for _ in 0..<4 { await tick() }
            let endpoint = try container.uiNode(matching: selector)
            #expect(endpoint.runtimeId == handle.runtimeId)
            #expect(abs(endpoint.absoluteFrame.midX - start.x) <= 1)
            #expect(abs(endpoint.absoluteFrame.midY - start.y) <= 1)
            #expect(miss <= 1)
            print("Panel counters \(document.title) \(panel): layout=\(work.layoutPasses) probes=\(work.sizeThatFitsCalls) rebuilds=\(work.rebuilds) maximum position error=\(miss)")
            reportStudioLatency("panel \(document.title) \(panel)", samples)
        }
    }

    @Test(arguments: [1_000, 10_000])
    func wideHierarchyEdit(count: Int) throws {
        let (scene, content) = try wideScene(count: count)
        let viewport = EditorSceneViewportModel()
        let world = World(name: "Transform timing")
        var commits = 0
        viewport.configure(
            sceneContent: content,
            model: scene,
            onSelectionChanged: { _ in },
            onDocumentContentChanged: { _ in commits += 1 }
        )
        viewport.world = world
        viewport.twoDZoom = 1
        viewport.setViewportSize(Size(width: 640, height: 400))
        defer { viewport.disconnect(); withExtendedLifetime(world) {} }
        let target = try #require(scene.entities.last?.id)
        var selection: [Duration] = []
        for entity in scene.entities.suffix(12) {
            let start = ContinuousClock.now
            viewport.selectSpatialEntity(entity.id)
            selection.append(start.duration(to: .now))
        }
        #expect(viewport.selectedEditorID == target)
        reportStudioLatency("selection \(count)", selection)
        let prior = commits
        let origin = try #require(viewport.transformGizmo()).screenOrigin + Vector2(40, 0)
        let started = ContinuousClock.now
        let began = viewport.beginTransformDragIfNeeded(at: origin, button: .left)
        reportStudioLatency("drag start \(count)", [started.duration(to: .now)])
        try #require(began)
        var updates: [Duration] = []
        for sample in 1...120 {
            let start = ContinuousClock.now
            let updated = viewport.updateTransformDrag(to: origin + Vector2(Float(sample), 0))
            updates.append(start.duration(to: .now))
            try #require(updated)
        }
        reportStudioLatency("drag \(count)", updates)
        #expect(commits == prior)
        let end = ContinuousClock.now
        viewport.endTransformDrag()
        reportStudioLatency("release \(count)", [end.duration(to: .now)])
        #expect(commits == prior + 1)
        let decoded = try EditorSceneModel.decode(from: viewport.sceneContent)
        #expect(decoded == viewport.sceneModel)
        #expect(decoded.entities.last != scene.entities.last)
    }

    @Test(arguments: [1_000, 10_000])
    func installedHierarchyEdits(count: Int) async throws {
        let (model, content) = try wideScene(count: count)
        let id = try #require(model.entities.last?.id)
        try await exerciseInstalledScene(model, content: content, target: id, label: "wide-\(count)")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_PERF_SCENE"] != nil))
    func installedModelEdits() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["ADAEDITOR_PERF_SCENE"])
        let url = URL(fileURLWithPath: path)
        let content = try String(contentsOf: url, encoding: .utf8)
        let model = try EditorSceneModel.decode(from: content)
        let target = try #require(model.entities.first { $0.components[EditorBuiltInComponentType.model3DSource] != nil })
        try await exerciseInstalledScene(model, content: content, target: target.id, label: "model", source: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == content)
    }

    private func exerciseInstalledScene(
        _ model: EditorSceneModel, content: String, target: String, label: String, source: URL? = nil
    ) async throws {
        EditorComponentRegistry.registerBuiltIns()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ascn")
        try content.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let document = EditorSceneDocument(
            id: file.path,
            title: file.lastPathComponent,
            relativePath: file.lastPathComponent,
            absolutePath: file.path,
            content: content,
            lastSavedContent: content,
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: document.id)
        let inspector = EditorInspectorSidebarViewModel()
        let viewport = EditorSceneViewportModel()
        let world = World(name: "Populated scene timing")
        defer { viewport.disconnect(); withExtendedLifetime(world) {} }
        viewport.configure(
            sceneContent: content,
            model: model,
            sourceURL: source ?? file,
            resourceRootURL: source?.deletingLastPathComponent().deletingLastPathComponent(),
            onSelectionChanged: { inspector.selectEntity($0) },
            onDocumentContentChanged: { [weak viewport] content in
                workbench.updateSceneDocument(id: document.id) {
                    $0.content = content
                    $0.sceneModel = viewport?.sceneModel
                    $0.isDirty = true
                    $0.statusMessage = "Edited"
                }
            },
            onTransformChanged: { inspector.updateLiveTransform(editorID: $0, payload: $1) }
        )
        let result = await withCheckedContinuation { continuation in
            viewport.loadSceneWorld(world, onLoadingChanged: { _ in }, onLoaded: { continuation.resume(returning: $0) })
        }
        try #require(result.entitiesByEditorID.count == model.entities.count)
        let owner = try #require(viewport.runtimeEntity(for: target))
        let children = owner.children.map(\.id)
        if source != nil { try #require(!children.isEmpty) }
        var selection: [Duration] = []
        let ids = model.entities.lazy.map(\.id).filter { $0 != target }.prefix(11)
        for id in Array(ids) + [target] {
            let start = ContinuousClock.now
            viewport.selectSpatialEntity(id)
            selection.append(start.duration(to: .now))
        }
        reportStudioLatency("installed selection \(label)", selection)
        #expect(inspector.selectedEntity?.editorID == target)
        let original = try #require(owner.components[Transform.self])
        let selected = try #require(workbench.activeSceneDocument?.content)
        var pose = original
        pose.position.x += 1
        viewport.beginSpatialTransform(editorID: target)
        viewport.updateSpatialTransform(pose, editorID: target)
        viewport.endSpatialTransform(cancelled: true)
        #expect(owner.components[Transform.self]?.position == original.position)
        #expect(workbench.activeSceneDocument?.content == selected)

        var samples: [Duration] = []
        viewport.beginSpatialTransform(editorID: target)
        for index in 1...120 {
            pose.position.x = original.position.x + Float(index) * 0.125
            let start = ContinuousClock.now
            viewport.updateSpatialTransform(pose, editorID: target)
            samples.append(start.duration(to: .now))
        }
        reportStudioLatency("installed drag \(label)", samples)
        #expect(workbench.activeSceneDocument?.content == selected)
        #expect(owner.components[Transform.self]?.position == pose.position)
        let end = ContinuousClock.now
        viewport.endSpatialTransform()
        reportStudioLatency("installed release \(label)", [end.duration(to: .now)])
        #expect(viewport.runtimeEntity(for: target) === owner)
        #expect(owner.children.map(\.id) == children)
        let edited = try #require(workbench.activeSceneDocument?.content)
        #expect(edited != selected)
        try #require(workbench.performDocumentHistory(redo: false))
        #expect(workbench.activeSceneDocument?.content == selected)
        #expect(!workbench.performDocumentHistory(redo: false))
        try #require(workbench.performDocumentHistory(redo: true))
        #expect(workbench.activeSceneDocument?.content == edited)
        try #require(workbench.saveSceneDocument(id: document.id))
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(saved == edited)
        let reopened = try EditorSceneModel.decode(from: saved)
        #expect(reopened == viewport.sceneModel)
    }

    private func wideScene(count: Int) throws -> (scene: EditorSceneModel, content: String) {
        var scene = EditorSceneModel.default(projectName: "Wide")
        let root = try #require(scene.rootEntityID)
        let base = scene.addEntity(name: "Target", parentID: root)
        while scene.entities.count < count {
            var entity = base
            entity.id = "item-\(scene.entities.count)"
            entity.name = "Item \(scene.entities.count)"
            scene.entities.append(entity)
        }
        scene.selectEntity(base.id)
        return (scene, try scene.encodedYAML())
    }
}

func reportStudioLatency(_ name: String, _ samples: [Duration]) {
    let sorted = samples.sorted()
    guard let maximum = sorted.last else {
        return
    }
    func percentile(_ percent: Int) -> Duration {
        sorted[(sorted.count * percent + 99) / 100 - 1]
    }
    print("STUDIO_PERF \(name) n=\(samples.count) p50=\(percentile(50)) p95=\(percentile(95)) p99=\(percentile(99)) max=\(maximum)")
}
