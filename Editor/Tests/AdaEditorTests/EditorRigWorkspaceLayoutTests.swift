@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaRender
@_spi(Internal) import AdaUI
import Foundation
import Testing

@testable import AdaEditor

@Suite(.serialized) @MainActor
struct EditorRigWorkspaceLayoutTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test func rigViewportFillsTheDocumentBelowItsTab() async throws {
        let container = UIContainerView(
            rootView: EditorAnimationLibraryAssetEditor(document: Self.asset, workbench: EditorWorkbenchViewModel()).theme(.adaEditor)
        )
        container.frame = Rect(x: 0, y: 0, width: 720, height: 480)
        container.bounds.size = container.frame.size
        await settle(container)
        let viewport = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.AnimationAsset.Viewport")).absoluteFrame
        #expect(viewport.origin == .zero, "The rig viewport starts at the document edge.")
        #expect(viewport.size == container.bounds.size)
    }

    @Test func rigSidebarResizesControlsAndKeepsTheModelSearch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RigWorkspace-" + UUID().uuidString)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = EditorAnimationAuthoringService(projectURL: root, assetsURL: assets)
        let skeleton = try SkeletalRig(nodes: [.init(parentIndex: nil, restPose: .init(), restMatrix: .identity, name: "Body")])
        let binding = AnimationRigBinding(rig: skeleton, sourceAsset: "Assets/Model.glb")
        let workspace = EditorAnimationAssetWorkspace(document: Self.asset, service: service)
        workspace.rigDocument = try service.createRig(Self.asset.relativePath, binding: binding)
        let container = UIContainerView(rootView: EditorAnimationModelPanel(workspace: workspace, compact: false).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 240, height: 450)
        container.bounds.size = container.frame.size
        await settle(container)

        let divider = UINodeSelector.accessibilityIdentifier("AdaEditor.Model.PanelDivider")
        let before = container.uiFindNodes(matching: divider).first?.absoluteFrame
        #expect(before != nil, "The rig sidebar exposes the divider between Controls and Model.")
        let rect = try #require(before)
        let start = Point(rect.midX, rect.midY)
        let end = start + Point(0, 40)
        for (point, phase) in [(start, MouseEvent.Phase.began), (start + Point(0, 12), .changed), (end, .changed), (end, .ended)] {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            await settle(container)
        }
        let after = try container.uiNode(matching: divider).absoluteFrame
        #expect(after.midY > rect.midY + 25)
        let search = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Model.Search")).absoluteFrame
        #expect(search.minY >= after.maxY)
        try workspace.saveWorkspaceState()
        let reopened = EditorAnimationAssetWorkspace(document: Self.asset, service: service)
        reopened.rigDocument = workspace.rigDocument
        let restored = UIContainerView(rootView: EditorAnimationModelPanel(workspace: reopened, compact: false).theme(.adaEditor))
        restored.frame = container.frame
        restored.bounds.size = container.bounds.size
        await settle(restored)
        let restoredDivider = try restored.uiNode(matching: divider).absoluteFrame
        #expect(abs(restoredDivider.midY - after.midY) < 1)
    }

    private static let asset = EditorAssetDocument(
        id: "asset:Assets/Model.rig3d",
        title: "Model.rig3d",
        relativePath: "Assets/Model.rig3d",
        absolutePath: nil,
        assetReference: nil,
        kind: .animationRig,
        fileExtension: "rig3d",
        byteCount: nil,
        modifiedAt: nil,
        errorMessage: nil
    )

    private func settle<Content: View>(_ container: UIContainerView<Content>) async {
        for _ in 0..<4 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
    }
}
