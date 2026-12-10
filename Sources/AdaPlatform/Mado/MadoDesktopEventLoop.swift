#if (os(Windows) || os(Linux)) && canImport(Mado)
import Dispatch
import Foundation
import Mado
import Synchronization

#if os(Windows)
typealias MadoNativeEventLoop = WindowsThreadActiveEventLoop
typealias MadoNativeWindow = WindowsThreadWindow
typealias MadoNativeApplicationHandler = WindowsThreadApplicationHandler
#else
typealias MadoNativeEventLoop = LinuxThreadActiveEventLoop
typealias MadoNativeWindow = LinuxThreadWindow
typealias MadoNativeApplicationHandler = LinuxThreadApplicationHandler
#endif

enum MadoDesktopEvent: Sendable {
    case window(WindowID, WindowEvent)
    case device(DeviceEvent)
    case deadline
    #if os(Windows)
    case liveWindowsGeometry(WindowID, PhysicalSize, Float)
    #endif
}

/// Runs native work on the thread that owns the display connection. Ada continues
/// to run the application update and handle value events on the main actor.
final class MadoDesktopEventLoop: Sendable {
    private typealias Command = @Sendable (Result<MadoDesktopContext, any Error>) -> Void

    private enum Status {
        case starting
        case running(EventLoopProxy)
        case stopped(any Error)
    }

    private struct Queue {
        var status = Status.starting
        var commands: [Command] = []
    }

    private let queue = Mutex(Queue())
    private let ready = DispatchSemaphore(value: 0)
    private let eventSink: AsyncStream<MadoDesktopEvent>.Continuation

    let events: AsyncStream<MadoDesktopEvent>

    #if os(Linux)
    init(backend: LinuxBackend) throws {
        (events, eventSink) = AsyncStream.makeStream()
        try startThread {
            let loop = try LinuxThreadEventLoop(linuxBackend: backend)
            try loop.runApp($0)
        }
    }
    #else
    init() throws {
        (events, eventSink) = AsyncStream.makeStream()
        try startThread {
            let loop = try WindowsThreadEventLoop()
            try loop.runApp($0)
        }
    }
    #endif

    private func startThread(_ run: @escaping @Sendable (MadoDesktopHandler) throws -> Void) throws {
        Thread.detachNewThread {
            let handler = MadoDesktopHandler(
                ready: { self.begin($0) },
                commands: { self.drainCommands(in: $0) },
                eventSink: self.eventSink
            )
            do {
                try run(handler)
                self.finish(MadoError.eventLoopInactive)
            } catch {
                self.finish(error)
            }
        }
        ready.wait()
        if case .stopped(let error) = queue.withLock({ $0.status }) { throw error }
    }

    private func begin(_ proxy: EventLoopProxy) {
        queue.withLock { $0.status = .running(proxy) }
        ready.signal()
    }

    private func finish(_ error: any Error) {
        let pending = queue.withLock { state in
            if case .starting = state.status { ready.signal() }
            state.status = .stopped(error)
            let pending = state.commands
            state.commands.removeAll()
            return pending
        }
        for command in pending { command(.failure(error)) }
        eventSink.finish()
    }

    private func drainCommands(in context: MadoDesktopContext) {
        let commands = queue.withLock { state in
            let pending = state.commands
            state.commands.removeAll()
            return pending
        }
        for command in commands {
            if context.loop.isExiting {
                command(.failure(MadoError.eventLoopInactive))
            } else {
                command(.success(context))
            }
        }
    }

    private func enqueue(_ command: @escaping Command) {
        let state = queue.withLock { state in
            if case .running = state.status {
                state.commands.append(command)
            }
            return state.status
        }
        switch state {
        case .running(let proxy): proxy.wakeUp()
        case .stopped(let error): command(.failure(error))
        case .starting: command(.failure(MadoError.eventLoopInactive))
        }
    }

