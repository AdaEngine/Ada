#if os(Linux)
@_spi(Internal) import AdaInput
import AdaRender
@_spi(Internal) import AdaUI
import AdaUtils
import Logging
import Mado
import Math

final class LinuxMadoWindowManager: UIWindowManager {
    let eventLoop: MadoDesktopEventLoop
    let screens: LinuxMadoScreenManager
    private let input = MadoInput()
    private let logger = Logger(label: "org.adaengine.linux")
    private var windowIDs: [Mado.WindowID: UIWindow.ID] = [:]
    private var popupParents: [Mado.WindowID: Mado.WindowID] = [:]
    private var synchronizing: Set<UIWindow.ID> = []
    private var cursorShape: Input.CursorShape = .arrow
    private var mouseMode: Input.MouseMode = .visible
    private var pendingRetirements = 0
    private var exiting = false

    init(eventLoop: MadoDesktopEventLoop) throws {
        self.eventLoop = eventLoop
        let monitors = try eventLoop.call { $0.loop.availableMonitors() }
        screens = LinuxMadoScreenManager(monitors)
        super.init()
        eventLoop.submit { context in try? context.loop.listenToDevices(.whenFocused) }
    }

    isolated deinit { eventLoop.stop() }

    override func writeClipboardText(_ text: String) {
        let logger = self.logger
        eventLoop.submit { context in
            do {
                try context.loop.setClipboardText(text)
            } catch {
                logger.warning("Cannot write to the system clipboard: \(error)")
            }
        }
    }

    override func createWindow(for window: UIWindow) {
        guard !exiting else {
            return
        }
        let configuration = window.configuration
        let minSize = configuration.minimumSize
        let size = Size(width: max(window.frame.width, minSize.width, 1), height: max(window.frame.height, minSize.height, 1))
        let popup = configuration.chrome == .borderless && configuration.level == .floating && !configuration.makeKey
        var attributes = WindowAttributes(
            title: configuration.title ?? "AdaEngine",
            surfaceSize: .logical(size.madoLogicalSize),
            minSurfaceSize: .logical(minSize.madoLogicalSize),
            isVisible: false,
            isResizable: configuration.isResizable,
            hasDecorations: configuration.chrome != .borderless
        )
        attributes.linux.applicationID = "org.adaengine.application"
        attributes.linux.x11OverrideRedirect = popup
        attributes.position = PhysicalPosition(x: Int32(window.frame.origin.x), y: Int32(window.frame.origin.y))
        var popupParent: Mado.WindowID?
        if popup, let parent = activeWindow?.systemWindow as? LinuxMadoWindow {
            switch parent.handle {
            case .x11(_, let nativeWindow):
                attributes.linux.x11TransientFor = nativeWindow
                attributes.linux.x11WindowTypes = [.popupMenu]
            case .wayland:
                popupParent = parent.id
                let anchor = window.frame.origin - parent.contentPosition
                let positioner = WaylandPopupPositioner(
                    anchorPosition: PhysicalPosition(x: Int32(anchor.x), y: Int32(anchor.y)),
                    anchorSize: PhysicalSize(width: 1, height: 1)
                )
                attributes.linux.waylandRole = .popup(parent: parent.id, positioner: positioner, grab: false)
            }
        }
        let nativeAttributes = attributes
        do {
            guard let renderer = unsafe RenderEngine.shared else { throw MadoError.operationUnavailable("Ada renderer") }
            let snapshot = try eventLoop.call { try LinuxMadoWindowInfo($0.makeWindow(attributes: nativeAttributes)) }
            let native = LinuxMadoWindow(snapshot, title: attributes.title, eventLoop: eventLoop)
            let drawableSize = native.size.width > 0 && native.size.height > 0 ? native.size : size
            do {
                let surface = try native.renderSurface { [weak self, weak window] error in
                    guard let self, let window, windowIDs[snapshot.id] == window.id else {
                        return
                    }
                    logger.error("Cannot attach a render surface to the Wayland window: \(error)")
                    retireWindow(window, nativeDestroyed: false)
                }
                try renderer.createWindow(window.id, for: surface, size: drawableSize.toSizeInt())
            } catch {
                eventLoop.submit { $0.windows[snapshot.id]?.destroy() }
                throw error
            }
            windowIDs[snapshot.id] = window.id
            popupParents[snapshot.id] = popupParent
            window.systemWindow = native
            window.userInterfaceIdiom = .desktop
            window.canDraw = false
            updateFrame(window, size: drawableSize)
            window.minSize = minSize
            setWindowMode(window, mode: configuration.mode)
            super.createWindow(for: window)
        } catch {
            logger.error("Cannot create Linux Mado window: \(error)")
        }
    }

