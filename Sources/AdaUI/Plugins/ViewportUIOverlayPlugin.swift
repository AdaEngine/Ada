import AdaApp
import AdaAssets
import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaRender
import AdaText

/// Draws `UIComponent` overlays into the frame of an offscreen game, such as a `SceneView` runtime.
///
/// A windowed game mounts its overlays in the native window through ``UIPlugin``. An offscreen game has no window, so
/// this plugin hosts them on a surface of the same size as the game's render target, delivers the game's input to them
/// and composes them over the cameras' output. The interface is part of the displayed and of the captured frame.
///
/// Add it after the render world, camera and text plugins. It does nothing in a world that already has ``UIPlugin`` or this
/// plugin, so never add ``UIPlugin`` to the same world afterwards: both would mount the same views.
///
/// The surface has no cursor or text-input services. A focused viewport can traverse overlay controls with Tab.
public struct ViewportUIOverlayPlugin: Plugin {
    /// Fetch the mounted window once at setup. Keyboard focus lives on the
    /// main actor and can change while a scene update owns the ECS world.
    @MainActor
    package static func window(in world: World) -> UIWindow? {
        world.getResource(ViewportUIOverlay.self)?.surface.window
    }

    @MainActor
    package static func activateButton(_ event: KeyEvent, in window: UIWindow) -> Bool {
        guard event.keyCode == .enter || event.keyCode == .space,
            event.modifiers.subtracting(.capsLock).isEmpty else {
            return false
        }
        for case let container as any FocusedInputContainer in window.zSortedChildren.reversed() {
            if let button = container.focusManager.focusedNode as? ButtonViewNode, button.canBecomeFocused {
                button.onKeyEvent(event)
                return true
            }
        }
        return false
    }

    @MainActor
    package static func offerTab(_ event: KeyEvent, in window: UIWindow) -> Bool {
        let managers = window.zSortedChildren.compactMap { ($0 as? any FocusedInputContainer)?.focusManager }
        let targets = managers.flatMap { manager in manager.traversalOrder.map { (manager, $0) } }
        guard !targets.isEmpty else {
            return false
        }
        let backwards = event.modifiers.contains(.shift)
        let current = targets.firstIndex { $0.0.focusedNode === $0.1 }
        let next = current.map { $0 + (backwards ? -1 : 1) } ?? (backwards ? targets.count - 1 : 0)
        for manager in managers { manager.focus(nil) }
        // Let the host continue to the next control at the boundary.
        guard targets.indices.contains(next) else {
            return false
        }
        targets[next].0.focus(targets[next].1)
        return true
    }

    public init() {}

    @MainActor
    public func setup(in app: AppWorlds) {
        guard app.main.getResource(UIOverlayMounts.self) == nil, app.main.getResource(ViewportUIOverlay.self) == nil else {
            return
        }
        UIComponent.registerComponent()
        let surface = ViewportUIOverlaySurface()
        app.insertResource(ViewportUIOverlay(surface: surface))
            .insertResource(ViewportUIOverlayFrame())
            .addSystem(ViewportUIOverlayInputSystem.self, on: .preUpdate)
            .addSystem(ViewportUIOverlayDrawSystem.self, on: .postUpdate)

        guard let renderWorld = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        Self.installPipelines(in: renderWorld)
        UIPlugin.installRenderResources(in: renderWorld)
        renderWorld
            .insertResource(ViewportUIOverlayTarget(windowID: surface.window.id))
            .addSystem(ExtractViewportUIOverlaySystem.self, on: .extract)
            .addSystem(UIRenderPreparingSystem.self, on: .prepare)
            .addSystem(UIRenderTesselationSystem.self, on: .update)

        let graph = renderWorld.getRefResource(RenderGraph.self)
        let name: RenderNodeLabel = "ViewportUIOverlay"
        graph.wrappedValue.addNode(UIRenderNode(isWindowOverlay: true), by: name)
        graph.wrappedValue.addNodeEdge(from: .cameraRender, to: name)
    }

    /// UI drawing shares these with the 2D and text renderers, which a 3D-only game does not install.
    @MainActor
    static func installPipelines(in renderWorld: AppWorlds) {
        if renderWorld.getResource(RenderPipelines<QuadPipeline>.self) == nil {
            renderWorld.insertResource(RenderPipelines(configurator: QuadPipeline()))
        }
        if renderWorld.getResource(RenderPipelines<CirclePipeline>.self) == nil {
            renderWorld.insertResource(RenderPipelines(configurator: CirclePipeline()))
        }
        if renderWorld.getResource(RenderPipelines<LinePipeline>.self) == nil {
            renderWorld.insertResource(RenderPipelines(configurator: LinePipeline()))
        }
        if renderWorld.getResource(RenderPipelines<TextPipeline>.self) == nil {
            renderWorld.insertResource(RenderPipelines(configurator: TextPipeline()))
        }
    }
}

/// The surface that stands in for the native window of the render world's offscreen cameras.
struct ViewportUIOverlayTarget: Resource {
    let windowID: WindowID
}

struct ViewportUIOverlay: Resource {
    let surface: ViewportUIOverlaySurface
}

/// The latest recorded interface. The render world rebuilds its geometry when the revision changes.
struct ViewportUIOverlayFrame: Resource {
    var contexts: [UIGraphicsContext] = []
    var revision = 0
}

@PlainSystem(dependencies: [.after(InputEventParseSystem.self)])
struct ViewportUIOverlayInputSystem {
    @Query<Entity, UIComponent>
    private var components

    @Query<Camera>
    private var cameras

    @ResMut
    private var input: Input

    @Res<ViewportUIOverlay>
    private var overlay

    init(world _: World) {}

    @MainActor
    func update(context: UpdateContext) async {
        let surface = overlay.surface
        var target: RenderTexture?
        cameras.forEach { camera in
            guard camera.isActive, case let .texture(handle) = camera.renderTarget, let texture = handle.asset else {
                return
            }
            if texture.width * texture.height > (target.map { $0.width * $0.height } ?? 0) {
                target = texture
            }
        }
        if let target {
            surface.resize(to: target)
        }

        var overlays: [(Entity, UIComponent)] = []
        components.forEach { entity, component in
            overlays.append((entity, component))
        }
        surface.mount(overlays, in: context.world)
        surface.deliver(&input)
    }
}

@PlainSystem
struct ViewportUIOverlayDrawSystem {
    @ResMut<ViewportUIOverlayFrame>
    private var frame

    @Res<ViewportUIOverlay>
    private var overlay

    @Res<DeltaTime?>
    private var deltaTime

    init(world _: World) {}

    @MainActor
    func update(context _: UpdateContext) async {
        guard let contexts = overlay.surface.redraw(after: deltaTime?.deltaTime ?? 0) else {
            return
        }
        frame.contexts = contexts
        frame.revision &+= 1
    }
}

@System
func ExtractViewportUIOverlay(
    _ frame: Extract<Res<ViewportUIOverlayFrame>>,
    _ extractedContexts: ResMut<ExtractedUIContexts>,
    _ buildState: ResMut<UIRenderBuildState>,
    _ revision: Local<Int> = 0
) {
    extractedContexts.contexts.removeAll(keepingCapacity: true)
    guard frame().revision != revision.wrappedValue else {
        return
    }
    revision.wrappedValue = frame().revision
    extractedContexts.contexts.append(contentsOf: frame().contexts)
    buildState.needsRebuild = true
}
