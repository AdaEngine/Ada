//
//  BrowserApplication.swift
//  AdaEngine
//

#if WASM && canImport(JavaScriptKit)
    import AdaApp
    import AdaECS
    @_spi(Internal) import AdaInput
    @_spi(Internal) import AdaUI
    import AdaUtils
    import Foundation
    import JavaScriptEventLoop
    import JavaScriptKit
    import Logging

    @MainActor
    final class BrowserApplication: Application {
        private let screenManager: BrowserScreenManager
        private var frameLoop: BrowserFrameLoop?

        override init(argc: Int32, argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws {
            JavaScriptEventLoop.installGlobalExecutor()

            self.screenManager = BrowserScreenManager()
            Screen.screenManager = screenManager
            try super.init(argc: argc, argv: argv)
            self.windowManager = BrowserWindowManager(screenManager: screenManager)
            UIWindowManager.setShared(self.windowManager)
        }

        override func run(_ appWorlds: AppWorlds) async throws {
            setupInput(for: appWorlds)
            let frameLoop = BrowserFrameLoop(appWorlds: appWorlds)
            self.frameLoop = frameLoop
            frameLoop.start()

            try await withCheckedThrowingContinuation { (_ continuation: CheckedContinuation<Void, Error>) in
                frameLoop.onFatalError = { error in
                    continuation.resume(throwing: error)
                }
            }
        }

        override func terminate() {
            frameLoop?.stop()
        }

        @discardableResult
        override func openURL(_ url: URL) -> Bool {
            _ = JSObject.global.window.open(url.absoluteString)
            return true
        }

        override func showAlert(_ alert: Alert) {
            let message = [alert.title, alert.message].compactMap { $0 }.joined(separator: "\n\n")
            _ = JSObject.global.window.alert(message)
            alert.buttons.first?.action?()
        }

        private func setupInput(for app: AppWorlds) {
            let mutableInput = app.main.getRefResource(Input.self)
            self.windowManager.inputRef = mutableInput
        }
    }

    @MainActor
    private final class BrowserFrameLoop {
        var onFatalError: ((Error) -> Void)?

        private let appWorlds: AppWorlds
        private let logger = Logger(label: "org.adaengine.browser")
        private var isRunning = false
        private var isFrameUpdateInFlight = false
        private var animationFrame: (id: Double, callback: JSOneshotClosure)?
        private var pacing = BrowserFramePacing()

        init(appWorlds: AppWorlds) {
            self.appWorlds = appWorlds
        }

        func start() {
            guard !isRunning else {
                return
            }

            isRunning = true
            scheduleNextFrame()
        }

        func stop() {
            isRunning = false
            if let animationFrame {
                _ = JSObject.global.window.cancelAnimationFrame(animationFrame.id)
                animationFrame.callback.release()
                self.animationFrame = nil
            }
            pacing = BrowserFramePacing()
        }

        private func scheduleNextFrame() {
            guard isRunning else {
                return
            }

            let callback = JSOneshotClosure { [weak self] arguments in
                guard let self else {
                    return .undefined
                }

                MainActor.assumeIsolated {
                    self.animationFrameDidFire(at: arguments.first?.number)
                }

                return .undefined
            }

            guard let id = JSObject.global.window.requestAnimationFrame(callback).number else {
                callback.release()
                return
            }
            animationFrame = (id, callback)
        }

        private func animationFrameDidFire(at timestamp: Double?) {
            animationFrame = nil
            guard isRunning else {
                return
            }

            scheduleNextFrame()

            guard !isFrameUpdateInFlight,
                  pacing.shouldUpdate(at: timestamp, policy: appWorlds.getResource(ApplicationFramePacing.self)) else {
                return
            }

            isFrameUpdateInFlight = true
            Task { @MainActor in
                await self.tick()
            }
        }

        private func tick() async {
            guard isRunning else {
                isFrameUpdateInFlight = false
                return
            }

            defer {
                isFrameUpdateInFlight = false
            }

            do {
                try await appWorlds.update()
            } catch {
                logger.error("Browser frame failed: \(error)")
                stop()
                onFatalError?(error)
            }
        }
    }

    /// Preserves the requested update rate on displays whose refresh rate differs from it.
    struct BrowserFramePacing {
        private var frameInterval: Double?
        private var nextUpdateTime: Double?

        mutating func shouldUpdate(at timestamp: Double?, policy: ApplicationFramePacing?) -> Bool {
            guard let timestamp, timestamp.isFinite, let policy else {
                frameInterval = nil
                nextUpdateTime = nil
                return true
            }
            // RAF timestamps are milliseconds. Use the configured fallback rate because browsers
            // do not provide the display's maximum refresh rate.
            let interval = 1_000 / Double(max(1, policy.maximumFramesPerSecond))
            if frameInterval != interval {
                frameInterval = interval
                nextUpdateTime = nil
            }
            if let deadline = nextUpdateTime {
                // Browsers can quantize animation timestamps. Accept small rounding differences
                // without letting the tolerance consume a significant part of a fast interval.
                let tolerance = min(2, interval / 4)
                guard timestamp >= deadline - tolerance else {
                    return false
                }
                // Preserve phase at non-integer refresh ratios and drop missed ticks after a stall.
                nextUpdateTime = timestamp < deadline + interval ? deadline + interval : timestamp + interval
            } else {
                nextUpdateTime = timestamp + interval
            }
            return true
        }
    }
#endif