    override func showWindow(_ window: UIWindow, isFocused: Bool) {
        guard let native = window.systemWindow as? LinuxMadoWindow else {
            return
        }
        native.isShown = true
        let id = native.id
        eventLoop.submit { context in
            guard let native = context.windows[id] else {
                return
            }
            native.setVisible(true)
            if isFocused { try? native.activate() }
            native.requestRedraw()
        }
        window.windowDidAppear()
    }

    override func closeWindow(_ window: UIWindow) {
        guard window.windowShouldClose() else {
            return
        }
        retireWindow(window, nativeDestroyed: false)
    }

    func requestExit() {
        guard !exiting else {
            return
        }
        exiting = true
        for window in Array(windows) { retireWindow(window, nativeDestroyed: false) }
        stopIfReady()
    }

    private func retireWindow(_ window: UIWindow, nativeDestroyed: Bool) {
        guard windows[window.id] != nil, let native = window.systemWindow as? LinuxMadoWindow,
              windowIDs.removeValue(forKey: native.id) != nil else { return }
        let id = native.id
        let descendants = popupParents.compactMap { child, parent in parent == id ? windowIDs[child] : nil }
        for childID in descendants {
            if let child = windows[childID] { retireWindow(child, nativeDestroyed: nativeDestroyed) }
        }
        popupParents.removeValue(forKey: id)
        native.waylandPermission?.setReady(false)
        input.cancel(window: window.id, input: inputRef)
        resignActiveWindow(window)
        pendingRetirements += 1
        removeWindow(window, setActiveAnotherIfNeeded: !exiting)
        window.systemWindow = nil
        let completion: @MainActor @Sendable () -> Void = { [self] in
            if !nativeDestroyed { eventLoop.submit { $0.windows[id]?.destroy() } }
            pendingRetirements -= 1
            stopIfReady()
        }
        if let renderer = unsafe RenderEngine.shared {
            renderer.afterPendingWindowRetirement(completion)
        } else {
            completion()
        }
    }

    private func stopIfReady() {
        if exiting && pendingRetirements == 0 { eventLoop.stop() }
    }

    override func resizeWindow(_ window: UIWindow, size: Size) {
        guard !synchronizing.contains(window.id), let native = window.systemWindow as? LinuxMadoWindow else {
            return
        }
        native.size = size
    }

    override func setMinimumSize(_ size: Size, for window: UIWindow) {
        guard let native = window.systemWindow as? LinuxMadoWindow else {
            return
        }
        let id = native.id
        let size = size.madoLogicalSize
        eventLoop.submit { $0.windows[id]?.setMinSurfaceSize(.logical(size)) }
    }

    override func setWindowMode(_ window: UIWindow, mode: UIWindow.Mode) {
        guard let id = (window.systemWindow as? LinuxMadoWindow)?.id else {
            return
        }
        let fullscreen = mode == .fullscreen
        let maximized = mode == .fullScreenWindowed
        window.isFullscreen = fullscreen
        eventLoop.submit { context in
            guard let native = context.windows[id] else {
                return
            }
            if fullscreen {
                native.setMaximized(false)
                native.setFullscreen(true)
            } else {
                native.setFullscreen(false)
                native.setMaximized(maximized)
            }
        }
    }

    override func currentWindowMode(for window: UIWindow) -> UIWindow.Mode {
        guard let id = (window.systemWindow as? LinuxMadoWindow)?.id,
              let mode = try? eventLoop.call({ context -> UIWindow.Mode? in
                  guard let native = context.windows[id] else {
                      return nil
                  }
                  if native.isFullscreen {
                      return .fullscreen
                  }
                  return native.isMaximized ? .fullScreenWindowed : .windowed
              }) else {
            return super.currentWindowMode(for: window)
        }
        return mode
    }

    override func getScreen(for window: UIWindow) -> Screen? {
        guard let monitor = (window.systemWindow as? LinuxMadoWindow)?.metrics.monitor else {
            return screens.getMainScreen()
        }
        return screens.screen(for: monitor)
    }

    override func getCursorShape() -> Input.CursorShape { cursorShape }
    override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
    override func getMouseMode() -> Input.MouseMode { mouseMode }

    override func setCursorShape(_ shape: Input.CursorShape) {
        cursorShape = shape
        updateCursor()
    }

    override func updateCursor() {
        guard let id = (activeWindow?.systemWindow as? LinuxMadoWindow)?.id else {
            return
        }
        let visible = mouseMode == .visible || mouseMode == .confined
        let icon = visible ? MadoInput.cursor(cursorShape) : nil
        eventLoop.submit { $0.windows[id]?.setCursor(icon) }
    }

