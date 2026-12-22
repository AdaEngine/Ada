#if os(Windows)
import AdaApp
@_spi(Internal) import AdaInput
import AdaRender
@_spi(Internal) import AdaUI
import AdaUtils
import Logging
import Mado
import Math
import WinSDK

final class WindowsWindowManager: UIWindowManager {
    let eventLoop: MadoDesktopEventLoop
    private let screenManager: WindowsScreenManager
    private let input = MadoInput()
    private let logger = Logger(label: "org.adaengine.windows")
    private var windowIDs: [Mado.WindowID: UIWindow.ID] = [:]
    private var synchronizing: Set<UIWindow.ID> = []
    private var drawingSuspendedByOcclusion: Set<UIWindow.ID> = []
    private var cursorShape: Input.CursorShape = .arrow
    private var mouseMode: Input.MouseMode = .visible
    private var buttonCaptureWindow: UIWindow.ID?
    private var pendingRetirements = 0
    private var exiting = false

    init(_ screenManager: WindowsScreenManager) throws {
        self.screenManager = screenManager
        eventLoop = try MadoDesktopEventLoop()
        super.init()
        eventLoop.submit { context in try? context.loop.listenToDevices(.whenFocused) }
    }

    isolated deinit { eventLoop.stop() }

    override func createWindow(for window: UIWindow) {
        guard !exiting else {
            return
        }
        let configuration = window.configuration
        let minSize = configuration.minimumSize
        let size = Size(width: max(window.frame.width, minSize.width, 1), height: max(window.frame.height, minSize.height, 1))
        let borderless = configuration.chrome == .borderless
        var attributes = WindowAttributes(
            title: configuration.title ?? window.title,
            surfaceSize: .logical(Self.logical(size)),
            minSurfaceSize: .logical(Self.logical(minSize)),
            isVisible: false,
            isResizable: configuration.isResizable,
            hasDecorations: !borderless
        )
        attributes.windows.activate = configuration.makeKey
        attributes.windows.acceptFileDrops = false // Ada Studio owns the OLE drop policy.
        attributes.windows.level = configuration.level == .normal ? .normal : .alwaysOnTop
        if borderless {
            attributes.windows.kind = .popup
            attributes.windows.skipTaskbar = true
            attributes.windows.owner = activeWindow.flatMap { ($0.systemWindow as? WindowsSystemWindow)?.address }
            let scale = screenManager.getMainScreen()?.scale ?? 1
            attributes.position = PhysicalPosition(x: Int32(window.frame.origin.x * scale), y: Int32(window.frame.origin.y * scale))
        }
        let customTitleBar = !borderless && configuration.titleBar.background == .transparent && !configuration.titleBar.reservesSafeArea
        let titleBarHeight = customTitleBar ? configuration.titleBar.dragRegionHeight ?? 32 : nil
        let nativeAttributes = attributes
        do {
            guard let renderer = unsafe RenderEngine.shared else { throw MadoError.operationUnavailable("Ada renderer") }
            let handle = try eventLoop.call { try $0.makeWindowsWindow(nativeAttributes, titleBarHeight: titleBarHeight) }
            guard let hwnd = unsafe HWND(bitPattern: handle.address) else { throw MadoError.operationUnavailable("Win32 surface") }
            let surface = unsafe WindowsSurface(windowId: window.id, windowHwnd: hwnd)
            do {
                try renderer.createWindow(window.id, for: surface, size: size.toSizeInt())
            } catch {
                eventLoop.submit { $0.windows[handle.id]?.destroy() }
                throw error
            }
            let systemWindow = unsafe WindowsSystemWindow(hwnd: hwnd, surface: surface, handle: handle, eventLoop: eventLoop)
            windowIDs[handle.id] = window.id
            window.systemWindow = systemWindow
            window.userInterfaceIdiom = .desktop
            synchronizeMetrics(window, systemWindow: systemWindow)
            window.minSize = minSize
            setWindowMode(window, mode: configuration.mode)
            super.createWindow(for: window)
        } catch {
            logger.error("Cannot create Mado window: \(error)")
        }
    }

    override func showWindow(_ window: UIWindow, isFocused: Bool) {
        guard let systemWindow = window.systemWindow as? WindowsSystemWindow else {
            return
        }
        let id = systemWindow.madoID
        let address = systemWindow.address
        let shown = try? eventLoop.call { context in
            guard let native = context.windows[id] else {
                return false
            }
            if isFocused {
                native.setVisible(true)
                native.focus()
            } else if let handle = unsafe HWND(bitPattern: address) {
                unsafe ShowWindow(handle, SW_SHOWNOACTIVATE)
            }
            native.requestRedraw()
            return true
        }
        guard shown == true else {
            return
        }
        window.windowDidAppear()
        if isFocused { setActiveWindow(window) }
    }

