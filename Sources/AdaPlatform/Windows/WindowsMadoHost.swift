#if os(Windows)
import CWindowsFileDrop
import Mado
import Math
import Synchronization
import WinSDK

struct WindowsMadoHandle: Sendable {
    let id: Mado.WindowID
    let address: UInt
    let surfaceSize: PhysicalSize
    let scaleFactor: Float
}

extension MadoDesktopContext {
    func makeWindowsWindow(_ attributes: WindowAttributes, titleBarHeight: Float?) throws -> WindowsMadoHandle {
        let window = try makeWindow(attributes: attributes)
        guard case .win32(let address) = window.nativeHandle else {
            window.destroy()
            throw MadoError.operationUnavailable("Win32 window handle")
        }
        let handle = unsafe address.assumingMemoryBound(to: HWND__.self)
        let subclass = WindowsMadoSubclass(id: window.id, sink: eventSink, hasCustomTitleBar: titleBarHeight != nil)
        let reference = Unmanaged.passRetained(subclass)
        let context = unsafe DWORD_PTR(UInt(bitPattern: reference.toOpaque()))
        guard unsafe SetWindowSubclass(handle, windowsMadoWindowProcedure, 1, context) else {
            let code = GetLastError()
            reference.release()
            window.destroy()
            throw MadoError.systemCall("SetWindowSubclass", code: code)
        }
        windowBridges[window.id] = subclass
        if let titleBarHeight {
            windowsTitleBars.withLock {
                $0[UInt(bitPattern: handle)] = WindowsTitleBarLayout(height: titleBarHeight)
            }
            unsafe SetWindowPos(handle, nil, 0, 0, 0, 0, UINT(SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED | SWP_NOACTIVATE))
            unsafe resizeWindowsMadoClientArea(window, hwnd: handle, size: attributes.surfaceSize)
        }
        try? window.setIcon(resource: .id(101))
        return WindowsMadoHandle(
            id: window.id,
            address: UInt(bitPattern: handle),
            surfaceSize: window.surfaceSize,
            scaleFactor: Float(window.scaleFactor)
        )
    }
}

func resizeWindowsMadoClientArea(_ window: WindowsThreadWindow, hwnd: HWND, size: SurfaceSize) {
    guard windowsTitleBars.withLock({ $0[UInt(bitPattern: hwnd)] != nil }) else {
        window.requestSurfaceSize(size)
        return
    }
    let physical = size.physical(at: window.scaleFactor)
    var rect = RECT(left: 0, top: 0, right: LONG(clamping: physical.width), bottom: LONG(clamping: physical.height))
    let style = DWORD(bitPattern: unsafe GetWindowLongW(hwnd, GWL_STYLE))
    let exStyle = DWORD(bitPattern: unsafe GetWindowLongW(hwnd, GWL_EXSTYLE))
    unsafe adjustWindowsClientRect(&rect, style: style, extendedStyle: exStyle, dpi: GetDpiForWindow(hwnd), customTitleBar: true)
    unsafe SetWindowPos(hwnd, nil, 0, 0, rect.right - rect.left, rect.bottom - rect.top, UINT(SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE))
}

final class WindowsMadoSubclass {
    let id: Mado.WindowID
    let sink: AsyncStream<MadoDesktopEvent>.Continuation
    let hasCustomTitleBar: Bool
    var isResizing = false
    private(set) var publishedLiveGeometry = false
    var nonClientPointer: PhysicalPosition?

    init(id: Mado.WindowID, sink: AsyncStream<MadoDesktopEvent>.Continuation, hasCustomTitleBar: Bool) {
        self.id = id
        self.sink = sink
        self.hasCustomTitleBar = hasCustomTitleBar
    }

    func publishGeometry(_ hwnd: HWND) {
        var rect = RECT()
        guard unsafe GetClientRect(hwnd, &rect) else {
            return
        }
        let dpi = unsafe GetDpiForWindow(hwnd)
        guard dpi > 0 else {
            return
        }
        let size = PhysicalSize(width: UInt32(clamping: rect.right), height: UInt32(clamping: rect.bottom))
        publishedLiveGeometry = true
        sink.yield(.liveWindowsGeometry(id, size, Float(dpi) / 96))
    }

    func rememberNonClientPointer(_ hwnd: HWND, packedPosition: LPARAM) {
        var client = POINT(x: LONG(Int16(truncatingIfNeeded: packedPosition)), y: LONG(Int16(truncatingIfNeeded: packedPosition >> 16)))
        guard unsafe ScreenToClient(hwnd, &client) else {
            return
        }
        nonClientPointer = PhysicalPosition(x: client.x, y: client.y)
    }

    func finishBatch(for window: WindowsThreadWindow?) {
        if publishedLiveGeometry, let window {
            sink.yield(.liveWindowsGeometry(id, window.surfaceSize, Float(window.scaleFactor)))
        }
        publishedLiveGeometry = false
        if let nonClientPointer {
            self.nonClientPointer = nil
            sink.yield(.window(id, .pointerMoved(nonClientPointer)))
        }
    }
}

/// Ada Studio supplies its own caption hit regions and OLE drop destination.
/// All ordinary window messages continue to Mado's original procedure.
nonisolated private func windowsMadoWindowProcedure(
    _ hwnd: HWND?,
    _ message: UINT,
    _ wParam: WPARAM,
    _ lParam: LPARAM,
    _ subclass: UINT_PTR,
    _ data: DWORD_PTR
) -> LRESULT {
    guard let hwnd = unsafe hwnd, let address = unsafe UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: data)) else {
        return 0
    }
    let reference = unsafe Unmanaged<WindowsMadoSubclass>.fromOpaque(address)
    if message == UINT(WM_NCDESTROY) {
        unsafe adaWindowsRevokeFileDrop(UnsafeMutableRawPointer(hwnd))
        _ = windowsTitleBars.withLock { $0.removeValue(forKey: UInt(bitPattern: hwnd)) }
        unsafe RemoveWindowSubclass(hwnd, windowsMadoWindowProcedure, subclass)
        reference.release()
        return unsafe DefSubclassProc(hwnd, message, wParam, lParam)
    } else if let result = unsafe windowsTitleBarMessage(hwnd: hwnd, message: message, wParam: wParam, lParam: lParam) {
        return result
    }
    let state = reference.takeUnretainedValue()
    // During the modal move/resize loop, Mado cannot flush its enclosing batch
    // until DispatchMessage returns. Forward geometry updates as they happen.
    if message == UINT(WM_ENTERSIZEMOVE) { state.isResizing = true }
    if message == UINT(WM_MOUSEMOVE) || message == UINT(WM_NCMOUSELEAVE) { state.nonClientPointer = nil }
    if message == UINT(WM_NCMOUSEMOVE) || message == UINT(WM_NCMOUSELEAVE) {
        if state.hasCustomTitleBar && message == UINT(WM_NCMOUSEMOVE) {
            unsafe state.rememberNonClientPointer(hwnd, packedPosition: lParam)
        }
        var result: LRESULT = 0
        if unsafe DwmDefWindowProc(hwnd, message, wParam, lParam, &result) {
            return result
        }
    }
    let result = unsafe DefSubclassProc(hwnd, message, wParam, lParam)
    if state.isResizing && (message == UINT(WM_SIZE) || message == UINT(WM_DPICHANGED) || message == UINT(WM_EXITSIZEMOVE)) {
        unsafe state.publishGeometry(hwnd)
    }
    if message == UINT(WM_EXITSIZEMOVE) { state.isResizing = false }
    return result
}
#endif
