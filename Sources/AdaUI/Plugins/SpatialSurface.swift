import AdaApp
import AdaECS
import AdaInput
@_spi(Internal) import AdaRender
import Math

/// One retained view tree and one texture shared by all eyes.
@MainActor
package final class SpatialSurface {
    private let host = ViewportUIOverlaySurface()
    private weak var document: UISceneInstance?
    private let root: UIView
    private var sourceID: ObjectIdentifier?
    private var scriptIdentity: AnyObject?
    package let texture: RenderTexture
    package var size: Size { host.window.frame.size }
    package var id: WindowID { host.window.id }

    package init(_ attachment: Attachment, entity: Entity, world: World) {
        let logical = attachment.size
        let width = min(2048, max(1, (logical.width * attachment.density).rounded()))
        let height = min(2048, max(1, (logical.height * attachment.density).rounded()))
        let scale = min(2, 2048 / max(width, height))
        texture = RenderTexture(
            size: SizeInt(width: Int(width * scale), height: Int(height * scale)),
            scaleFactor: scale,
            format: .bgra8,
            debugLabel: "AdaUI attachment"
        )
        document = (attachment.content.content as? UISceneView)?.session
        sourceID = attachment.sourceID
        scriptIdentity = attachment.scriptIdentity
        root = attachment.supplied ?? UIContainerView(rootView: attachment.content)
        host.resize(to: texture)
        host.attach(root, entity: entity, world: world)
    }

    package func update(_ attachment: Attachment) {
        // Live document sessions invalidate their own bindings. A sibling's change
        // or a new pose should not force this panel to be rasterized again.
        if let sourceID, sourceID == attachment.sourceID,
           scriptIdentity === attachment.scriptIdentity {
            return
        }
        sourceID = attachment.sourceID
        scriptIdentity = attachment.scriptIdentity
        let next = (attachment.content.content as? UISceneView)?.session
        if let next, next === document {
            return
        }
        document = next
        (root as? UIContainerView<AnyView>)?.updateRootView(attachment.content)
    }

    private func mouse(_ phase: MouseEvent.Phase, at point: Point) -> MouseEvent {
        MouseEvent(window: id, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0)
    }

    package func contains(_ point: Point) -> Bool {
        root.hitTest(point, with: mouse(.began, at: point)) != nil
    }

    package func send(_ phase: MouseEvent.Phase, at point: Point) {
        host.window.sendEvent(mouse(phase, at: point))
    }

    package func redraw(after delta: Float) -> [UIGraphicsContext]? {
        host.redraw(after: delta)
    }
}

/// A revision is consumed once even when the host extracts the render world for each eye.
package struct SpatialUIFrame: Resource {
    package struct Draw: Sendable {
        package let texture: RenderTexture
        package let matrix: Transform3D
        package let depth: Bool
        package init(texture: RenderTexture, matrix: Transform3D, depth: Bool) {
            self.texture = texture
            self.matrix = matrix
            self.depth = depth
        }
    }

    package var draws: [Draw] = []
    package var revision = 0
    package var targets: [WindowID: RenderTexture] = [:]
    package var contexts: [UIGraphicsContext] = []
    package var active: Set<WindowID> = []
    package init() {}
}

public struct SpatialUITargets: Resource {
    var draws: [SpatialUIFrame.Draw] = []
    var contexts: [UIGraphicsContext] = []
    var active: Set<WindowID> = []
    var textures: [WindowID: RenderTexture] = [:]
}

@System
func ExtractSpatialUI(
    _ frame: Extract<Res<SpatialUIFrame>>,
    _ targets: ResMut<SpatialUITargets>,
    _ items: ResMut<RenderItems<UITransparentRenderItem>>,
    _ cache: ResMut<UILayerDrawCache>,
    _ revision: Local<Int> = 0
) {
    let source = frame()
    targets.textures.removeAll(keepingCapacity: true)
    targets.contexts.removeAll(keepingCapacity: true)
    targets.draws = source.draws
    guard revision.wrappedValue != source.revision else {
        return
    }
    revision.wrappedValue = source.revision
    let retired = targets.active.subtracting(source.active)
    if !retired.isEmpty {
        items.items.removeAll { $0.windowId.map(retired.contains) == true }
        cache.entries = cache.entries.filter { $0.value.windowId.map(retired.contains) != true }
    }
    targets.active = source.active
    targets.textures = source.targets
    targets.contexts = source.contexts
}

package struct SpatialUIPlugin: Plugin {
    let camera: Bool
    package init(camera: Bool = false) { self.camera = camera }

    @MainActor
    package func setup(in app: AppWorlds) {
        app.insertResource(SpatialUIFrame())
        guard let render = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        ViewportUIOverlayPlugin.installPipelines(in: render)
        if render.getResource(UIViewUniform.self) == nil {
            UIPlugin.installRenderResources(in: render)
            render.addSystem(UIRenderPreparingSystem.self, on: .prepare)
                .addSystem(UIRenderTesselationSystem.self, on: .update)
        }
        render.insertResource(SpatialUITargets())
            .addSystem(ExtractSpatialUISystem.self, on: .extract)
        let graph = render.getRefResource(RenderGraph.self)
        let node: RenderNodeLabel = "SpatialAdaUI"
        graph.wrappedValue.addNode(UIRenderNode(isWindowOverlay: true, spatialOnly: true), by: node)
        graph.wrappedValue.addNodeEdge(from: .cameraRender, to: node)
        if camera, app.main.getResource(ViewportUIOverlay.self) != nil {
            graph.wrappedValue.addNodeEdge(from: node, to: "ViewportUIOverlay")
        }
    }
}
