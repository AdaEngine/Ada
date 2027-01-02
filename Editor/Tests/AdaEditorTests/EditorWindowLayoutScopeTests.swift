@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite("Editor window layout scope", .serialized)
struct EditorWindowLayoutScopeTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "EditorWindowLayoutScopeTests")))
        }
    }

    @Test("Resizing the output dock keeps its scroll actions and positions the rail at the new edge")
    func outputDockMotion() async throws {
        let model = EditorViewModel(project: nil)
        model.activeOutputTab = "Output"
        let container = UIContainerView(rootView: EditorBottomPanel(viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 900, height: 320)
        container.bounds.size = container.frame.size
        try await settle(container)
        let root = container.viewTree.rootNode
        let identifier = "AdaEditor.Output.ScrollToTop"
        let button = try #require(root.findNodyByAccessibilityIdentifier(identifier))
        let original = button.absoluteFrame()
        #expect(abs(original.midX - 881) <= 2)
        let previous = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = previous }
        UILayoutDebugCounters.reset()
        container.frame.size = Size(width: 720, height: 280)
        container.bounds.size = container.frame.size
        try await settle(container)
        #expect(UILayoutDebugCounters.snapshot.rebuilds == 0)
        #expect(button === root.findNodyByAccessibilityIdentifier(identifier))
        #expect(abs(button.absoluteFrame().midX - original.midX + 180) <= 1)
        #expect(button.absoluteFrame().midY == original.midY)
        model.activeOutputTab = "Problems"
        try await settle(container)
        #expect(root.findNodyByAccessibilityIdentifier(identifier) == nil)
    }

    @Test("The stationary window controls reuse their drawing across a divider drag")
    func retainedWindowControls() async throws {
        let model = EditorViewModel(project: nil)
        let document = studioReferenceDocument()
        model.workbench.openDocuments = [.text(document)]
        model.workbench.activeDocumentID = document.id
        model.toolStrip.activeRightTool = "inspector"
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 1_920, height: 1_080)
        container.bounds.size = container.frame.size
        try await settle(container)
        let root = container.viewTree.rootNode
        let handle = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.Workspace.ResizeLeft"))
        let start = Point(handle.absoluteFrame().midX, handle.absoluteFrame().midY)
        func send(_ phase: MouseEvent.Phase, _ offset: Float) {
            let position = start + Point(offset, 0)
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0))
        }
        let inspector = "AdaEditor.ToolStrip.inspector"
        let controls = [
            EditorTopToolbar.projectSwitcherAccessibilityIdentifier,
            "AdaEditor.Notifications.Bell",
            "AdaEditor.ToolStrip.fileTree",
            inspector,
        ]
        struct Recording: Equatable {
            let layer: UInt64
            let version: UInt64
        }
        func snapshot() throws -> [String: Recording] {
            let context = UIGraphicsContext()
            container.draw(in: container.bounds, with: context)
            var versions: [UInt64: UInt64] = [:]
            for command in context.getDrawCommands() {
                if case let .beginLayer(id, version, true) = command { versions[id] = version }
            }
            var result: [String: Recording] = [:]
            for label in controls {
                var node: ViewNode? = try #require(root.findNodyByAccessibilityIdentifier(label))
                while let candidate = node {
                    if let id = candidate.layer?.id, let version = versions[id] {
                        result[label] = Recording(layer: id, version: version)
                        break
                    }
                    node = candidate.parent
                }
            }
            return result
        }
        send(.began, 0)
        send(.changed, 10)
        try await settle(container)
        let before = try snapshot()
        send(.changed, 55)
        try await settle(container)
        let after = try snapshot()
        #expect(before.count == controls.count)
        #expect(after == before)
        send(.ended, 55)
        try await settle(container)

        let button = try #require(root.findNodyByAccessibilityIdentifier(inspector))
        let frame = button.visualAbsoluteFrame()
        let center = Point(frame.midX, frame.midY)
        let tooltip = "AdaEditor.ToolStrip.Tooltip.inspector"
        let resting = try snapshot()
        container.onMouseEvent(MouseEvent(window: .empty, button: .none, mousePosition: center, phase: .changed, modifierKeys: [], time: 0))
        try await settle(container)
        let hovered = try snapshot()
        #expect(root.findNodyByAccessibilityIdentifier(tooltip) != nil)
        #expect(hovered[inspector] != resting[inspector])
        #expect(hovered["AdaEditor.ToolStrip.fileTree"] == resting["AdaEditor.ToolStrip.fileTree"])
        container.onMouseEvent(MouseEvent(window: .empty, button: .none, mousePosition: start, phase: .changed, modifierKeys: [], time: 0))
        try await settle(container)
        let cleared = try snapshot()
        #expect(root.findNodyByAccessibilityIdentifier(tooltip) == nil)
        #expect(cleared[inspector] != hovered[inspector])
    }

    @Test("Resizing an annotated file retains its visible reference actions without rebuilding the list")
    func referenceLabelsRetainTheirTargets() async throws {
        let model = EditorViewModel(project: nil)
        let document = studioReferenceDocument()
        model.workbench.openDocuments = [.text(document)]
        model.workbench.activeDocumentID = document.id
        model.showLeftPanel = true
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 1_920, height: 1_080)
        container.bounds.size = container.frame.size
        try await settle(container)
        let root = container.viewTree.rootNode
        let label = "AdaEditor.ReferenceCount.item1"
        let target = try #require(root.findNodyByAccessibilityIdentifier(label))
        let handle = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.Workspace.ResizeLeft"))
        let start = Point(handle.absoluteFrame().midX, handle.absoluteFrame().midY)
        func send(_ phase: MouseEvent.Phase, _ offset: Float) {
            let position = start + Point(offset, 0)
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0))
        }
        send(.began, 0)
        send(.changed, 10)
        try await settle(container)
        let original = target.absoluteFrame()
        let previous = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = previous }
        UILayoutDebugCounters.reset()
        send(.changed, 42)
        try await settle(container)
        let rebuilds = UILayoutDebugCounters.snapshot.rebuilds
        #expect(rebuilds < 32, "One horizontal resize rebuilt \(rebuilds) nodes")
        #expect(target === root.findNodyByAccessibilityIdentifier(label))
        #expect(abs(target.absoluteFrame().minX - original.minX - 32) <= 1)
        #expect(target.absoluteFrame().minY == original.minY)
        send(.ended, 42)
    }

    @Test("Resizing an unfiltered hierarchy does not rebuild the visible rows or search controls")
    func narrowHierarchyMotion() async throws {
        var scene = EditorSceneModel.default(projectName: "Hierarchy layout")
        for index in 0..<90 { _ = scene.addEntity(name: "Entity \(index)", parentID: nil) }
        let document = EditorSceneDocument(
            id: "scene:Main.ascn",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            content: try scene.encodedYAML(),
            sceneModel: scene,
            isDirty: true,
            loadSummary: .init(entityCount: scene.entities.count, warnings: [])
        )
        let container = UIContainerView(rootView: EditorSceneHierarchySidebar(
            document: document,
            presentation: .embedded,
            groupShortcutMinimumWidth: 170,
            onSelectEntity: { _ in },
            onToggleEntityExpanded: { _ in }
        ))
        container.frame = Rect(x: 0, y: 0, width: 300, height: 610)
        container.bounds.size = container.frame.size
        try await settle(container)
        let root = container.viewTree.rootNode
        let identifier = "AdaEditor.SceneHierarchy.Background"
        let background = try #require(root.findNodyByAccessibilityIdentifier(identifier))
        let original = background.absoluteFrame()
        let previous = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = previous }
        UILayoutDebugCounters.reset()
        container.frame.size = Size(width: 264, height: 580)
        container.bounds.size = container.frame.size
        try await settle(container)
        #expect(UILayoutDebugCounters.snapshot.rebuilds < 6)
        #expect(background === root.findNodyByAccessibilityIdentifier(identifier))
        #expect(abs(background.absoluteFrame().width - original.width + 36) <= 1)
        #expect(abs(background.absoluteFrame().height - original.height + 30) <= 1)
    }

    @Test("A numeric pose drag uses the latest sampled value and cancels if the source changes")
    func dragSampledAxis() async throws {
        final class Source { var value = "1" }
        let source = Source()
        let container = UIContainerView(rootView: EditorAnimationAxisField(
            axis: "X", text: .init(get: { source.value }, set: { source.value = $0 }), identifier: "Axis"
        ))
        container.frame = Rect(x: 0, y: 0, width: 180, height: 32)
        container.bounds.size = container.frame.size
        try await settle(container)
        let field = try container.uiNode(matching: .accessibilityIdentifier("Axis")).absoluteFrame
        let origin = Point(field.midX, field.midY)
        func mouse(_ dx: Float, _ phase: MouseEvent.Phase) {
            let position = origin + Point(dx, 0)
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0))
        }
        source.value = "2"
        try await settle(container)
        mouse(0, .began)
        mouse(35, .changed)
        try await settle(container)
        mouse(35, .ended)
        try await settle(container)
        #expect(abs((Float(source.value) ?? 0) - 2.1) < 0.00001)
        mouse(0, .began)
        mouse(35, .changed)
        source.value = "3"
        try await settle(container)
        mouse(35, .ended)
        #expect(source.value == "3")
    }

    @Test("A horizontal divider move retains the fixed-width scene hierarchy")
    func resizePreservesSceneHierarchy() async throws {
        var scene = EditorSceneModel.default(projectName: "Panel cost")
        for index in 0..<90 { _ = scene.addEntity(name: "Entity \(index)", parentID: nil) }
        let document = EditorSceneDocument(
            id: "scene:Main.ascn",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            content: try scene.encodedYAML(),
            sceneModel: scene,
            isDirty: true,
            loadSummary: .init(entityCount: scene.entities.count, warnings: [])
        )
        let model = EditorViewModel(project: nil)
        model.workbench.openDocuments = [.scene(document)]
        model.workbench.activeDocumentID = document.id
        model.toolStrip.activeRightTool = "inspector"
        model.showRightPanel = true
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 1920, height: 1080)
        container.bounds.size = container.frame.size
        try await settle(container)
        let root = container.viewTree.rootNode
        let handle = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.Workspace.ResizeRight"))
        let hierarchy = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.SceneHierarchy"))
        let viewport = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.SceneEditor.ViewportPanel"))
        let start = Point(handle.absoluteFrame().midX, handle.absoluteFrame().midY)
        func send(_ phase: MouseEvent.Phase, _ offset: Float) {
            let position = start + Point(offset, 0)
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0))
        }
        send(.began, 0)
        send(.changed, -10)
        try await settle(container)
        let frame = hierarchy.absoluteFrame()
        let width = viewport.absoluteFrame().width
        let previous = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = previous }
        UILayoutDebugCounters.reset()
        send(.changed, -30)
        container.update(1.0 / 120.0)
        container.layoutIfNeeded()
        let rebuilds = UILayoutDebugCounters.snapshot.rebuilds
        #expect(hierarchy.absoluteFrame() == frame)
        #expect(abs(viewport.absoluteFrame().width - width + 20) <= 1)
        // Rebuilding the hierarchy and all viewport controls costs well over 100 rebuilds.
        #expect(rebuilds < 80, "Resizing the viewport rebuilt \(rebuilds) nodes")
        send(.ended, -30)
        try await settle(container)
        #expect(root.findNodyByAccessibilityIdentifier("AdaEditor.SceneHierarchy") === hierarchy)
        #expect(model.workbench.activeSceneDocument?.content == document.content)
        #expect(model.workbench.activeSceneDocument?.isDirty == true)
    }

    @Test("Selecting an entity does not change the environment of reused scene editor controls")
    func selectionKeepsReusedControlEnvironment() async throws {
        var model = EditorSceneModel.default(projectName: "Layout scope")
        var ids: [String] = []
        for index in 0..<40 {
            ids.append(model.addEntity(name: "Entity \(index)", parentID: nil).id)
        }
        model.selectEntity(ids[0])
        let document = EditorSceneDocument(
            id: "scene:Main.ascn",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: nil,
            content: try model.encodedYAML(),
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
        let viewModel = EditorViewModel()
        viewModel.workbench.openDocuments = [.scene(document)]
        viewModel.workbench.activeDocumentID = document.id
        viewModel.toolStrip.activeRightTool = "inspector"
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: viewModel))
        container.frame = Rect(x: 0, y: 0, width: 1920, height: 1080)
        container.bounds.size = container.frame.size
        try await settle(container)
        let controls = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.SceneViewport.Controls"))
        let environment = controls.environment
        let frame = controls.absoluteFrame()

        viewModel.workbench.selectSceneEntity(documentID: document.id, entityID: ids[1])
        try await settle(container)

        // Animation controllers can be installed and removed during the same update.
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.SceneViewport.Controls") === controls)
        #expect(!ViewNode.environmentChangeAffectsLayout(controls.environment, from: environment))
        #expect(controls.absoluteFrame() == frame)
    }

    /// Observation invalidations are delivered in main-actor tasks after the change.
    private func settle<Content: View>(_ container: UIContainerView<Content>) async throws {
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(1))
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
    }
}