    override func closeWindow(_ window: UIWindow) {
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
        guard windows[window.id] != nil, let systemWindow = window.systemWindow as? WindowsSystemWindow,
              windowIDs.removeValue(forKey: systemWindow.madoID) != nil else { return }
        let id = systemWindow.madoID
        drawingSuspendedByOcclusion.remove(window.id)
        if !nativeDestroyed { eventLoop.submit { $0.windows[id]?.setVisible(false) } }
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
        guard !synchronizing.contains(window.id), let systemWindow = window.systemWindow as? WindowsSystemWindow else {
            return
        }
        systemWindow.size = size
    }

    override func setMinimumSize(_ size: Size, for window: UIWindow) {
        guard let id = (window.systemWindow as? WindowsSystemWindow)?.madoID else {
            return
        }
        let minSize = Self.logical(size)
        eventLoop.submit { $0.windows[id]?.setMinSurfaceSize(.logical(minSize)) }
    }

    override func setWindowMode(_ window: UIWindow, mode: UIWindow.Mode) {
        guard let id = (window.systemWindow as? WindowsSystemWindow)?.madoID else {
            return
        }
        let fullscreen = mode == .fullscreen
        let maximized = mode == .fullScreenWindowed
        window.isFullscreen = fullscreen
        eventLoop.submit { context in
            guard let native = context.windows[id] else {
                return
            }
            native.setFullscreen(fullscreen)
            if !fullscreen && (maximized || native.isMaximized) { native.setMaximized(maximized) }
        }
    }

    override func currentWindowMode(for window: UIWindow) -> UIWindow.Mode {
        if window.isFullscreen {
            return .fullscreen
        }
        let native = window.systemWindow as? WindowsSystemWindow
        return native?.isMaximized == true ? .fullScreenWindowed : .windowed
    }

    override func getScreen(for window: UIWindow) -> Screen? {
        guard let native = window.systemWindow as? WindowsSystemWindow,
              let monitor = unsafe MonitorFromWindow(native.hwnd, DWORD(MONITOR_DEFAULTTONEAREST)) else { return nil }
        return unsafe screenManager.makeScreen(from: monitor)
    }

    override func setCursorShape(_ shape: Input.CursorShape) {
        cursorShape = shape
        updateCursor()
    }

    override func updateCursor() {
        guard let id = (activeWindow?.systemWindow as? WindowsSystemWindow)?.madoID else {
            return
        }
        let icon = MadoInput.cursor(cursorShape)
        eventLoop.submit { $0.windows[id]?.setCursor(icon) }
    }

    override func getCursorShape() -> Input.CursorShape { cursorShape }
    override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
    override func getMouseMode() -> Input.MouseMode { mouseMode }

    override func setMouseMode(_ mode: Input.MouseMode) {
        setMouseMode(mode, requiresButtonCapture: false)
    }

    override func startRelativeMouseCapture() {
        setMouseMode(.captured, requiresButtonCapture: true)
    }

    private func setMouseMode(_ mode: Input.MouseMode, requiresButtonCapture: Bool) {
        guard let activeWindow, let systemWindow = activeWindow.systemWindow as? WindowsSystemWindow else {
            mouseMode = .visible
            buttonCaptureWindow = nil
            return
        }
        let id = systemWindow.madoID
        if mode == .visible {
            mouseMode = .visible
            buttonCaptureWindow = nil
            eventLoop.submit { context in
                guard let native = context.windows[id] else {
                    return
                }
                try? native.setCursorGrab(.none)
                native.setCursorVisible(true)
            }
            return
        }
        let address = systemWindow.address
        let grab: CursorGrabMode = switch mode {
        case .captured: .locked
        case .confined, .confinedHidden: .confined
        case .visible, .hidden: .none
        }
        do {
            try eventLoop.call { context in
                guard let native = context.windows[id], native.hasFocus else {
                    throw MadoError.operationUnavailable("Cursor capture without focus")
                }
                if requiresButtonCapture {
                    guard let handle = unsafe HWND(bitPattern: address), unsafe GetCapture() == handle else {
                        throw MadoError.operationUnavailable("Primary button capture")
                    }
                }
                try native.setCursorGrab(grab)
                native.setCursorVisible(mode == .visible || mode == .confined)
            }
            mouseMode = mode
            buttonCaptureWindow = requiresButtonCapture ? activeWindow.id : nil
        } catch {
            logger.debug("Mado mouse capture unavailable: \(error)")
        }
    }

    override func textInputFocusDidChange(_ isFocused: Bool) {
        guard let id = (activeWindow?.systemWindow as? WindowsSystemWindow)?.madoID else {
            return
        }
        eventLoop.submit { context in try? context.windows[id]?.setIMEEnabled(isFocused) }
    }