    /// Bridges Ada's synchronous window configuration API to the native thread.
    /// The operation must return without calling back into the main actor.
    func call<Value: Sendable>(_ operation: @escaping @Sendable (MadoDesktopContext) throws -> Value) throws -> Value {
        let completed = DispatchSemaphore(value: 0)
        let result = Mutex<Result<Value, any Error>?>(nil)
        enqueue { context in
            let value = Result { try operation(context.get()) }
            result.withLock { $0 = value }
            completed.signal()
        }
        completed.wait()
        guard let value = result.withLock({ $0 }) else { throw MadoError.eventLoopInactive }
        return try value.get()
    }

    func submit(_ operation: @escaping @Sendable (MadoDesktopContext) -> Void) {
        enqueue { context in
            if case .success(let context) = context { operation(context) }
        }
    }

    func perform(_ operation: @escaping @Sendable (Bool) -> Void) {
        enqueue { context in
            switch context {
            case .success: operation(true)
            case .failure: operation(false)
            }
        }
    }

    func stop() { submit { $0.loop.exit() } }
}

/// Kept exclusively on the native thread. Native pointers never leave it
/// without first being converted into explicit renderer handle values.
final class MadoDesktopContext {
    let loop: MadoNativeEventLoop
    let eventSink: AsyncStream<MadoDesktopEvent>.Continuation
    var windows: [WindowID: MadoNativeWindow] = [:]
    #if os(Windows)
    var windowBridges: [WindowID: WindowsMadoSubclass] = [:]
    #endif

    init(loop: MadoNativeEventLoop, eventSink: AsyncStream<MadoDesktopEvent>.Continuation) {
        self.loop = loop
        self.eventSink = eventSink
    }

    func makeWindow(attributes: WindowAttributes) throws -> MadoNativeWindow {
        let window = try loop.createWindow(attributes)
        windows[window.id] = window
        return window
    }
}

private final class MadoDesktopHandler: MadoNativeApplicationHandler {
    private let ready: (EventLoopProxy) -> Void
    private let commands: (MadoDesktopContext) -> Void
    private let eventSink: AsyncStream<MadoDesktopEvent>.Continuation
    private var context: MadoDesktopContext?

    init(
        ready: @escaping (EventLoopProxy) -> Void,
        commands: @escaping (MadoDesktopContext) -> Void,
        eventSink: AsyncStream<MadoDesktopEvent>.Continuation
    ) {
        self.ready = ready
        self.commands = commands
        self.eventSink = eventSink
    }

    func newEvents(_ loop: MadoNativeEventLoop, cause: StartCause) {
        if case .resumeTimeReached = cause {
            loop.controlFlow = .wait
            eventSink.yield(.deadline)
        }
    }

    func canCreateSurfaces(_ loop: MadoNativeEventLoop) {
        context = MadoDesktopContext(loop: loop, eventSink: eventSink)
        ready(loop.createProxy())
    }

    func proxyWakeUp(_ loop: MadoNativeEventLoop) {
        if let context { commands(context) }
    }

    func windowEvent(_ loop: MadoNativeEventLoop, windowID: WindowID, event: WindowEvent) {
        #if os(Windows)
        if let bridge = context?.windowBridges[windowID], bridge.publishedLiveGeometry {
            switch event {
            case .scaleFactorChanged, .surfaceResized: return
            default: break
            }
        }
        if event == .destroyed { context?.windowBridges.removeValue(forKey: windowID) }
        #endif
        if event == .destroyed { context?.windows.removeValue(forKey: windowID) }
        eventSink.yield(.window(windowID, event))
    }

    func aboutToWait(_ loop: MadoNativeEventLoop) {
        #if os(Windows)
        if let context {
            for (id, bridge) in context.windowBridges { bridge.finishBatch(for: context.windows[id]) }
        }
        #endif
    }

    func deviceEvent(_ loop: MadoNativeEventLoop, deviceID: DeviceID, event: DeviceEvent) {
        eventSink.yield(.device(event))
    }

    func exiting(_ loop: MadoNativeEventLoop) {
        context = nil
    }
}
#endif
