#if os(Windows)
    import AdaRender
    @_spi(Internal) import AdaUI
    import Foundation
    import Mado
    import Math
    import Synchronization
    import WinSDK

    nonisolated(unsafe) private var enumeratedWindowsScreens: [Screen] = []
    nonisolated(unsafe) private let collectWindowsMonitor: MONITORENUMPROC = { hMonitor, _, _, _ in
        guard let hMonitor = unsafe hMonitor else {
            return WindowsBool(true)
        }
        if let screen = unsafe WindowsScreenManager.shared?.makeScreen(from: hMonitor) {
            unsafe enumeratedWindowsScreens.append(screen)
        }
        return WindowsBool(true)
    }

    enum WindowsUTF16TextInputDecoder {
        struct State {
            var pendingHighSurrogate: UInt16?
        }

        static func decode(codeUnit: UInt16, state: inout State) -> UnicodeScalar? {
            if (0xD800...0xDBFF).contains(codeUnit) {
                state.pendingHighSurrogate = codeUnit
                return nil
            }

            if (0xDC00...0xDFFF).contains(codeUnit) {
                guard let highSurrogate = state.pendingHighSurrogate else {
                    return nil
                }

                state.pendingHighSurrogate = nil
                let high = UInt32(highSurrogate - 0xD800)
                let low = UInt32(codeUnit - 0xDC00)
                let scalarValue = 0x10000 + (high << 10) + low
                return UnicodeScalar(scalarValue)
            }

            state.pendingHighSurrogate = nil
            return UnicodeScalar(UInt32(codeUnit))
        }
    }

    func getWindowScaleFactor(_ hwnd: HWND) -> Float {
        let dpi = unsafe GetDpiForWindow(hwnd)
        guard dpi > 0 else {
            return 1
        }
        return max(Float(dpi) / 96.0, 1)
    }

    /// Runs modal Windows controls on the owning HWND thread while Swift's
    /// main actor remains available for rendering, network work and callbacks.
    @_spi(Internal)
    @MainActor
    public enum WindowsNativeDialogs {
        public static func minimizeActiveWindow() -> Bool {
            (UIWindowManager.shared as? WindowsWindowManager)?.minimizeActiveWindow() ?? false
        }

        public static func present<Result: Sendable>(
            _ operation: @escaping @Sendable (HWND?) -> Result
        ) async -> Result {
            guard let manager = UIWindowManager.shared as? WindowsWindowManager else {
                return operation(nil)
            }
            return await manager.presentNativeDialog(operation)
        }
    }

    // MARK: - WindowsSystemWindow
    @safe
    final class WindowsSystemWindow: SystemWindow {
        let hwnd: HWND
        let surface: WindowsSurface
        let madoID: Mado.WindowID
        private let eventLoop: MadoDesktopEventLoop
        var physicalSize: Mado.PhysicalSize
        var scaleFactor: Float
        var address: UInt { unsafe UInt(bitPattern: hwnd) }
        var fileDropDestination: WindowsNativeFileDrop?

        init(hwnd: HWND, surface: WindowsSurface, handle: WindowsMadoHandle, eventLoop: MadoDesktopEventLoop) {
            unsafe self.hwnd = unsafe hwnd
            self.surface = surface
            self.madoID = handle.id
            self.eventLoop = eventLoop
            self.physicalSize = handle.surfaceSize
            self.scaleFactor = handle.scaleFactor
        }

        var isMaximized: Bool { unsafe IsZoomed(hwnd) }

        func updateTitleBarInputRegions(_ regions: [Rect], maximizeButton: Rect?) {
            windowsTitleBars.withLock {
                $0[UInt(bitPattern: hwnd)]?.inputRegions = regions
                $0[UInt(bitPattern: hwnd)]?.maximizeButton = maximizeButton
            }
        }

        func performCaptionAction(_ action: WindowCaptionAction) {
            let command: Int32
            switch action {
            case .minimize: command = Int32(SC_MINIMIZE)
            case .toggleMaximize: command = unsafe IsZoomed(hwnd) ? Int32(SC_RESTORE) : Int32(SC_MAXIMIZE)
            case .close: command = Int32(SC_CLOSE)
            }
            unsafe PostMessageW(hwnd, UINT(WM_SYSCOMMAND), WPARAM(command), 0)
        }

        var title: String {
            get {
                var buffer = [WCHAR](repeating: 0, count: 256)
                unsafe GetWindowTextW(hwnd, &buffer, 256)
                return String(decoding: buffer.prefix { $0 != 0 }, as: UTF16.self)
            }
            set {
                let id = madoID
                eventLoop.submit { $0.windows[id]?.setTitle(newValue) }
            }
        }

        var size: Size {
            get {
                return Size(
                    width: Float(physicalSize.width) / scaleFactor,
                    height: Float(physicalSize.height) / scaleFactor
                )
            }
            set {
                let address = self.address
                let id = madoID
                let request = Mado.LogicalSize(width: Double(newValue.width), height: Double(newValue.height))
                eventLoop.submit { context in
                    guard let native = context.windows[id], let hwnd = unsafe HWND(bitPattern: address) else {
                        return
                    }
                    unsafe resizeWindowsMadoClientArea(native, hwnd: hwnd, size: .logical(request))
                }
            }
        }

        var position: Point {
            get {
                var rect = RECT()
                unsafe GetWindowRect(hwnd, &rect)
                let scale = getWindowScaleFactor(hwnd)
                return Point(x: Float(rect.left) / scale, y: Float(rect.top) / scale)
            }
            set {
                let scale = getWindowScaleFactor(hwnd)
                unsafe SetWindowPos(hwnd, nil, LONG((newValue.x * scale).rounded()), LONG((newValue.y * scale).rounded()), 0, 0, UINT(SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE))
            }
        }

        var contentPosition: Point {
            var origin = POINT(x: 0, y: 0)
            unsafe ClientToScreen(hwnd, &origin)
            let scale = getWindowScaleFactor(hwnd)
            return Point(x: Float(origin.x) / scale, y: Float(origin.y) / scale)
        }
    }

    // MARK: - WindowsScreenManager

    final class WindowsScreenManager: ScreenManager {
        // Screen stores a weak native identity. Keep monitor wrappers alive so
        // DPI and bounds do not disappear immediately after discovery.
        private let nativeScreens = Mutex<[UInt: WindowsSystemScreen]>([:])
        func getMainScreen() -> Screen? {
            guard let hMonitor = unsafe MonitorFromWindow(nil, UInt32(MONITOR_DEFAULTTOPRIMARY)) else {
                return nil
            }
            return unsafe makeScreen(from: hMonitor)
        }

        func getScreens() -> [Screen] {
            // EnumDisplayMonitors invokes the callback synchronously. Keeping the
            // temporary storage outside the C callback avoids passing a Swift
            // reference through LPARAM, which crashes Swift 6.2.3's Windows
            // SendNonSendable compiler pass.
            unsafe enumeratedWindowsScreens.removeAll(keepingCapacity: true)

            unsafe EnumDisplayMonitors(
                nil,
                nil,
                collectWindowsMonitor,
                0
            )

            return unsafe enumeratedWindowsScreens
        }

        func getScreenScale(for screen: Screen) -> Float {
            guard let windowsScreen = screen.systemScreen as? WindowsSystemScreen else {
                return 1.0
            }
            let hMonitor = unsafe windowsScreen.hMonitor

            var info = MONITORINFO()
            info.cbSize = DWORD(MemoryLayout<MONITORINFO>.size)

            if unsafe GetMonitorInfoW(hMonitor, &info) {
                // Get DPI for the monitor
                var dpiX: UINT = 0
                var dpiY: UINT = 0
                let result = unsafe GetDpiForMonitor(hMonitor, MDT_EFFECTIVE_DPI, &dpiX, &dpiY)
                guard result >= 0, dpiX > 0 else {
                    return 1.0
                }
                return Float(dpiX) / 96.0  // 96 DPI is standard
            }

            return 1.0
        }

        func getSize(for screen: Screen) -> Size {
            guard let windowsScreen = screen.systemScreen as? WindowsSystemScreen else {
                return .zero
            }
            let hMonitor = unsafe windowsScreen.hMonitor

            var info = MONITORINFO()
            info.cbSize = DWORD(MemoryLayout<MONITORINFO>.size)

            if unsafe GetMonitorInfoW(hMonitor, &info) {
                let width = Float(info.rcMonitor.right - info.rcMonitor.left)
                let height = Float(info.rcMonitor.bottom - info.rcMonitor.top)
                let scale = getScreenScale(for: screen)
                return Size(width: width / scale, height: height / scale)
            }

            return .zero
        }

        func getBrightness(for _: Screen) -> Float {
            // Windows brightness API is complex, return default for now
            return 1.0
        }

        func makeScreen(from systemScreen: SystemScreen) -> Screen {
            return Screen(systemScreen: systemScreen, screenManager: self)
        }

        func makeScreen(from hMonitor: HMONITOR) -> Screen? {
            let key = UInt(bitPattern: hMonitor)
            let systemScreen = nativeScreens.withLock { screens in
                if let existing = screens[key] {
                    return existing
                }
                let screen = WindowsSystemScreen(hMonitor: hMonitor)
                screens[key] = screen
                return screen
            }
            return makeScreen(from: systemScreen)
        }

        nonisolated(unsafe) static var shared: WindowsScreenManager?
    }

    /// Wrapper class for HMONITOR to conform to SystemScreen protocol
    @safe
    // Immutable identity; monitor queries are synchronized by Windows itself.
    final class WindowsSystemScreen: SystemScreen, @unchecked Sendable {
        let hMonitor: HMONITOR

        @safe init(hMonitor: HMONITOR) {
            unsafe self.hMonitor = hMonitor
        }
    }

    extension String {
        var wide: [WCHAR] {
            return Array(self.utf16) + [0]
        }
    }

#endif
