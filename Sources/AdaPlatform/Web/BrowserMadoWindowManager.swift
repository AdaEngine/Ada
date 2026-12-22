#if WASM && canImport(Mado)
@_spi(Internal) import AdaInput
import AdaRender
@_spi(Internal) import AdaUI
import AdaUtils
import JavaScriptKit
import Logging
import Mado
import Math

final class BrowserMadoWindowManager: UIWindowManager, ApplicationHandler {
    enum Frame: Sendable {
        case event
        case redraw
    }

    private let clock: AsyncStream<Frame>.Continuation
    let frames: AsyncStream<Frame>
    private let loop: EventLoop
    private var activeLoop: ActiveEventLoop?
    private let screenManager: BrowserScreenManager
    private let events = MadoInput()
    private let logger = Logger(label: "org.adaengine.browser")
    private var windowIDs: [Mado.WindowID: UIWindow.ID] = [:]
    private var synchronizing: Set<UIWindow.ID> = []
    private var pendingRetirements = 0
    private var replacement: (window: UIWindow, focus: Bool?)?
    private var exiting = false
    private var cursorShape: Input.CursorShape = .arrow
    private var mouseMode: Input.MouseMode = .visible

    var isReplacingWindow: Bool { replacement != nil }

    init(screenManager: BrowserScreenManager) throws {
        self.screenManager = screenManager
        loop = try EventLoop()
        (frames, clock) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
        Screen.screenManager = screenManager
        try loop.runApp(self)
    }

    func canCreateSurfaces(_ eventLoop: ActiveEventLoop) {
        activeLoop = eventLoop
    }

    func proxyWakeUp(_ eventLoop: ActiveEventLoop) { clock.yield(.event) }

    func exiting(_ eventLoop: ActiveEventLoop) {
        activeLoop = nil
        clock.finish()
    }

    override func createWindow(for window: UIWindow) {
        guard !exiting, let activeLoop else {
            return
        }
        guard windows.isEmpty, replacement == nil else {
            logger.error("The browser render host supports one window at a time")
            return
        }
        if pendingRetirements > 0 {
            replacement = (window, nil)
            return
        }
        let configuration = window.configuration
        let requestedSize = configuration.frame.size
        let size = BrowserRenderSurface.viewportSize(fallback: requestedSize)
        let attributes = WindowAttributes(
            title: configuration.title ?? "AdaEngine",
            surfaceSize: .logical(LogicalSize(width: Double(size.width), height: Double(size.height))),
            isVisible: false,
            isResizable: false,
            hasDecorations: false
        )
        do {
            let native = try activeLoop.createWindow(attributes)
            guard case .web(let canvasID) = native.nativeHandle,
                  let host = JSObject.global.__adaMadoHost.object,
                  let canvas = host.canvas?(Double(canvasID)).object,
                  let renderer = unsafe RenderEngine.shared else {
                native.destroy()
                throw MadoError.operationUnavailable("Ada browser render canvas")
            }
            canvas.id = .string("ada-canvas-\(window.id)")
            let surface = BrowserMadoWindow(window: native, canvas: canvas, title: attributes.title)
            do {
                try renderer.createWindow(window.id, for: surface, size: surface.size.toSizeInt())
            } catch {
                native.destroy()
                throw error
            }
            windowIDs[native.id] = window.id
            window.systemWindow = surface
            window.canDraw = false
            synchronize(window, surface: surface)
            super.createWindow(for: window)
        } catch {
            logger.error("Cannot create Mado canvas: \(error)")
        }
    }

    override func showWindow(_ window: UIWindow, isFocused: Bool) {
        if replacement?.window === window {
            replacement?.focus = isFocused
            return
        }
        guard let surface = window.systemWindow as? BrowserMadoWindow else {
            return
        }
        surface.window.setVisible(true)
        synchronize(window, surface: surface)
        window.setNeedsPresentation()
        surface.window.requestRedraw()
        if isFocused {
            setActiveWindow(window)
            _ = surface.canvas.focus?()
        }
        window.windowDidAppear()
    }

    override func closeWindow(_ window: UIWindow) {
        guard window.windowShouldClose() else {
            return
        }
        if replacement?.window === window {
            replacement = nil
            return
        }
        retireWindow(window)
    }