    override func setMouseMode(_ mode: Input.MouseMode) {
        guard let native = activeWindow?.systemWindow as? LinuxMadoWindow else {
            return
        }
        let id = native.id
        let grab: CursorGrabMode = switch mode {
        // XInput2 supplies raw motion while the X11 pointer is confined.
        case .captured: native.handle.isWayland ? .locked : .confined
        case .confined, .confinedHidden: .confined
        case .visible, .hidden: .none
        }
        do {
            try eventLoop.call { context in
                guard let native = context.windows[id] else { throw MadoError.eventLoopInactive }
                try native.setCursorGrab(grab)
            }
            mouseMode = mode
            updateCursor()
        } catch {
            logger.debug("Mado mouse capture unavailable: \(error)")
        }
    }

    override func textInputFocusDidChange(_ isFocused: Bool) {
        guard let id = (activeWindow?.systemWindow as? LinuxMadoWindow)?.id else {
            return
        }
        eventLoop.submit { context in try? context.windows[id]?.setIMEEnabled(isFocused) }
    }

    func requestWaylandRedraws() {
        let ids = windows.compactMap { window -> Mado.WindowID? in
            guard let native = window.systemWindow as? LinuxMadoWindow, native.isShown, !native.isOccluded,
                  native.waylandPermission?.beginRequest() == true else { return nil }
            return native.id
        }
        if !ids.isEmpty {
            eventLoop.submit { context in
                for id in ids { context.windows[id]?.requestRedraw() }
            }
        }
    }

    func retrySkippedPresentations(using renderer: RenderEngine) {
        for window in windows where window.canDraw && !window.isHidden {
            if let native = window.systemWindow as? LinuxMadoWindow, native.waylandPermission?.isReady == true {
                renderer.retryWindowPresentationIfNeeded(window.id)
            }
        }
    }

    func handle(_ event: MadoDesktopEvent) -> Bool {
        switch event {
        case .deadline:
            return true
        case .device(let device):
            guard mouseMode == .captured, let window = activeWindow, let native = window.systemWindow as? LinuxMadoWindow else {
                return false
            }
            input.relativeMotion(device, window: window.id, scale: native.scale, input: inputRef)
            return true
        case let .window(id, event):
            guard let windowID = windowIDs[id], let window = windows[windowID],
                  let native = window.systemWindow as? LinuxMadoWindow else {
                return false
            }
            handle(event, window: window, native: native)
            // Wayland redraws replenish drawable permission after a compositor callback.
            // The application deadline still governs when another update is due.
            return event != .redrawRequested || native.waylandPermission == nil
        }
    }

    private func handle(_ event: Mado.WindowEvent, window: UIWindow, native: LinuxMadoWindow) {
        switch event {
        case .surfaceResized, .scaleFactorChanged, .moved:
            synchronizeMetrics(window, native: native)
        case .occluded(let occluded):
            native.isOccluded = occluded
            window.canDraw = native.isShown && !occluded
            if occluded { native.waylandPermission?.setReady(false) }
            if !occluded { window.setNeedsPresentation() }
        case .redrawRequested:
            if native.isShown && !native.isOccluded {
                window.canDraw = true
                native.waylandPermission?.setReady(true)
                if native.waylandPermission == nil { window.setNeedsPresentation() }
            }
        case .focused(true):
            setActiveWindow(window)
            updateCursor()
        case .focused(false):
            input.cancel(window: window.id, input: inputRef)
            resignActiveWindow(window)
        case .closeRequested:
            window.close()
        case .destroyed:
            retireWindow(window, nativeDestroyed: true)
        default:
            input.receive(event, window: window.id, scale: native.scale, captured: mouseMode == .captured, input: inputRef)
        }
    }

    private func synchronizeMetrics(_ window: UIWindow, native: LinuxMadoWindow) {
        let id = native.id
        guard let metrics = try? eventLoop.call({ $0.windows[id].map(LinuxMadoWindowMetrics.init) }) else {
            return
        }
        let previousSize = native.size
        let previousScale = native.scale
        native.metrics = metrics
        let size = native.size
        guard size.width > 0 && size.height > 0, size != previousSize || native.scale != previousScale else {
            return
        }
        updateFrame(window, size: size)
        do {
            unsafe try RenderEngine.shared?.resizeWindow(window.id, newSize: size.toSizeInt(), scaleFactor: native.scale)
        } catch {
            logger.error("Cannot resize Mado surface: \(error)")
        }
    }

    private func updateFrame(_ window: UIWindow, size: Size) {
        let frame = Rect(origin: .zero, size: size)
        if frame != window.frame {
            synchronizing.insert(window.id)
            window.frame = frame
            synchronizing.remove(window.id)
        }
        window.setNeedsLayout()
    }
}
#endif
