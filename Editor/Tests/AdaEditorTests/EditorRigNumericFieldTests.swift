@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Testing

@testable import AdaEditor

extension EditorAnimationAuthoringTests {
    @Test
    func graphNumericPreviewDoesNotChangeHistoryUntilRelease() async throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/AdaEngineTests/Fixtures/SkeletalGardenAssets/GardenRobot.glb")
        let asset = try #require(AssetsManager.loadSync(ModelAsset3D.self, at: fixture.path).asset)
        let model = EditorAnimationGraphModel()
        model.configure(asset: asset)
        let original = try #require(model.validGraph)
        let revision = model.revision
        let nodeID = original.root

        try model.previewNumericEdit(nodeID, at: revision) { $0.inputs[0].weight = 0.25 }
        #expect(model.previewGraph?.nodes.last?.inputs.first?.weight == 0.25)
        #expect(model.graph == original)
        #expect(model.revision == revision)
        #expect(model.undoStack.isEmpty)
        #expect(throws: AnimationGraphError.invalidWeight) {
            try model.previewNumericEdit(nodeID, at: revision) { $0.inputs[0].weight = -1 }
        }
        #expect(model.previewGraph?.nodes.last?.inputs.first?.weight == 0.25)

        try model.previewNumericEdit(nodeID, at: revision, edit: nil)
        #expect(model.previewGraph == original)
        try model.previewNumericEdit(nodeID, at: revision) { $0.inputs[0].weight = 0.75 }
        model.editNode(nodeID) { $0.inputs[0].weight = 0.75 }
        #expect(model.previewGraph == model.graph)
        #expect(model.undoStack.count == 1)
        try model.previewNumericEdit(nodeID, at: revision) { $0.inputs[0].weight = 0.25 }
        #expect(model.previewGraph?.nodes.last?.inputs.first?.weight == 0.75)

        let clipNode = try #require(model.graph.nodes.first { $0.kind == .clip })
        model.selectedNodeID = clipNode.id
        model.editNode(clipNode.id) { $0.events.append(.init(time: 0.1, name: "Step")) }
        let beforeDrag = model.graph
        let beforeHistory = model.undoStack.count
        let container = UIContainerView(rootView: EditorAnimationGraphEditor(model: model, presentation: .inspector).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 420, height: 600)
        container.bounds.size = container.frame.size
        for _ in 0..<4 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.AnimationGraph.EventTime.0")
        let field = try #require(container.uiFindNodes(matching: selector).first?.absoluteFrame)
        let start = Point(field.midX, field.midY)
        let end = start + Point(-47, 0)
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: start, phase: .began, modifierKeys: [], time: 0))
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: end, phase: .changed, modifierKeys: [], time: 0))
        #expect(model.graph == beforeDrag)
        #expect(model.previewGraph?.nodes.first?.events.first?.time == 0)
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: end, phase: .ended, modifierKeys: [], time: 0))
        #expect(model.validGraph?.nodes.first?.events.first?.time == 0)
        #expect(model.undoStack.count == beforeHistory + 1)
    }

    @Test
    func rigNumericFieldsCommitAndUndoWholeContactEdits() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RigNumeric-" + UUID().uuidString)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = EditorAnimationAuthoringService(projectURL: root, assetsURL: assets)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/AdaEngineTests/Fixtures/SkeletalGardenAssets/GardenRobot.glb")
        let model = try #require(AssetsManager.loadSync(ModelAsset3D.self, at: fixture.path).asset)
        let binding = AnimationRigBinding(rig: try #require(model.animationRig), sourceAsset: "Assets/Robot.glb")
        let document = try service.createRig("Assets/Robot.rig3d", binding: binding)
        var rig = document.value
        rig.controls = [.init(id: "hips", name: "Hips")]
        rig.solver.effectors = [.init(control: "hips", bone: rig.solver.root)]
        try document.commit(rig, expectedRevision: document.revision)
        let asset = EditorAssetDocument(
            id: "asset:Assets/Robot.glb",
            title: "Robot.glb",
            relativePath: "Assets/Robot.glb",
            absolutePath: fixture.path,
            assetReference: "@res://Robot.glb",
            kind: .model3D,
            fileExtension: "glb",
            byteCount: nil,
            modifiedAt: nil,
            errorMessage: nil
        )
        let workspace = EditorAnimationAssetWorkspace(document: asset, service: service)
        defer { workspace.cancel() }
        workspace.rigDocument = document
        workspace.selectedRigControl = "hips"
        workspace.mode = .rig
        let world = World(name: "Rig numeric field preview")
        _ = model.instantiate(in: world)
        workspace.preview.asset = model
        workspace.preview.playsAnimation = false
        workspace.preview.bind(to: world)
        workspace.refreshRig()
        try #require(workspace.preview.capturedAnimationPlayer()?.rigGraph == rig)
        let container = UIContainerView(rootView: EditorRigInspector(workspace: workspace).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 420, height: 900)
        container.bounds.size = container.frame.size

        func settle() async {
            for _ in 0..<4 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
        }

        func mouse(_ point: Point, _ phase: MouseEvent.Phase) {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }

        func key(_ key: KeyCode) {
            container.onKeyEvent(KeyEvent(window: RID(), keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false))
        }

        await settle()
        let offset = UINodeSelector.accessibilityIdentifier("AdaEditor.Rig.Number.Bone-local Contact Offset.X")
        let field = try #require(container.uiFindNodes(matching: offset).first?.absoluteFrame)
        let start = Point(field.midX, field.midY)
        let revision = document.revision
        mouse(start, .began)
        mouse(start + Point(3, 0), .changed)
        mouse(start + Point(17, 0), .changed)
        mouse(start + Point(35, 0), .changed)
        await settle()
        #expect(document.revision == revision)
        #expect(document.value == rig)
        mouse(start + Point(35, 0), .ended)
        await settle()
        #expect(abs(document.value.solver.effectors[0].offset.position.x - 0.1) < 0.00001)
        #expect(document.value.solver.effectors[0].offset.position.y == 0)
        let offsetEdit = document.value
        try document.undo(expectedRevision: document.revision)
        #expect(document.value == rig)
        try document.redo(expectedRevision: document.revision)
        #expect(document.value == offsetEdit)

        await settle()
        let rotation = UINodeSelector.accessibilityIdentifier("AdaEditor.Rig.Number.Contact Rotation (XYZW).X")
        _ = try container.uiTapNode(matching: rotation)
        container.onTextInputEvent(TextInputEvent(window: RID(), text: "0.5", action: .insert, time: 0))
        key(.enter)
        await settle()
        let quaternion = document.value.solver.effectors[0].offset.rotation
        #expect(abs(quaternion.squaredLength - 1) < 0.00001)
        #expect(abs(quaternion.x - 0.4472136) < 0.00001)
        #expect(abs(quaternion.w - 0.8944272) < 0.00001)
        let rotated = document.value
        try document.undo(expectedRevision: document.revision)
        #expect(document.value == offsetEdit)
        try document.redo(expectedRevision: document.revision)
        #expect(document.value == rotated)
        try document.save(expectedRevision: document.revision)
        #expect(try AnimationRigGraph.decode(Data(contentsOf: document.url)) == rotated)

        await settle()
        let target = UINodeSelector.accessibilityIdentifier("AdaEditor.Rig.Number.Target Rotation (XYZW).X")
        let targetFrame = try #require(container.uiFindNodes(matching: target).first?.absoluteFrame)
        let dragStart = Point(targetFrame.midX, targetFrame.midY)
        mouse(dragStart, .began)
        mouse(dragStart + Point(155, 0), .changed)
        await settle()
        #expect(abs((try #require(workspace.selectedRigTarget)).rotation.x - 0.4472136) < 0.00001)
        mouse(dragStart + Point(185, 0), .changed)
        await settle()
        let lastPreview = try #require(workspace.selectedRigTarget).rotation
        #expect(abs(lastPreview.x - 0.5144958) < 0.00001)
        #expect(document.value == rotated)
        mouse(dragStart + Point(185, 0), .ended)
        await settle()
        #expect(document.value.controls[0].target.rotation == lastPreview)
        try document.undo(expectedRevision: document.revision)
        #expect(document.value == rotated)
    }
}