    func handle(_ event: MadoDesktopEvent) -> Bool {
        switch event {
        case .deadline:
            return true
        case .device(let device):
            guard mouseMode == .captured, let window = activeWindow,
                  let native = window.systemWindow as? WindowsSystemWindow else { return false }
            input.relativeMotion(device, window: window.id, scale: native.scaleFactor, input: inputRef)
            return true
        case let .liveWindowsGeometry(id, size, scale):
            guard let windowID = windowIDs[id], let window = windows[windowID],
                  let native = window.systemWindow as? WindowsSystemWindow else { return false }
            guard native.physicalSize != size || native.scaleFactor != scale else {
                return false
            }
            native.physicalSize = size
            native.scaleFactor = scale
            synchronizeMetrics(window, systemWindow: native)
            return true
        case let .window(id, event):
            guard let windowID = windowIDs[id], let window = windows[windowID],
                  let native = window.systemWindow as? WindowsSystemWindow else { return false }
            handle(event, window: window, native: native)
            return true
        }
    }

    private func handle(_ event: Mado.WindowEvent, window: UIWindow, native: WindowsSystemWindow) {
        switch event {
        case .surfaceResized(let size):
            native.physicalSize = size
            synchronizeMetrics(window, systemWindow: native)
        case .scaleFactorChanged(let scale) where scale.isFinite && scale > 0:
            native.scaleFactor = Float(scale)
            synchronizeMetrics(window, systemWindow: native)
        case .occluded(let occluded):
            if occluded {
                if window.canDraw {
                    drawingSuspendedByOcclusion.insert(window.id)
                    window.canDraw = false
                }
            } else if drawingSuspendedByOcclusion.remove(window.id) != nil {
                window.canDraw = true
                window.setNeedsDisplay()
            }
        case .redrawRequested:
            window.setNeedsPresentation()
        case .pointerCaptureLost:
            cancelPointerCapture(in: window.id)
        case .focused(true):
            setActiveWindow(window)
            updateCursor()
        case .focused(false):
            input.cancel(window: window.id, input: inputRef)
            resignActiveWindow(window)
        case .closeRequested:
            if window.windowShouldClose() { window.close() }
        case .destroyed:
            retireWindow(window, nativeDestroyed: true)
        default:
            input.receive(event, window: window.id, scale: native.scaleFactor, captured: mouseMode == .captured, input: inputRef)
        }
    }

    private func cancelPointerCapture(in window: RID) {
        if window == buttonCaptureWindow { nativeRelativeMouseCaptureDidEnd(in: window) }
        input.cancelPointer(window: window, input: inputRef)
    }

    private func synchronizeMetrics(_ window: UIWindow, systemWindow: WindowsSystemWindow) {
        let size = systemWindow.size
        guard size.width > 0 && size.height > 0 else {
            return
        }
        let frame = Rect(origin: .zero, size: size)
        if frame != window.frame {
            synchronizing.insert(window.id)
            window.frame = frame
            synchronizing.remove(window.id)
        }
        window.setNeedsLayout()
        do {
            unsafe try RenderEngine.shared?.resizeWindow(window.id, newSize: size.toSizeInt(), scaleFactor: systemWindow.scaleFactor)
        } catch {
            logger.error("Cannot resize Mado surface: \(error)")
        }
    }

    func presentNativeDialog<Result: Sendable>(_ operation: @escaping @Sendable (HWND?) -> Result) async -> Result {
        let owner = (activeWindow?.systemWindow as? WindowsSystemWindow)?.address
        return await withCheckedContinuation { continuation in
            eventLoop.perform { available in
                let handle = unsafe available ? owner.flatMap { unsafe HWND(bitPattern: $0) } : nil
                continuation.resume(returning: unsafe operation(handle))
            }
        }
    }

    func minimizeActiveWindow() -> Bool {
        guard let id = (activeWindow?.systemWindow as? WindowsSystemWindow)?.madoID else {
            return false
        }
        eventLoop.submit { $0.windows[id]?.setMinimized(true) }
        return true
    }

    func fileDropDestination(for window: UIWindow) -> WindowsNativeFileDrop? {
        guard let native = window.systemWindow as? WindowsSystemWindow else {
            return nil
        }
        if let destination = native.fileDropDestination {
            return destination
        }
        let destination = WindowsNativeFileDrop()
        let address = native.address
        guard (try? eventLoop.call { _ in destination.register(onWindow: address) }) == true else {
            return nil
        }
        native.fileDropDestination = destination
        return destination
    }

    private static func logical(_ size: Size) -> LogicalSize {
        LogicalSize(width: Double(size.width), height: Double(size.height))
    }
}
#endif