    private func retireWindow(_ window: UIWindow) {
        guard windows[window.id] != nil, let surface = window.systemWindow as? BrowserMadoWindow,
              windowIDs.removeValue(forKey: surface.window.id) != nil else { return }
        surface.window.setWebPointerLocked(false)
        if mouseMode == .captured {
            mouseMode = .visible
        }
        events.cancel(window: window.id, input: inputRef)
        resignActiveWindow(window)
        pendingRetirements += 1
        removeWindow(window, setActiveAnotherIfNeeded: !exiting)
        window.systemWindow = nil
        let completion: @MainActor @Sendable () -> Void = { [self] in
            unsafe RenderEngine.shared?.detachRetiredBrowserCanvas(surface.canvas)
            surface.window.destroy()
            pendingRetirements -= 1
            if pendingRetirements == 0, let replacement {
                self.replacement = nil
                createWindow(for: replacement.window)
                if let focus = replacement.focus { showWindow(replacement.window, isFocused: focus) }
            }
            stopIfReady()
        }
        if let renderer = unsafe RenderEngine.shared {
            renderer.afterPendingWindowRetirement(completion)
        } else {
            completion()
        }
        if !exiting { activeLoop?.createProxy().wakeUp() }
    }

    func requestExit() {
        guard !exiting else {
            return
        }
        exiting = true
        replacement = nil
        for window in Array(windows) { retireWindow(window) }
        stopIfReady()
    }

    private func stopIfReady() {
        guard exiting, pendingRetirements == 0 else {
            return
        }
        activeLoop?.exit()
        activeLoop?.createProxy().wakeUp()
    }

    func requestFrames() {
        guard !exiting else {
            return
        }
        for window in windows where window.canDraw {
            (window.systemWindow as? BrowserMadoWindow)?.window.requestRedraw()
        }
    }

    override func resizeWindow(_ window: UIWindow, size: Size) {
        guard !synchronizing.contains(window.id), let surface = window.systemWindow as? BrowserMadoWindow else {
            return
        }
        surface.size = size
    }

    override func setMinimumSize(_: Size, for _: UIWindow) {}

    override func setWindowMode(_ window: UIWindow, mode: UIWindow.Mode) {
        (window.systemWindow as? BrowserMadoWindow)?.window.setFullscreen(mode != .windowed)
    }

    override func getScreen(for _: UIWindow) -> Screen? { screenManager.getMainScreen() }
    override func getCursorShape() -> Input.CursorShape { cursorShape }
    override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
    override func getMouseMode() -> Input.MouseMode { mouseMode }

    override func setCursorShape(_ shape: Input.CursorShape) {
        cursorShape = shape
        updateCursor()
    }

    override func updateCursor() {
        let icon = mouseMode == .hidden || mouseMode == .confinedHidden ? nil : MadoInput.cursor(cursorShape)
        (activeWindow?.systemWindow as? BrowserMadoWindow)?.window.setCursor(icon)
    }

    override func setMouseMode(_ mode: Input.MouseMode) {
        guard let native = (activeWindow?.systemWindow as? BrowserMadoWindow)?.window else {
            return
        }
        native.setWebPointerLocked(mode == .captured)
        if mode != .captured {
            mouseMode = mode
            updateCursor()
        }
    }

    override func textInputFocusDidChange(_ isFocused: Bool) {
        try? (activeWindow?.systemWindow as? BrowserMadoWindow)?.window.setIMEEnabled(isFocused)
    }

