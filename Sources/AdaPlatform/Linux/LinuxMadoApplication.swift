#if os(Linux)
import AdaApp
import AdaECS
@_spi(Internal) import AdaInput
import AdaRender
@_spi(Internal) import AdaUI
import Foundation
import Logging
import Mado

@MainActor
final class LinuxMadoApplication: Application {
    private let manager: LinuxMadoWindowManager
    private var running = false

    override init(argc: Int32, argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws {
        manager = try LinuxMadoWindowManager(eventLoop: Self.openDisplay())
        unsafe try super.init(argc: argc, argv: argv)
        windowManager = manager
        UIWindowManager.setShared(manager)
        Screen.screenManager = manager.screens
    }

    override func run(_ appWorlds: AppWorlds) async throws {
        manager.inputRef = appWorlds.main.getRefResource(Input.self)
        running = true
        let wake = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        var frames = wake.stream.makeAsyncIterator()
        var receivedWindowEvent = false
        let events = Task { @MainActor in
            for await event in manager.eventLoop.events {
                guard manager.handle(event) else {
                    continue
                }
                switch event {
                case .deadline: break
                default: receivedWindowEvent = true
                }
                wake.continuation.yield(())
            }
            running = false
            wake.continuation.finish()
        }
        defer {
            manager.requestExit()
            events.cancel()
        }
        while running {
            try Task.checkCancellation()
            receivedWindowEvent = false
            let start = ContinuousClock.now
            try await appWorlds.update()
            if let renderer = unsafe RenderEngine.shared {
                manager.retrySkippedPresentations(using: renderer)
            }
            manager.requestWaylandRedraws()
            let seconds = appWorlds.getResource(ApplicationFramePacing.self)?.minimumFrameDuration ?? (1 / 60)
            let deadline = start + .seconds(seconds)
            if deadline > .now {
                manager.eventLoop.submit { $0.loop.controlFlow = .waitUntil(deadline) }
                while running && !receivedWindowEvent && deadline > .now {
                    guard await frames.next(isolation: MainActor.shared) != nil else { break }
                }
            } else {
                await Task.yield()
            }
        }
    }

    override func terminate() { manager.requestExit() }

    override func openURL(_ url: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xdg-open")
        process.arguments = [url.absoluteString]
        do {
            try process.run()
            return true
        } catch {
            Logger(label: "org.adaengine.linux").error("Cannot open URL: \(error)")
            return false
        }
    }

    override func showAlert(_ alert: Alert) {
        Logger(label: "org.adaengine.linux").error("\(alert.title): \(alert.message ?? "")")
    }

    private static func openDisplay() throws -> MadoDesktopEventLoop {
        let environment = ProcessInfo.processInfo.environment
        let selection = environment["ADAENGINE_LINUX_WINDOW_BACKEND"]?.lowercased() ?? "auto"
        switch selection {
        case "x11":
            return try MadoDesktopEventLoop(backend: .x11)
        case "wayland":
            return try openWayland()
        case "auto":
            if environment["WAYLAND_DISPLAY"] != nil || environment["WAYLAND_SOCKET"] != nil {
                do {
                    return try openWayland()
                } catch {
                    guard !(environment["DISPLAY"] ?? "").isEmpty else { throw error }
                    Logger(label: "org.adaengine.linux").warning("Wayland unavailable, trying X11: \(error)")
                }
            }
            return try MadoDesktopEventLoop(backend: .x11)
        default:
            throw MadoError.operationUnavailable("Invalid ADAENGINE_LINUX_WINDOW_BACKEND value \(selection)")
        }
    }

    private static func openWayland() throws -> MadoDesktopEventLoop {
        let loop = try MadoDesktopEventLoop(backend: .wayland)
        do {
            try RenderEngine.setupRenderEngine()
            let probe = try loop.call { context in
                try LinuxMadoWindowInfo(context.makeWindow(attributes: WindowAttributes(isVisible: false)))
            }
            defer { loop.submit { $0.windows[probe.id]?.destroy() } }
            guard case let .wayland(display, surface) = probe.handle else {
                throw MadoError.operationUnavailable("Wayland surface required")
            }
            unsafe try RenderEngine.shared.validateWaylandPresentation(display: display, surface: surface)
            return loop
        } catch {
            loop.stop()
            throw error
        }
    }
}
#endif
