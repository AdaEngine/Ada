//
//  WindowsApplication.swift
//  AdaEngine
//
//  Created by v.prusakov on 1/9/23.
//

#if os(Windows)
    import AdaApp
    import AdaECS
    @_spi(Internal) import AdaInput
    import AdaRender
    @_spi(Internal) import AdaUI
    import AdaUtils
    import Dispatch
    import Foundation
    import WinSDK

    @MainActor
    package func pumpWindowsMessages() -> Bool {
        var msg = unsafe MSG()
        while unsafe PeekMessageW(&msg, nil, 0, 0, UInt32(1)) {
            if unsafe msg.message == UInt32(WM_QUIT) {
                return false
            }
            unsafe TranslateMessage(&msg)
            unsafe DispatchMessageW(&msg)
        }
        return true
    }

    // Only the stream continuation crosses onto the native callback thread.
    private final class FrameWake: Sendable {
        let signal: AsyncStream<Void>.Continuation
        init(_ signal: AsyncStream<Void>.Continuation) { self.signal = signal }
    }

    @safe
    private final class PreciseFrameWait {
        private let timer: HANDLE
        private let wait: PTP_WAIT
        private let wake: FrameWake

        init?(_ continuation: AsyncStream<Void>.Continuation) {
            guard let timer = unsafe CreateWaitableTimerExW(
                nil, nil, DWORD(CREATE_WAITABLE_TIMER_HIGH_RESOLUTION), DWORD(TIMER_MODIFY_STATE | SYNCHRONIZE)
            ) else { return nil }
            let wake = FrameWake(continuation)
            guard let wait = unsafe CreateThreadpoolWait(
                { _, context, _, _ in
                    guard let context = unsafe context else {
                        return
                    }
                    unsafe Unmanaged<FrameWake>.fromOpaque(context).takeUnretainedValue().signal.yield(())
                },
                Unmanaged.passUnretained(wake).toOpaque(),
                nil
            ) else {
                unsafe CloseHandle(timer)
                return nil
            }
            unsafe self.timer = timer
            unsafe self.wait = wait
            self.wake = wake
        }

        func arm(seconds: Double) -> Bool {
            // Negative values are relative deadlines in 100 ns units.
            var due = LARGE_INTEGER()
            unsafe due.QuadPart = -max(1, Int64((seconds * 10_000_000).rounded(.up)))
            guard unsafe SetWaitableTimer(timer, &due, 0, nil, nil, false) else {
                return false
            }
            unsafe SetThreadpoolWait(wait, timer, nil)
            return true
        }

        func disarm() {
            unsafe SetThreadpoolWait(wait, nil, nil)
            unsafe CancelWaitableTimer(timer)
        }

        deinit {
            disarm()
            // Drain callbacks before releasing their unretained context or the handle.
            withExtendedLifetime(wake) {
                unsafe WaitForThreadpoolWaitCallbacks(wait, true)
                unsafe CloseThreadpoolWait(wait)
                unsafe CloseHandle(timer)
            }
        }
    }

    @MainActor
    final class WindowsFrameTimer {
        private let timer: DispatchSourceTimer
        private var precise: PreciseFrameWait?
        private var usingPrecise = false

        init(wake: AsyncStream<Void>.Continuation) {
            precise = PreciseFrameWait(wake)
            timer = DispatchSource.makeTimerSource(flags: .strict, queue: .global(qos: .userInteractive))
            timer.setEventHandler { @Sendable in wake.yield(()) }
            timer.activate()
        }

        func arm(until deadline: ContinuousClock.Instant) {
            let remaining = max(.zero, ContinuousClock.now.duration(to: deadline)).components
            let delay = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
            // Leave long idle waits on the ordinary timer. Only sub-tick delays
            // require a high-resolution wake, scoped to this window loop.
            if delay < 0.016, precise?.arm(seconds: delay) == true {
                usingPrecise = true
            } else {
                usingPrecise = false
                timer.schedule(deadline: .now() + delay)
            }
        }

        func disarm() {
            if usingPrecise { precise?.disarm() } else { timer.schedule(deadline: .distantFuture) }
        }

        func close() {
            precise = nil
            timer.cancel()
        }
    }

    final class WindowsApplication: Application {
        private let screenManager: WindowsScreenManager
        private var backgroundFrameDeadline: LongTimeInterval?
        private var desktopActive = false
        /// Cap the mailbox producer when presentation can replace a pending frame.
        private static let mailboxFrameDuration: LongTimeInterval = 1.0 / 120.0

        override init(argc: Int32, argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws {
            Self.enableDPIAwareness()
            self.screenManager = WindowsScreenManager()
            unsafe WindowsScreenManager.shared = screenManager
            Screen.screenManager = screenManager
            unsafe try super.init(argc: argc, argv: argv)
            self.windowManager = try WindowsWindowManager(screenManager)
            UIWindowManager.setShared(self.windowManager)
        }

        @MainActor
        override func run(_ appWorlds: AppWorlds) async throws {
            guard let windows = windowManager as? WindowsWindowManager else {
                return
            }
            setupInput(for: appWorlds)
            desktopActive = true
            let wake = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            var wakeIterator = wake.stream.makeAsyncIterator()
            // Win32 modal dialogs and resize can keep the native event thread
            // inside a message handler. Frame deadlines run independently.
            let frameTimer = WindowsFrameTimer(wake: wake.continuation)
            var receivedWindowEvent = false
            let events = Task { @MainActor in
                for await event in windows.eventLoop.events {
                    guard windows.handle(event) else {
                        continue
                    }
                    receivedWindowEvent = true
                    wake.continuation.yield(())
                }
                desktopActive = false
                wake.continuation.finish()
            }
            defer {
                windows.requestExit()
                events.cancel()
                frameTimer.close()
            }
            while desktopActive {
                try Task.checkCancellation()
                receivedWindowEvent = false
                let frameStartedAt = Time.absolute
                try await appWorlds.update()
                if let engine = unsafe RenderEngine.shared {
                    windows.retrySkippedPresentations(using: engine)
                }
                if let deadline = await nextFrameDeadline(startedAt: frameStartedAt, appWorlds: appWorlds) {
                    // Only a native event can end the wait early. A timer signal from a
                    // previous wait may still be buffered when a new deadline is scheduled.
                    while desktopActive && !receivedWindowEvent && deadline > .now {
                        // A stale or early signal can consume a one-shot timer.
                        frameTimer.arm(until: deadline)
                        let signal: Void? = await wakeIterator.next(isolation: MainActor.shared)
                        frameTimer.disarm()
                        guard signal != nil else { break }
                    }
                } else {
                    await Task.yield()
                }
            }
        }

        override func terminate() {
            (windowManager as? WindowsWindowManager)?.requestExit()
        }

        @discardableResult
        override func openURL(_ url: URL) -> Bool {
            let urlString = url.absoluteString
            let result = unsafe ShellExecuteW(
                nil,
                "open".wide,
                urlString.wide,
                nil,
                nil,
                SW_SHOWNORMAL
            )
            return Int(bitPattern: result) > 32
        }

        override func showAlert(_ alert: Alert) {
            let message = alert.message ?? ""
            let title = alert.title

            let messageWide = message.wide
            let titleWide = title.wide

            unsafe MessageBoxW(nil, messageWide, titleWide, UINT(MB_OK | MB_ICONINFORMATION))

            // Execute first button action if available
            alert.buttons.first?.action?()

            Application.shared.windowManager.activeWindow?.showWindow(makeFocused: true)
        }

        // MARK: - Private

        private func setupInput(for app: AppWorlds) {
            let mutableInput = app.main.getRefResource(Input.self)
            self.windowManager.inputRef = mutableInput
        }

        private func nextFrameDeadline(startedAt frameStartedAt: LongTimeInterval, appWorlds: AppWorlds) async -> ContinuousClock.Instant? {
            guard let framePacing = appWorlds.getResource(ApplicationFramePacing.self) else {
                backgroundFrameDeadline = nil
                return nil
            }

            let frameRequests = appWorlds.getResource(WindowFrameRequests.self)
            let windows = windowManager as? WindowsWindowManager
            let foregroundWindow = windows?.foregroundRenderWindow(requests: nil)
            if foregroundWindow != nil { backgroundFrameDeadline = nil }
            var paceLatestFrameProducer = false
            if framePacing.synchronizesWithDisplayRefreshRate, let windows, let engine = unsafe RenderEngine.shared {
                // Only the foreground swapchain paces interactive input.
                if let id = foregroundWindow, frameRequests?.shouldRender(id) != false,
                    let mode = await engine.pacePendingWindowPresentation(id) {
                    if mode == .uncapped {
                        // A fast swapchain can leave no pending ticket to await.
                        return nil
                    }
                    guard mode == .synchronizedLatest else {
                        return nil
                    }
                    // Mailbox can replace a queued frame immediately. Bound the producer in inexpensive scenes.
                    paceLatestFrameProducer = true
                }
                if engine.type == .webgpu, windows.hasVisibleRenderWindow(requests: frameRequests) {
                    return nil
                }
            }

            // A visible display-synchronized window that skipped this frame (an on-demand window waiting for
            // content) keeps the display's idle cadence. The 60 FPS fallback would add a 16.7 ms gap per skip.
            // Hidden or minimized windows keep the configured fallback limit.
            let windowVisible = windows?.hasVisibleRenderWindow(requests: nil) == true
            let frameDuration: LongTimeInterval
            if paceLatestFrameProducer {
                frameDuration = Self.mailboxFrameDuration
            } else if framePacing.synchronizesWithDisplayRefreshRate, windowVisible, let refreshRate = displayRefreshRate() {
                let range = framePacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: refreshRate, isIdle: true)
                frameDuration = 1 / LongTimeInterval(max(1, range.upperBound))
            } else {
                frameDuration = framePacing.minimumFrameDuration
            }
            let frameDeadline: LongTimeInterval
            if windowVisible, foregroundWindow == nil, framePacing.synchronizesWithDisplayRefreshRate,
                framePacing.idleMaximumFramesPerSecond != nil {
                // Keep the same phase across ticks so a timer wake-up a little past its deadline does not lower the frame rate.
                // A message can wake the timer early. Do not let those wakeups queue future intervals.
                let frameStart = min(backgroundFrameDeadline ?? frameStartedAt, frameStartedAt)
                let nextDeadline = frameStart + frameDuration
                frameDeadline = nextDeadline > frameStartedAt ? nextDeadline : frameStartedAt + frameDuration
                backgroundFrameDeadline = frameDeadline
            } else {
                backgroundFrameDeadline = nil
                frameDeadline = frameStartedAt + frameDuration
            }
            let remainingTime = frameDeadline - Time.absolute
            return remainingTime > 0 ? .now + .seconds(remainingTime) : nil
        }

        private var cachedRefreshRate: (value: Int?, checkedAt: LongTimeInterval)?

        /// The primary display's current refresh rate, re-read at most once per second; nil when unknown.
        private func displayRefreshRate() -> Int? {
            let now = Time.absolute
            if let cachedRefreshRate, now - cachedRefreshRate.checkedAt < 1 {
                return cachedRefreshRate.value
            }
            var mode = DEVMODEW()
            mode.dmSize = WORD(MemoryLayout<DEVMODEW>.size)
            let frequency = unsafe EnumDisplaySettingsW(nil, DWORD.max /* ENUM_CURRENT_SETTINGS */, &mode) ? Int(mode.dmDisplayFrequency) : 0
            // 0 and 1 mean "hardware default"; the caller keeps the configured fallback then.
            let value: Int? = frequency > 1 ? frequency : nil
            cachedRefreshRate = (value, now)
            return value
        }

        private static func enableDPIAwareness() {
            if unsafe SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) {
                return
            }

            SetProcessDPIAware()
        }
    }

    extension WindowsWindowManager {
        func foregroundRenderWindow(requests: WindowFrameRequests?) -> AdaRender.WindowID? {
            guard let window = activeWindow,
                let systemWindow = window.systemWindow as? WindowsSystemWindow,
                unsafe systemWindow.hwnd == GetForegroundWindow(),
                isVisibleRenderWindow(window, requests: requests)
            else {
                return nil
            }
            return window.id
        }

        func hasVisibleRenderWindow(requests: WindowFrameRequests?) -> Bool {
            windows.contains { isVisibleRenderWindow($0, requests: requests) }
        }

        func retrySkippedPresentations(using engine: RenderEngine) {
            for window in windows where isVisibleRenderWindow(window, requests: nil) {
                engine.retryWindowPresentationIfNeeded(window.id)
            }
        }

        private func isVisibleRenderWindow(_ window: UIWindow, requests: WindowFrameRequests?) -> Bool {
            // Unknown windows retain continuous rendering, including embedded game runtimes with their own cameras.
            guard requests?.shouldRender(window.id) != false else {
                return false
            }
            guard window.canDraw, !window.isHidden, let systemWindow = window.systemWindow as? WindowsSystemWindow else {
                return false
            }
            return unsafe IsWindowVisible(systemWindow.hwnd) && !IsIconic(systemWindow.hwnd)
        }
    }

#endif