    func windowEvent(_ eventLoop: ActiveEventLoop, windowID: Mado.WindowID, event: Mado.WindowEvent) {
        guard let id = windowIDs[windowID], let window = windows[id],
              let surface = window.systemWindow as? BrowserMadoWindow else { return }
        switch event {
        case .surfaceResized, .scaleFactorChanged:
            synchronize(window, surface: surface)
        case .focused(true):
            setActiveWindow(window)
            if !window.canDraw { clock.yield(.event) }
        case .focused(false):
            events.cancel(window: id, input: inputRef)
            resignActiveWindow(window)
            if !window.canDraw { clock.yield(.event) }
        case .closeRequested:
            window.close()
        case .webCanvasDetached:
            retireWindow(window)
        case .occluded(let occluded):
            surface.isMounted = !occluded
            if occluded { suspendPresentation(window, surface: surface) } else { synchronize(window, surface: surface) }
            clock.yield(.event)
        case .redrawRequested:
            clock.yield(.redraw)
        case .keyboardInput(let key) where key.key?.lowercased() == "v" &&
            (key.modifiers.contains(.control) || key.modifiers.contains(.system)):
            // The browser's paste event delivers the system clipboard to Mado.
            break
        case .pointerLockChanged(let locked):
            mouseMode = locked ? .captured : .visible
            updateCursor()
        case let .relativePointerMotion(x, y):
            if mouseMode == .captured { events.relativeMotion(.mouseMotion(x: x, y: y), window: id, scale: surface.scaleFactor, input: inputRef) }
        default:
            events.receive(event, window: id, scale: surface.scaleFactor, captured: mouseMode == .captured, input: inputRef)
            if !window.canDraw { clock.yield(.event) }
        }
    }

    private func synchronize(_ window: UIWindow, surface: BrowserMadoWindow) {
        let wasDrawable = window.canDraw
        let size = surface.size
        if surface.isMounted, !surface.isPresentationRetiring, !surface.hasRenderSurface,
           size.width > 0, size.height > 0, let renderer = unsafe RenderEngine.shared {
            do {
                try renderer.createWindow(window.id, for: surface, size: size.toSizeInt())
                surface.hasRenderSurface = true
                window.setNeedsPresentation()
            } catch {
                logger.error("Cannot resume Mado canvas presentation: \(error)")
            }
        }
        window.canDraw = surface.hasRenderSurface && surface.isMounted && surface.window.isVisible && size.width > 0 && size.height > 0
        guard size.width > 0 && size.height > 0 else {
            return
        }
        if window.frame.size != size {
            synchronizing.insert(window.id)
            window.frame.size = size
            synchronizing.remove(window.id)
        }
        window.setNeedsLayout()
        unsafe try? RenderEngine.shared?.resizeWindow(window.id, newSize: size.toSizeInt(), scaleFactor: surface.scaleFactor)
        // Retirement can complete after the remount event has already been processed.
        if !wasDrawable && window.canDraw { surface.window.requestRedraw() }
    }

    private func suspendPresentation(_ window: UIWindow, surface: BrowserMadoWindow) {
        window.canDraw = false
        guard surface.hasRenderSurface, let renderer = unsafe RenderEngine.shared else {
            return
        }
        do {
            try renderer.destroyWindow(window.id)
        } catch {
            logger.error("Cannot suspend Mado canvas presentation: \(error)")
            return
        }
        surface.hasRenderSurface = false
        surface.isPresentationRetiring = true
        renderer.afterPendingWindowRetirement { [weak self, weak window] in
            renderer.detachRetiredBrowserCanvas(surface.canvas)
            surface.isPresentationRetiring = false
            guard let window, (window.systemWindow as? BrowserMadoWindow) === surface else {
                return
            }
            self?.synchronize(window, surface: surface)
        }
    }
}

@MainActor
private final class BrowserMadoWindow: SystemWindow, BrowserCanvasRenderSurface {
    let window: Mado.Window
    let canvas: JSObject
    var isMounted = true
    var hasRenderSurface = true
    var isPresentationRetiring = false
    var title: String { didSet { window.setTitle(title) } }

    init(window: Mado.Window, canvas: JSObject, title: String) {
        self.window = window
        self.canvas = canvas
        self.title = title
    }

    var scaleFactor: Float { Float(window.scaleFactor) }
    var prefferedPixelFormat: PixelFormat { .bgra8 }

    var size: Size {
        get { Size(width: Float(window.surfaceSize.width) / scaleFactor, height: Float(window.surfaceSize.height) / scaleFactor) }
        set { window.requestSurfaceSize(.logical(LogicalSize(width: Double(newValue.width), height: Double(newValue.height)))) }
    }

    var position: Point {
        get { Point(x: Float(window.outerPosition.x) / scaleFactor, y: Float(window.outerPosition.y) / scaleFactor) }
        set { window.setOuterPosition(PhysicalPosition(x: Int32(newValue.x * scaleFactor), y: Int32(newValue.y * scaleFactor))) }
    }
}
#endif
