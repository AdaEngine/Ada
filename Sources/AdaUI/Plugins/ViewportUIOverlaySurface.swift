import AdaECS
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaRender
import AdaUtils
import Foundation
import Math

/// Hosts the overlays of one offscreen game, laid out in the logical points of its render target.
@MainActor
final class ViewportUIOverlaySurface {
    let manager: ViewportUIWindowManager
    let window: UIWindow

    private var mounted: [ObjectIdentifier: UIView] = [:]
    private var failures: [Entity.ID: String] = [:]
    private var contentChanged = true

    init() {
        let manager = ViewportUIWindowManager()
        self.manager = manager
        window = UIWindow(
            frame: .zero,
            configuration: .init(chrome: .borderless, background: .transparent, showsImmediately: false),
            windowManager: manager
        )
        manager.setActiveWindow(window)
    }

    func resize(to target: RenderTexture) {
        let scale = max(target.scaleFactor, .leastNormalMagnitude)
        let size = Size(width: Float(target.width) / scale, height: Float(target.height) / scale)
        guard size != window.frame.size || scale != manager.scale else {
            return
        }
        manager.scale = scale
        manager.size = size
        window.frame = Rect(origin: .zero, size: size)
        for view in mounted.values {
            view.frame = window.bounds
            view.setNeedsLayout()
        }
        contentChanged = true
    }

    /// Attaches the overlays of active entities and detaches the others.
    func mount(_ overlays: [(Entity, UIComponent)], in world: World) {
        let runtime = world.getResource(UIComponentRuntimeResource.self)?.runtime
        let primaryWindow = world.getResource(PrimaryWindowId.self)?.windowId
        var active: [ObjectIdentifier: UIView] = [:]
        var currentFailures: [Entity.ID: String] = [:]
        for (entity, component) in overlays where entity.isActive && component.behaviour == .overlay {
            guard component.windowRef == .primary || component.windowRef == primaryWindow.map(WindowRef.windowId) else {
                continue
            }
            let view: UIView
            do {
                view = try component.resolveView(runtime: runtime)
            } catch {
                let message = error.localizedDescription
                currentFailures[entity.id] = message
                if failures[entity.id] != message {
                    RuntimeLogStore.shared.append(level: "error", label: "AdaUI.ViewportOverlay", message: "\(entity.name): \(message)")
                }
                continue
            }
            if view.parentView !== window {
                attach(view, entity: entity, world: world)
            }
            active[ObjectIdentifier(view)] = view
        }
        for (id, view) in mounted where active[id] == nil {
            if view.parentView === window {
                view.removeFromParentView()
            }
            contentChanged = true
        }
        mounted = active
        failures = currentFailures
    }

    /// Routes the game's input to the overlays. The input arrives with the identifiers of whatever produced it (the
    /// hosting window or an automation driver), all of which address this surface.
    func deliver(_ input: inout Input) {
        guard !mounted.isEmpty else {
            return
        }
        window.sendPendingInput(&input, acceptsEveryWindow: true)
        for (pointer, position) in input.pointerLocations where window.blocksScenePicking(pointer: pointer, at: position) {
            input.blockScenePicking(for: pointer)
        }
    }

    /// Lays out and updates the overlays, returning new draw commands only when the picture changed.
    func redraw(after deltaTime: AdaUtils.TimeInterval) -> [UIGraphicsContext]? {
        window.internalUpdate(deltaTime)
        guard contentChanged || window.needsDisplay else {
            return nil
        }
        contentChanged = false
        window.needsDisplay = false

        var context = UIGraphicsContext()
        context.windowId = window.id
        context.isWindowOverlay = true
        // The window itself is transparent and covers the whole game; only its content is drawn.
        for subview in window.zSortedChildren {
            subview.draw(with: context)
        }
        context.commitDraw()
        var contexts = [context]
        for case let overlay as UIWindowOverlayView in window.subviews {
            var overlayContext = UIGraphicsContext()
            overlayContext.windowId = window.id
            overlayContext.isWindowOverlay = true
            overlay.drawOverlay(with: overlayContext)
            overlayContext.commitDraw()
            contexts.append(overlayContext)
        }
        return contexts
    }

    private func attach(_ view: UIView, entity: Entity, world: World) {
        view.removeFromParentView()
        if let owner = view as? ViewOwner {
            var environment = EnvironmentValues()
            environment.entity = entity
            environment.world = world
            environment.windowManager = manager
            owner.updateEnvironment(environment)
        }
        view.autoresizingRules = [.flexibleWidth, .flexibleHeight]
        view.frame = window.bounds
        window.addSubview(view)
        contentChanged = true
    }
}

/// A window manager without a native window: the surface exists only inside the game's render target.
final class ViewportUIWindowManager: UIWindowManager, ScreenManager {
    nonisolated private final class ViewportScreen: SystemScreen {}

    var scale: Float = 1
    var size: Size = .zero
    private let screenIdentity = ViewportScreen()
    private lazy var screen = Screen(systemScreen: screenIdentity, screenManager: self)

    override func showWindow(_ window: UIWindow, isFocused _: Bool) { setActiveWindow(window) }
    override func closeWindow(_: UIWindow) {}
    override func resizeWindow(_: UIWindow, size _: Size) {}
    override func setMinimumSize(_: Size, for _: UIWindow) {}
    override func setWindowMode(_: UIWindow, mode _: UIWindow.Mode) {}
    override func getScreen(for _: UIWindow) -> Screen? { screen }
    override func setCursorShape(_: Input.CursorShape) {}
    override func getCursorShape() -> Input.CursorShape { .arrow }
    override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
    override func updateCursor() {}

    nonisolated func getMainScreen() -> Screen? { MainActor.assumeIsolated { screen } }
    nonisolated func getScreens() -> [Screen] { MainActor.assumeIsolated { [screen] } }
    nonisolated func getSize(for _: Screen) -> Size { MainActor.assumeIsolated { size } }
    nonisolated func getScreenScale(for _: Screen) -> Float { MainActor.assumeIsolated { scale } }
    nonisolated func getBrightness(for _: Screen) -> Float { 1 }
    nonisolated func makeScreen(from systemScreen: SystemScreen) -> Screen {
        Screen(systemScreen: systemScreen, screenManager: self)
    }
}
