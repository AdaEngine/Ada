#if os(Linux)
import AdaRender
import AdaUI
import Mado
import Math
import Synchronization

enum LinuxMadoHandle: Sendable {
    case x11(display: UInt, window: UInt)
    case wayland(display: UInt, surface: UInt)

    var isWayland: Bool {
        if case .wayland = self {
            return true
        }
        return false
    }
}

struct LinuxMadoWindowInfo: Sendable {
    let id: Mado.WindowID
    let handle: LinuxMadoHandle
    let metrics: LinuxMadoWindowMetrics

    init(_ window: LinuxThreadWindow) throws {
        id = window.id
        switch window.nativeHandle {
        case let .x11(display, window):
            handle = .x11(display: UInt(bitPattern: display), window: window)
        case let .wayland(display, surface):
            handle = .wayland(display: UInt(bitPattern: display), surface: UInt(bitPattern: surface))
        default:
            window.destroy()
            throw MadoError.operationUnavailable("Linux presentation surface")
        }
        metrics = LinuxMadoWindowMetrics(window)
    }
}

struct LinuxMadoWindowMetrics: Sendable {
    let position: PhysicalPosition
    let contentOffset: PhysicalPosition
    let size: PhysicalSize
    let scale: Float
    let isMaximized: Bool
    let monitor: Monitor?

    init(_ native: LinuxThreadWindow) {
        position = native.outerPosition
        contentOffset = native.surfacePosition
        size = native.surfaceSize
        scale = Float(native.scaleFactor)
        isMaximized = native.isMaximized
        monitor = native.currentMonitor
    }
}

/// Carries a Wayland frame permission from the compositor's redraw event to
/// the render worker. The worker consumes it immediately before presenting.
final class WaylandFramePermission: Sendable {
    private struct State {
        var ready = false
        var requested = false
    }

    private let state = Mutex(State())

    var isReady: Bool { state.withLock { $0.ready } }

    func setReady(_ value: Bool) {
        state.withLock {
            $0.ready = value
            $0.requested = false
        }
    }

    func consume() -> Bool {
        state.withLock { state in
            defer { state.ready = false }
            return state.ready
        }
    }

    func beginRequest() -> Bool {
        state.withLock {
            guard !$0.ready && !$0.requested else {
                return false
            }
            $0.requested = true
            return true
        }
    }
}

@MainActor
final class LinuxMadoWindow: SystemWindow {
    let id: Mado.WindowID
    let handle: LinuxMadoHandle
    let eventLoop: MadoDesktopEventLoop
    let waylandPermission: WaylandFramePermission?
    var metrics: LinuxMadoWindowMetrics
    var isShown = false
    var isOccluded = false

    init(_ snapshot: LinuxMadoWindowInfo, title: String, eventLoop: MadoDesktopEventLoop) {
        self.id = snapshot.id
        self.handle = snapshot.handle
        self.metrics = snapshot.metrics
        self.title = title
        self.eventLoop = eventLoop
        self.waylandPermission = snapshot.handle.isWayland ? WaylandFramePermission() : nil
    }

    var title: String {
        didSet {
            let id = self.id
            let title = self.title
            eventLoop.submit { $0.windows[id]?.setTitle(title) }
        }
    }

    var scale: Float { max(metrics.scale, 0.1) }
    var isMaximized: Bool { metrics.isMaximized }

    var position: Point {
        get { Point(x: Float(metrics.position.x) / scale, y: Float(metrics.position.y) / scale) }
        set {
            let id = self.id
            let position = PhysicalPosition(x: Int32(newValue.x * scale), y: Int32(newValue.y * scale))
            eventLoop.submit { $0.windows[id]?.setOuterPosition(position) }
        }
    }

    var contentPosition: Point {
        position + Point(x: Float(metrics.contentOffset.x) / scale, y: Float(metrics.contentOffset.y) / scale)
    }

    var size: Size {
        get { Size(width: Float(metrics.size.width) / scale, height: Float(metrics.size.height) / scale) }
        set {
            let id = self.id
            let size = newValue.madoLogicalSize
            eventLoop.submit { $0.windows[id]?.requestSurfaceSize(.logical(size)) }
        }
    }

    func performCaptionAction(_ action: WindowCaptionAction) {
        let id = self.id
        eventLoop.submit { context in
            guard let window = context.windows[id] else {
                return
            }
            switch action {
            case .minimize: window.setMinimized(true)
            case .toggleMaximize: window.setMaximized(!window.isMaximized)
            case .close: window.requestClose()
            }
        }
    }

    func renderSurface(onAttachmentFailure: @escaping @MainActor @Sendable (any Error) -> Void) throws -> any RenderSurface {
        switch handle {
        case let .x11(display, window):
            guard let pointer = unsafe UnsafeMutableRawPointer(bitPattern: display) else {
                throw MadoError.operationUnavailable("Xlib display")
            }
            return unsafe LinuxMadoXlibSurface(xlibDisplay: pointer, window: window, scaleFactor: scale, lifetime: eventLoop)
        case let .wayland(display, surface):
            guard let waylandPermission else { throw MadoError.operationUnavailable("Wayland frame permission") }
            return LinuxMadoWaylandSurface(
                display: display,
                surface: surface,
                scaleFactor: scale,
                canAcquireDrawable: { waylandPermission.isReady },
                preparePresentation: { [id, eventLoop] in
                    guard waylandPermission.consume() else {
                        return false
                    }
                    return (try? eventLoop.call { context in
                        guard let native = context.windows[id], native.isVisible else {
                            return false
                        }
                        native.prePresentNotify()
                        return true
                    }) == true
                },
                cancelPresentation: { [id, eventLoop] in
                    eventLoop.submit { $0.windows[id]?.cancelPresentNotify() }
                },
                attachmentFailed: onAttachmentFailure,
                lifetime: eventLoop
            )
        }
    }
}

private struct LinuxMadoXlibSurface: LinuxXlibRenderSurface {
    let xlibDisplay: UnsafeMutableRawPointer
    let window: UInt
    let scaleFactor: Float
    let lifetime: MadoDesktopEventLoop

    var xlibWindow: UInt64 { UInt64(window) }
    var xlibWindowLifetime: any Sendable { lifetime }
    var prefferedPixelFormat: PixelFormat { .bgra8 }
}

private struct LinuxMadoWaylandSurface: LinuxWaylandRenderSurface {
    let display: UInt
    let surface: UInt
    let scaleFactor: Float
    let canAcquireDrawable: @Sendable () -> Bool
    let preparePresentation: @Sendable () -> Bool
    let cancelPresentation: @Sendable () -> Void
    let attachmentFailed: @MainActor @Sendable (any Error) -> Void
    let lifetime: MadoDesktopEventLoop

    var prefferedPixelFormat: PixelFormat { .bgra8 }
    var nativeLifetime: any Sendable { lifetime }
}

extension Size {
    var madoLogicalSize: LogicalSize { LogicalSize(width: Double(width), height: Double(height)) }
}
#endif
