@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaRender
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite(.serialized) @MainActor
struct EditorRigWorkspaceInteractionTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test func meshFilterKeepsItsAncestorsAndPreservesTheCurrentSelection() async throws {
        let workspace = EditorAnimationAssetWorkspace(document: asset(), service: nil)
        workspace.preview.asset = ModelAsset3D(
            nodes: [
                .init(name: "Assembly", transform: .identity, meshIndex: nil, children: [1, 2]),
                .init(name: "Part A", transform: .identity, meshIndex: 0, children: []),
                .init(name: "Part B", transform: .identity, meshIndex: nil, children: []),
            ],
            meshes: [],
            materials: [],
            scenes: [[0]],
            defaultScene: 0
        )
        workspace.timeline.selectNode("node-2")
        let container = UIContainerView(rootView: EditorAnimationModelHierarchy(workspace: workspace, compact: false).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 240, height: 420)
        container.bounds.size = container.frame.size
        func settle() async {
            for _ in 0..<4 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
        }
        await settle()
        let ancestor = UINodeSelector.accessibilityIdentifier("AdaEditor.Model.Node.node-0")
        let mesh = UINodeSelector.accessibilityIdentifier("AdaEditor.Model.Node.node-1")
        let selected = UINodeSelector.accessibilityIdentifier("AdaEditor.Model.Node.node-2")
        #expect(!container.uiFindNodes(matching: selected).isEmpty)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Model.Filter.Meshes"))
        await settle()
        #expect(!container.uiFindNodes(matching: ancestor).isEmpty)
        #expect(!container.uiFindNodes(matching: mesh).isEmpty)
        #expect(container.uiFindNodes(matching: selected).isEmpty)
        #expect(workspace.timeline.selectedNodes == ["node-2"])
        workspace.timeline.search = "Part B"
        await settle()
        #expect(container.uiFindNodes(matching: mesh).isEmpty)
    }

    @Test(arguments: [0, 1, 2])
    func moveArrowEditsOnlyItsAxisAndReleaseCreatesOneUndoStep(axis: Int) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RigArrow-" + UUID().uuidString)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = EditorAnimationAuthoringService(projectURL: root, assetsURL: assets)
        let skeleton = try SkeletalRig(nodes: [.init(parentIndex: nil, restPose: .init(), restMatrix: .identity, name: "Root")])
        let binding = AnimationRigBinding(rig: skeleton, sourceAsset: "Assets/Model.glb")
        let document = try service.createRig("Assets/Model.rig3d", binding: binding)
        var rig = document.value
        rig.controls = [.init(id: "hand", name: "Hand")]
        try document.commit(rig, expectedRevision: document.revision)
        let workspace = EditorAnimationAssetWorkspace(document: asset(), service: service)
        workspace.rigDocument = document
        workspace.mode = .rig
        workspace.selectedRigControl = "hand"
        let model = ModelAsset3D(nodes: [], meshes: [], materials: [], scenes: [[]], defaultScene: 0, animationRig: skeleton)
        let world = World(name: "Rig arrow preview")
        let player = try SkeletalAnimationPlayer(rig: skeleton, clips: [])
        _ = world.spawn("Model") { ModelAnimation3DComponent(player: player) }
        workspace.preview.asset = model
        workspace.preview.bind(to: world)
        workspace.refreshRig()
        workspace.camera.setViewportSize(Size(width: 720, height: 480))
        workspace.preview.updateRigMoveGizmo(camera: workspace.camera, enabled: true)
        let gizmo = try #require(workspace.preview.rigMoveGizmo?.geometry)
        let arrow = try #require(gizmo.shapes.first { $0.handle.rawValue == axis })
        let end = try #require(arrow.points.last)
        let start = Point(end.x, end.y)
        let direction = (end - gizmo.screenOrigin).normalized
        let finish = start + Point(direction.x * 26, direction.y * 26)
        let oldTarget = rig.controls[0].target
        let revision = document.revision
        func send(_ point: Point, _ phase: MouseEvent.Phase) -> Bool {
            workspace.handleRigInput(
                MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0),
                camera: workspace.camera
            )
        }
        #expect(send(start, .began))
        #expect(send(finish, .changed))
        #expect(document.revision == revision)
        #expect(send(finish, .ended))
        let newTarget = document.value.controls[0].target
        for component in 0..<3 {
            let difference = newTarget.position[component] - oldTarget.position[component]
            if axis == component {
                #expect(difference > 0.01)
            } else {
                #expect(abs(difference) < 0.00001)
            }
        }
        try document.undo(expectedRevision: document.revision)
        #expect(document.value == rig)
    }

    @Test func aLargeRigStillHasThreeMoveAxesAndACenterHandle() throws {
        let camera = EditorModelPreviewCamera()
        camera.setViewportSize(Size(width: 720, height: 480))
        let parent = Transform(scale: Vector3(0.001, 0.001, 0.001)).matrix
        let transform = Transform()
        let gizmo = try #require(EditorTransformGizmo(
            tool: .translate,
            transform: transform,
            parent: parent,
            viewProjection: camera.viewProjection,
            size: camera.viewportSize,
            is2D: false
        ))
        #expect(gizmo.shapes.map(\.handle) == [.x, .y, .z])
        #expect(gizmo.hitTest(gizmo.screenOrigin) == .center)
        var drag = EditorTransformGizmo.Drag(gizmo: gizmo, handle: .center, start: gizmo.screenOrigin, transform: transform)
        let moved = drag.updated(at: gizmo.screenOrigin + Vector2(18, -12))
        let worldOffset = (parent * Vector4(moved.position, 0)).xyz
        let viewNormal = camera.cameraTransform().matrix.z.xyz.normalized
        #expect(worldOffset.length > 0.01)
        #expect(abs(worldOffset.dot(viewNormal)) < 0.001)
    }

    @Test(arguments: [0, 2])
    func anAxisPointingStraightAtTheCameraStillHasADraggableArrow(axis: Int) throws {
        let camera = EditorModelPreviewCamera()
        camera.setViewportSize(Size(width: 720, height: 480))
        let projection = Transform3D.perspective(fieldOfView: .degrees(35), aspectRatio: 1.5, zNear: 0.1, zFar: 100)
        let sideView = Transform3D(columns: [Vector4(0, 0, 1, 0), Vector4(0, 1, 0, 0), Vector4(1, 0, 0, 0), Vector4(0, 0, 0, 1)])
        let transform = Transform(position: axis == 0 ? Vector3(6, 0, 0) : Vector3(0, 0, 6))
        let gizmo = try #require(EditorTransformGizmo(
            tool: .translate,
            transform: transform,
            parent: .identity,
            viewProjection: projection * (axis == 0 ? sideView : .identity),
            size: camera.viewportSize,
            is2D: false,
            showsEndOnAxes: true
        ))
        for shape in gizmo.shapes {
            let end = try #require(shape.points.last)
            #expect(gizmo.hitTest(end) == shape.handle)
        }
        let arrow = try #require(gizmo.shapes.first { $0.handle.rawValue == axis })
        let start = try #require(arrow.points.last)
        let direction = try #require(arrow.screenDragDirection)
        var drag = EditorTransformGizmo.Drag(gizmo: gizmo, handle: arrow.handle, start: start, transform: transform)
        let offset = drag.updated(at: start + direction * 24).position - transform.position
        #expect(offset[axis] > 0.01)
        for otherAxis in 0..<3 where otherAxis != axis {
            #expect(offset[otherAxis] == 0)
        }
    }

    private func asset() -> EditorAssetDocument {
        .init(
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
    }
}
