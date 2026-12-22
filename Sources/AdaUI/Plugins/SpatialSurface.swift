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
    private let root: UIContainerView<AnyView>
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
        root = UIContainerView(rootView: attachment.content)
        host.resize(to: texture)
        host.attach(root, entity: entity, world: world)
    }

    package func update(_ attachment: Attachment) {
        // Live document sessions invalidate their own bindings. A sibling's change
        // or a new pose should not force this panel to be rasterized again.
        let next = (attachment.content.content as? UISceneView)?.session
        if let next, next === document {
            return
        }
        document = next
        root.updateRootView(attachment.content)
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
    package var revision = 0
    package var targets: [WindowID: RenderTexture] = [:]
    package var contexts: [UIGraphicsContext] = []
    package var active: Set<WindowID> = []
    package init() {}
}

struct SpatialUITargets: Resource {
    var textures: [WindowID: RenderTexture] = [:]
}

@System
func ExtractSpatialUI(
    _ frame: Extract<Res<SpatialUIFrame>>,
    _ contexts: ResMut<ExtractedUIContexts>,
    _ targets: ResMut<SpatialUITargets>,
    _ build: ResMut<UIRenderBuildState>,
    _ items: ResMut<RenderItems<UITransparentRenderItem>>,
    _ cache: ResMut<UILayerDrawCache>,
    _ revision: Local<Int> = 0
) {
    let source = frame()
    targets.textures.removeAll(keepingCapacity: true)
    contexts.contexts.removeAll(keepingCapacity: true)
    build.needsRebuild = false
    guard revision.wrappedValue != source.revision else {
        return
    }
    revision.wrappedValue = source.revision
    items.items.removeAll { item in item.windowId.map { !source.active.contains($0) } ?? false }
    cache.entries = cache.entries.filter { $0.value.windowId.map(source.active.contains) ?? true }
    targets.textures = source.targets
    contexts.contexts.append(contentsOf: source.contexts)
    build.needsRebuild = !source.contexts.isEmpty
}

package struct SpatialUIPlugin: Plugin {
    package init() {}

    @MainActor
    package func setup(in app: AppWorlds) {
        app.insertResource(SpatialUIFrame())
        guard let render = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        ViewportUIOverlayPlugin.installPipelines(in: render)
        UIPlugin.installRenderResources(in: render)
        render.insertResource(SpatialUITargets())
            .addSystem(ExtractSpatialUISystem.self, on: .extract)
            .addSystem(UIRenderPreparingSystem.self, on: .prepare)
            .addSystem(UIRenderTesselationSystem.self, on: .update)
        let graph = render.getRefResource(RenderGraph.self)
        let node: RenderNodeLabel = "SpatialAdaUI"
        graph.wrappedValue.addNode(UIRenderNode(isWindowOverlay: true), by: node)
        graph.wrappedValue.addNodeEdge(from: .cameraRender, to: node)
    }
}
