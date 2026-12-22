#if os(Android)
#if canImport(Mado)
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaUI
import AdaUtils
import Mado

/// Android still owns the activity, Choreographer and platform services.
/// The Mado session owns the logical native window and Android input queue.
@MainActor
final class AndroidMadoHost: ApplicationHandler {
    static var current: AndroidMadoHost?
    private var session: AndroidActivitySession?
    private let events = MadoInput()
    private(set) var window: Mado.Window?

    static func attach(to activity: UnsafeMutableRawPointer) -> Bool {
        current?.finish()
        let host = AndroidMadoHost()
        do {
            host.session = unsafe try AndroidActivityHost.attach(host, activity: activity)
            current = host
            return true
        } catch {
            AndroidRuntime.log("Mado activity attachment failed: \(error)")
            return false
        }
    }

    func finish() {
        session?.finish()
        session = nil
        window = nil
        if Self.current === self { Self.current = nil }
    }

    func setSurface(_ address: UnsafeMutableRawPointer?) {
        unsafe session?.setSurface(address)
    }

    func setInputQueue(_ address: UnsafeMutableRawPointer?) {
        unsafe session?.setInputQueue(address)
    }

    func setResumed(_ resumed: Bool) { session?.setResumed(resumed) }
    func setFocused(_ focused: Bool) { session?.setFocused(focused) }
    func updateGeometry() { session?.surfaceGeometryChanged() }

    func canCreateSurfaces(_ eventLoop: ActiveEventLoop) {
        guard window == nil else {
            return
        }
        do {
            window = try eventLoop.createWindow(WindowAttributes(title: "AdaEngine", isFullscreen: true))
        } catch {
            AndroidRuntime.log("Cannot create the Mado activity window: \(error)")
        }
    }

    func destroySurfaces(_ eventLoop: ActiveEventLoop) {
        cancelInput()
    }

    func suspended(_ eventLoop: ActiveEventLoop) {
        cancelInput()
    }

    private func cancelInput() {
        guard let app = Application.shared as? AndroidApplication,
              let window = app.windowManager.windows.values.first?.value else { return }
        events.cancel(window: window.id, input: app.windowManager.inputRef)
    }

    func windowEvent(_ eventLoop: ActiveEventLoop, windowID: Mado.WindowID, event: Mado.WindowEvent) {
        guard windowID == window?.id else {
            return
        }
        if case .closeRequested = event {
            AndroidRuntime.requestBack()
            return
        }
        guard let app = Application.shared as? AndroidApplication,
              let window = app.windowManager.windows.values.first?.value else { return }
        switch event {
        case .focused(true):
            app.windowManager.setActiveWindow(window)
        case .focused(false):
            events.cancel(window: window.id, input: app.windowManager.inputRef)
            app.windowManager.resignActiveWindow(window)
        default:
            events.receive(event, window: window.id, scale: Float(self.window?.scaleFactor ?? 1), captured: false, input: app.windowManager.inputRef)
        }
    }
}
#endif

@_cdecl("ada_android_mado_attach")
func madoAndroidAttach(_ address: UnsafeMutableRawPointer?) -> Bool {
    #if canImport(Mado)
    let activity = unsafe UInt(bitPattern: address)
    return unsafe MainActor.assumeIsolated {
        guard let pointer = unsafe UnsafeMutableRawPointer(bitPattern: activity) else {
            return false
        }
        return unsafe AndroidMadoHost.attach(to: pointer)
    }
    #else
    return false
    #endif
}

@_cdecl("ada_android_mado_surface")
func madoAndroidSurface(_ address: UnsafeMutableRawPointer?) {
    #if canImport(Mado)
    let surface = unsafe UInt(bitPattern: address)
    unsafe MainActor.assumeIsolated {
        unsafe AndroidMadoHost.current?.setSurface(UnsafeMutableRawPointer(bitPattern: surface))
    }
    #endif
}

@_cdecl("ada_android_mado_input_queue")
func madoAndroidInputQueue(_ address: UnsafeMutableRawPointer?) {
    #if canImport(Mado)
    let queue = unsafe UInt(bitPattern: address)
    unsafe MainActor.assumeIsolated {
        unsafe AndroidMadoHost.current?.setInputQueue(UnsafeMutableRawPointer(bitPattern: queue))
    }
    #endif
}

@_cdecl("ada_android_mado_state")
func madoAndroidState(_ resumed: Bool) {
    #if canImport(Mado)
    MainActor.assumeIsolated { AndroidMadoHost.current?.setResumed(resumed) }
    #endif
}

@_cdecl("ada_android_mado_focus")
func madoAndroidFocus(_ focused: Bool) {
    #if canImport(Mado)
    MainActor.assumeIsolated { AndroidMadoHost.current?.setFocused(focused) }
    #endif
}

@_cdecl("ada_android_mado_geometry")
func madoAndroidGeometry() {
    #if canImport(Mado)
    MainActor.assumeIsolated { AndroidMadoHost.current?.updateGeometry() }
    #endif
}

@_cdecl("ada_android_mado_finish")
func madoAndroidFinish() {
    #if canImport(Mado)
    MainActor.assumeIsolated { AndroidMadoHost.current?.finish() }
    #endif
}
#endif
