#if os(Linux)
    @_spi(Internal) import AdaInput
    import AdaRender
    @_spi(Internal) import AdaUI
    import AdaUtils
    import Foundation
    import Logging
    import Math
    import X11

    @MainActor
    final class LinuxWindowManager: UIWindowManager {
        let display: LinuxDisplay
        private var nativeWindows: [UIWindow.ID: LinuxSystemWindow] = [:]
        private var windowIDs: [X11.Window: UIWindow.ID] = [:]
        private var renderedSizes: [UIWindow.ID: Size] = [:]
        private var synchronizingWindows: Set<UIWindow.ID> = []
        private var cursorShape: Input.CursorShape = .arrow
        private var mouseMode: Input.MouseMode = .visible
        private var cursor: X11.Cursor = 0
        private var invisibleCursor: X11.Cursor = 0
        private lazy var relativePointer = LinuxRelativePointer(display: display)
        private let deleteWindow: Atom
        private let protocols: Atom
        private let input = LinuxInput()

        init(display: LinuxDisplay) {
            self.display = display
            deleteWindow = unsafe XInternAtom(display.pointer, "WM_DELETE_WINDOW", 0)
            protocols = unsafe XInternAtom(display.pointer, "WM_PROTOCOLS", 0)
            super.init()
        }

        isolated deinit {
            if cursor != 0 { unsafe XFreeCursor(display.pointer, cursor) }
            if invisibleCursor != 0 { unsafe XFreeCursor(display.pointer, invisibleCursor) }
        }

        override func createWindow(for window: UIWindow) {
            let minimum = window.configuration.minimumSize
            let size = Size(width: max(window.frame.width, minimum.width, 1), height: max(window.frame.height, minimum.height, 1))
            let handle = unsafe XCreateSimpleWindow(
                display.pointer,
                XDefaultRootWindow(display.pointer),
                Int32(window.frame.origin.x),
                Int32(window.frame.origin.y),
                UInt32(size.width),
                UInt32(size.height),
                0,
                0,
                0
            )
            guard handle != 0 else {
                Logger(label: "org.adaengine.linux").error("Cannot create X11 window")
                return
            }
            if window.configuration.chrome == .borderless, window.configuration.level == .floating, !window.configuration.makeKey {
                // A context menu must stay above its parent without asking the window manager to take keyboard focus.
                var attributes = XSetWindowAttributes()
                attributes.override_redirect = 1
                unsafe XChangeWindowAttributes(display.pointer, handle, UInt(CWOverrideRedirect), &attributes)
            }
            let native = LinuxSystemWindow(display: display, handle: handle)
            nativeWindows[window.id] = native
            windowIDs[handle] = window.id
            native.title = window.configuration.title ?? "AdaEngine"
            unsafe ada_x11_set_decorated(display.pointer, handle, window.configuration.chrome == .borderless ? 0 : 1)
            native.onClose = { [weak self, weak window] in
                if let window { self?.closeWindow(window) }
            }
            unsafe XSelectInput(
                display.pointer,
                handle,
                KeyPressMask | KeyReleaseMask | ButtonPressMask | ButtonReleaseMask
                    | PointerMotionMask | FocusChangeMask | StructureNotifyMask | ExposureMask | EnterWindowMask | LeaveWindowMask
            )
            var closeAtom = deleteWindow
            unsafe XSetWMProtocols(display.pointer, handle, &closeAtom, 1)
            setMinimumSize(minimum, for: window)
            synchronizingWindows.insert(window.id)
            window.frame = Rect(origin: .zero, size: size)
            synchronizingWindows.remove(window.id)
            window.systemWindow = native
            do {
                guard let renderer = unsafe RenderEngine.shared else {
                    throw LinuxWindowError.rendererUnavailable
                }
                try renderer.createWindow(window.id, for: native, size: size.toSizeInt())
                renderedSizes[window.id] = size
            } catch {
                Logger(label: "org.adaengine.linux").error("Cannot create render window: \(error)")
                windowIDs[handle] = nil
                nativeWindows[window.id] = nil
                window.systemWindow = nil
                native.destroy()
                return
            }
            super.createWindow(for: window)
            setWindowMode(window, mode: window.configuration.mode)
        }

        override func showWindow(_ window: UIWindow, isFocused: Bool) {
            guard let native = nativeWindows[window.id] else {
                return
            }
            unsafe XMapWindow(display.pointer, native.handle)
            if isFocused {
                unsafe XRaiseWindow(display.pointer, native.handle)
                unsafe XFlush(display.pointer)
                // Focus is assigned by the window manager when MapNotify/FocusIn arrive.
                setActiveWindow(window)
            }
            unsafe XFlush(display.pointer)
            window.windowDidAppear()
        }

        override func closeWindow(_ window: UIWindow) {
            guard window.windowShouldClose(), let native = nativeWindows[window.id] else {
                return
            }
            input.releaseAll(for: window, inputRef: inputRef)
            resignActiveWindow(window)
            removeWindow(window)
            // Destroy GPU resources before the Xlib window and its input context.
            guard windows[window.id] == nil else {
                return
            }
            windowIDs[native.handle] = nil
            nativeWindows[window.id] = nil
            renderedSizes[window.id] = nil
            window.systemWindow = nil
            if unsafe RenderEngine.shared?.type != .saga {
                native.destroy()
            }
            unsafe XFlush(display.pointer)
        }

        override func resizeWindow(_ window: UIWindow, size: Size) {
            guard !synchronizingWindows.contains(window.id), let native = nativeWindows[window.id] else {
                return
            }
            native.size = size
        }

        override func setMinimumSize(_ size: Size, for window: UIWindow) {
            guard let native = nativeWindows[window.id] else {
                return
            }
            var hints = XSizeHints()
            hints.flags = Int(PMinSize)
            hints.min_width = Int32(max(size.width, 1))
            hints.min_height = Int32(max(size.height, 1))
            if !window.configuration.isResizable {
                hints.flags |= Int(PMaxSize)
                hints.min_width = Int32(max(window.frame.width, size.width, 1))
                hints.min_height = Int32(max(window.frame.height, size.height, 1))
                hints.max_width = hints.min_width
                hints.max_height = hints.min_height
            }
            unsafe XSetWMNormalHints(display.pointer, native.handle, &hints)
        }

        override func setWindowMode(_ window: UIWindow, mode: UIWindow.Mode) {
            guard let native = nativeWindows[window.id] else {
                return
            }
            let fullscreen = unsafe XInternAtom(display.pointer, "_NET_WM_STATE_FULLSCREEN", 0)
            let vertical = unsafe XInternAtom(display.pointer, "_NET_WM_STATE_MAXIMIZED_VERT", 0)
            let horizontal = unsafe XInternAtom(display.pointer, "_NET_WM_STATE_MAXIMIZED_HORZ", 0)
            window.isFullscreen = mode == .fullscreen
            var attributes = XWindowAttributes()
            unsafe XGetWindowAttributes(display.pointer, native.handle, &attributes)
            if attributes.map_state == IsUnmapped {
                let property = unsafe XInternAtom(display.pointer, "_NET_WM_STATE", 0)
                let states: [Atom]
                switch mode {
                case .windowed: states = []
                case .fullscreen: states = [fullscreen]
                case .fullScreenWindowed: states = [vertical, horizontal]
                }
                unsafe states.withUnsafeBufferPointer { buffer in
                    let data = unsafe buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) }
                    unsafe XChangeProperty(
                        display.pointer,
                        native.handle,
                        property,
                        Atom(XA_ATOM),
                        32,
                        PropModeReplace,
                        data,
                        Int32(buffer.count)
                    )
                }
                return
            }
            if mode == .fullscreen {
                requestWindowState(for: native.handle, adding: false, first: vertical, second: horizontal)
                requestWindowState(for: native.handle, adding: true, first: fullscreen)
            } else {
                requestWindowState(for: native.handle, adding: false, first: fullscreen)
                requestWindowState(for: native.handle, adding: mode == .fullScreenWindowed, first: vertical, second: horizontal)
            }
            unsafe XFlush(display.pointer)
        }

        override func currentWindowMode(for window: UIWindow) -> UIWindow.Mode {
            guard let native = nativeWindows[window.id] else {
                return super.currentWindowMode(for: window)
            }
            let state = unsafe XInternAtom(display.pointer, "_NET_WM_STATE", 0)
            var actualType: Atom = 0
            var format: Int32 = 0
            var count: CUnsignedLong = 0
            var bytesAfter: CUnsignedLong = 0
            var data: UnsafeMutablePointer<UInt8>?
            let result = unsafe XGetWindowProperty(
                display.pointer,
                native.handle,
                state,
                0,
                32,
                0,
                Atom(XA_ATOM),
                &actualType,
                &format,
                &count,
                &bytesAfter,
                &data
            )
            defer { if let data { unsafe XFree(data) } }
            guard result == 0, format == 32, actualType == Atom(XA_ATOM), let data else {
                return .windowed
            }
            let states = unsafe UnsafeBufferPointer(
                start: UnsafeRawPointer(data).assumingMemoryBound(to: Atom.self),
                count: Int(count)
            )
            let fullscreen = unsafe states.contains(XInternAtom(display.pointer, "_NET_WM_STATE_FULLSCREEN", 0))
            if fullscreen {
                return .fullscreen
            }
            let vertical = unsafe states.contains(XInternAtom(display.pointer, "_NET_WM_STATE_MAXIMIZED_VERT", 0))
            let horizontal = unsafe states.contains(XInternAtom(display.pointer, "_NET_WM_STATE_MAXIMIZED_HORZ", 0))
            return vertical && horizontal ? .fullScreenWindowed : .windowed
        }

        private func requestWindowState(for window: X11.Window, adding: Bool, first: Atom, second: Atom = 0) {
            var event = XEvent()
            event.xclient.type = ClientMessage
            event.xclient.window = window
            event.xclient.message_type = unsafe XInternAtom(display.pointer, "_NET_WM_STATE", 0)
            event.xclient.format = 32
            event.xclient.data.l.0 = adding ? 1 : 0
            event.xclient.data.l.1 = Int(first)
            event.xclient.data.l.2 = Int(second)
            event.xclient.data.l.3 = 1
            unsafe XSendEvent(display.pointer, XDefaultRootWindow(display.pointer), 0, SubstructureRedirectMask | SubstructureNotifyMask, &event)
        }

        func pollEvents() {
            // Bound each batch so a busy pointer or another X11 client cannot starve frame updates.
            for _ in 0..<1024 {
                guard unsafe XPending(display.pointer) > 0 else {
                    break
                }
                var event = XEvent()
                unsafe XNextEvent(display.pointer, &event)
                if event.type == MappingNotify {
                    unsafe XRefreshKeyboardMapping(&event.xmapping)
                    continue
                }
                if event.type == GenericEvent {
                    if mouseMode == .captured, let window = activeWindow, let delta = unsafe relativePointer.motion(from: &event.xcookie) {
                        input.relativeMotion(delta, for: window, inputRef: inputRef)
                    }
                    continue
                }
                guard unsafe XFilterEvent(&event, 0) == 0,
                    let id = windowIDs[event.xany.window], let window = windows[id], let native = nativeWindows[id]
                else {
                    continue
                }
                switch event.type {
                case ClientMessage:
                    if event.xclient.message_type == protocols, event.xclient.format == 32, event.xclient.data.l.0 == Int(deleteWindow) {
                        closeWindow(window)
                    }
                case ConfigureNotify:
                    let size = Size(width: Float(event.xconfigure.width), height: Float(event.xconfigure.height))
                    guard size.width > 0, size.height > 0, renderedSizes[id] != size else {
                        continue
                    }
                    synchronizingWindows.insert(id)
                    window.frame.size = size
                    synchronizingWindows.remove(id)
                    window.setNeedsLayout()
                    do {
                        unsafe try RenderEngine.shared.resizeWindow(id, newSize: size.toSizeInt(), scaleFactor: 1)
                        renderedSizes[id] = size
                    } catch {
                        Logger(label: "org.adaengine.linux").error("Cannot resize render window: \(error)")
                    }
                case FocusIn:
                    setActiveWindow(window)
                    if let context = native.inputContext { unsafe XSetICFocus(context) }
                case FocusOut:
                    if let context = native.inputContext { unsafe XUnsetICFocus(context) }
                    loseInputFocus(for: window)
                case MapNotify: window.canDraw = true
                case UnmapNotify:
                    window.canDraw = false
                    if activeWindow === window { loseInputFocus(for: window) }
                case MotionNotify where mouseMode == .captured && activeWindow === window:
                    break
                default: input.receive(&event, for: window, native: native, inputRef: inputRef)
                }
            }
        }

        override func setCursorShape(_ shape: Input.CursorShape) {
            guard cursorShape != shape || cursor == 0 else {
                return
            }
            cursorShape = shape
            if cursor != 0 { unsafe XFreeCursor(display.pointer, cursor) }
            cursor = unsafe XCreateFontCursor(display.pointer, LinuxInput.cursorFont(for: cursorShape))
            updateCursor()
        }
        override func getCursorShape() -> Input.CursorShape { cursorShape }
        override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
        override func setMouseMode(_ mode: Input.MouseMode) {
            guard mouseMode != mode else {
                return
            }
            switch mouseMode {
            case .captured: relativePointer.end()
            case .confined, .confinedHidden: unsafe XUngrabPointer(display.pointer, UInt(CurrentTime))
            case .visible, .hidden: break
            }
            mouseMode = .visible
            updateCursor()

            guard mode != .visible, let window = activeWindow, let native = nativeWindows[window.id] else {
                return
            }
            if mode == .captured {
                let cursor = transparentCursor(in: native.handle)
                guard cursor != 0, relativePointer.begin(in: native.handle, cursor: cursor) else {
                    return
                }
                mouseMode = .captured
                return
            }
            if mode == .confined || mode == .confinedHidden {
                guard unsafe XGrabPointer(
                    display.pointer,
                    native.handle,
                    1,
                    UInt32(ButtonPressMask | ButtonReleaseMask | PointerMotionMask),
                    GrabModeAsync,
                    GrabModeAsync,
                    native.handle,
                    0,
                    UInt(CurrentTime)
                ) == GrabSuccess else {
                    return
                }
            }
            mouseMode = mode
            if mode == .hidden || mode == .confinedHidden {
                let cursor = transparentCursor(in: native.handle)
                unsafe XDefineCursor(display.pointer, native.handle, cursor)
                unsafe XFlush(display.pointer)
            }
        }
        override func getMouseMode() -> Input.MouseMode { mouseMode }

        override func updateCursor() {
            guard mouseMode == .visible || mouseMode == .confined else {
                return
            }
            if cursor == 0 { cursor = unsafe XCreateFontCursor(display.pointer, LinuxInput.cursorFont(for: cursorShape)) }
            for native in nativeWindows.values { unsafe XDefineCursor(display.pointer, native.handle, cursor) }
            unsafe XFlush(display.pointer)
        }

        private func transparentCursor(in window: X11.Window) -> X11.Cursor {
            if invisibleCursor == 0 {
                var bits: CChar = 0
                let bitmap = unsafe XCreateBitmapFromData(display.pointer, window, &bits, 1, 1)
                guard bitmap != 0 else {
                    return 0
                }
                var color = XColor()
                var background = XColor()
                invisibleCursor = unsafe XCreatePixmapCursor(display.pointer, bitmap, bitmap, &color, &background, 0, 0)
                unsafe XFreePixmap(display.pointer, bitmap)
            }
            return invisibleCursor
        }

        private func loseInputFocus(for window: UIWindow) {
            input.releaseAll(for: window, inputRef: inputRef)
            resignActiveWindow(window)
            if activeWindow == nil { setMouseMode(.visible) }
        }
    }

    private enum LinuxWindowError: Error { case rendererUnavailable }
#endif
