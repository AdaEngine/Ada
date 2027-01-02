//
//  SAGAWindow.swift
//  AdaEngine
//

#if SAGA_RENDER && canImport(SAGACompiler)
    import AdaUtils
    import Math
    import SAGA
    import SAGACore
    import SAGATypes
    import Synchronization
    import Tracing

    /// Hands out the windows of a SAGA render backend to its device.
    protocol SAGAWindowProvider: AnyObject {
        func window(for id: WindowID) -> SAGAWindow?
    }

    /// A window is an offscreen color texture that is copied to the canvas on `present`.
    final class SAGAWindow: @unchecked Sendable {
        let context: SAGAContext
        let windowId: WindowID
        let pixelFormat: PixelFormat
        let usesBufferedPresentation: Bool
        private let waitsForPresentation: Bool
        private let limitsQueuedPresentations: Bool
        struct PresentationCallbacks: Sendable {
            let canAcquire: @Sendable () -> Bool
            let prepare: @Sendable () -> Bool
            let cancel: @Sendable () -> Void
        }

        private let presentationCallbacks: PresentationCallbacks?
        private static let presentationLimit = 2
        /// The presentation surface of this window. Windows beyond the first receive theirs from the backend.
        let surface = ResourceSlot<UInt32>()
        private struct State {
            var size: SizeInt
            var scaleFactor: Float
            var backbuffer: SAGAGPUTexture?
            var buffered: SAGAWindowBackbuffers?
            var lastPresentation: SubmissionTicket?
            var queuedPresentations = 0
            var presentationNeedsRetry = false
            var presentationWaiters: [AsyncStream<Bool>.Continuation] = []
            #if SAGA_NATIVE
                var presentationMode: RenderPresentationMode = .synchronized
            #endif
            var isPresenting = false
            var isRetired = false

            mutating func takePresentationWaiters() -> [AsyncStream<Bool>.Continuation] {
                defer { presentationWaiters.removeAll(keepingCapacity: true) }
                return presentationWaiters
            }
        }

        private let state: Mutex<State>

        init(
            context: SAGAContext,
            windowId: WindowID,
            size: SizeInt,
            scaleFactor: Float,
            pixelFormat: PixelFormat,
            surfaceID: UInt32? = 0,
            waitsForPresentation: Bool = false,
            limitsQueuedPresentations: Bool = false,
            usesBufferedPresentation: Bool = false,
            presentationCallbacks: PresentationCallbacks? = nil
        ) {
            self.context = context
            self.windowId = windowId
            self.pixelFormat = pixelFormat
            self.waitsForPresentation = waitsForPresentation
            self.usesBufferedPresentation = usesBufferedPresentation
            self.limitsQueuedPresentations = limitsQueuedPresentations
            self.presentationCallbacks = presentationCallbacks
            if let surfaceID { surface.fulfill(surfaceID) }
            self.state = Mutex(State(
                size: size, scaleFactor: scaleFactor, buffered: usesBufferedPresentation ? SAGAWindowBackbuffers() : nil
            ))
        }

        #if SAGA_NATIVE
            func setPresentationMode(_ mode: RenderPresentationMode) {
                state.withLock { $0.presentationMode = mode }
            }
        #endif

        #if os(Windows)
            var presentationMode: RenderPresentationMode {
                state.withLock { $0.presentationMode }
            }

            var hasPendingPresentation: Bool {
                state.withLock { $0.queuedPresentations > 0 }
            }
        #endif

        /// Wait only when the next frame has no reusable color attachment.
        func pacePendingPresentation(preservingColor: Bool = false) async -> Bool {
            guard usesBufferedPresentation || waitsForPresentation || limitsQueuedPresentations else {
                return false
            }
            var waited = false
            while !Task.isCancelled {
                let (stream, pending) = state.withLock { state -> (AsyncStream<Bool>?, Bool) in
                    guard !state.isRetired else {
                        return (nil, false)
                    }
                    if let buffered = state.buffered {
                        guard !buffered.hasCapacity(preservingColor: preservingColor) else {
                            return (nil, waited)
                        }
                    } else {
                        guard state.isPresenting || state.queuedPresentations > 0 else {
                            return (nil, false)
                        }
                        guard state.isPresenting || state.queuedPresentations >= Self.presentationLimit else {
                            return (nil, true)
                        }
                    }
                    let (stream, waiter) = AsyncStream<Bool>.makeStream()
                    state.presentationWaiters.append(waiter)
                    return (stream, true)
                }
                guard let stream else {
                    return pending
                }
                let span = usesBufferedPresentation ? AdaTrace.startSpan("Window backbuffer wait") : nil
                defer { span?.end() }
                var iterator = stream.makeAsyncIterator()
                guard await iterator.next() == true else {
                    return false
                }
                guard usesBufferedPresentation else {
                    return true
                }
                waited = true
            }
            return false
        }

        func updatePresentationRetry(_ needed: Bool) {
            guard limitsQueuedPresentations || presentationCallbacks != nil else {
                return
            }
            if needed { presentationCallbacks?.cancel() }
            state.withLock { $0.presentationNeedsRetry = needed && !$0.isRetired }
        }

        #if os(Windows) || os(Linux)
            /// Display the latest submitted texture again without running another render graph.
            func retryPresentationIfNeeded() {
                let backbuffer = state.withLock { state in
                    state.presentationNeedsRetry && state.queuedPresentations == 0 ? state.backbuffer : nil
                }
                if let backbuffer { present(backbuffer) }
            }
        #endif

        var renderWindow: RenderWindow {
            state.withLock {
                RenderWindow(windowId: windowId, height: $0.size.height, width: $0.size.width, scaleFactor: $0.scaleFactor)
            }
        }

        func resize(to size: SizeInt, scaleFactor: Float? = nil) {
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                let scaleFactor = scaleFactor ?? state.scaleFactor
                if state.buffered != nil, state.size == size, state.scaleFactor == scaleFactor {
                    return []
                }
                state.size = size
                state.scaleFactor = scaleFactor
                state.backbuffer = nil
                state.buffered?.invalidate()
                return state.buffered?.hasCapacity() == true ? state.takePresentationWaiters() : []
            }
            Self.resume(waiters, available: true)
        }

        func acquireDrawable(preservingColor: Bool = false) -> SAGADrawable? {
            guard usesBufferedPresentation else {
                return currentBackbuffer().map { SAGADrawable(texture: $0, window: self) }
            }
            return state.withLock { state in
                guard !state.isRetired, presentationCallbacks?.canAcquire() != false else {
                    return nil
                }
                let size = state.size
                let scale = state.scaleFactor
                guard let lease = state.buffered?.acquire(
                    preservingColor: preservingColor,
                    makeTexture: { makeBackbuffer(size: size, scaleFactor: scale) }
                ) else {
                    return nil
                }
                return SAGADrawable(texture: lease.texture, window: self, reservation: lease.id)
            }
        }

        /// Legacy backends share one color attachment and apply their existing presentation policy.
        func currentBackbuffer() -> SAGAGPUTexture? {
            state.withLock { state in
                guard !usesBufferedPresentation, !state.isRetired, !state.isPresenting, state.queuedPresentations < Self.presentationLimit,
                      presentationCallbacks?.canAcquire() != false else {
                    return nil
                }
                if let backbuffer = state.backbuffer {
                    return backbuffer
                }
                state.backbuffer = makeBackbuffer(size: state.size, scaleFactor: state.scaleFactor)
                return state.backbuffer
            }
        }

        private func makeBackbuffer(size: SizeInt, scaleFactor: Float) -> SAGAGPUTexture? {
            let descriptor = TextureDescriptor(
                width: max(1, Int(Float(size.width) * scaleFactor)),
                height: max(1, Int(Float(size.height) * scaleFactor)),
                pixelFormat: pixelFormat,
                textureUsage: [.renderTarget, .read],
                textureType: .texture2D,
                debugLabel: "Window backbuffer"
            )
            return try? SAGAGPUTexture(context: context, descriptor: descriptor)
        }

        private func enqueueReadyPresentations(_ state: inout State) {
            while let lease = state.buffered?.takeNextPresentation() {
                enqueuePresentation(lease.texture, reservation: lease.id)
            }
        }

        func abandonDrawable(_ id: UInt64) {
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                guard state.buffered?.abandon(id) == true else {
                    return []
                }
                enqueueReadyPresentations(&state)
                return state.takePresentationWaiters()
            }
            Self.resume(waiters, available: true)
        }

        func present(_ backbuffer: SAGAGPUTexture, reservation: UInt64? = nil) {
            state.withLock { state in
                if let reservation {
                    guard !state.isRetired else {
                        return
                    }
                    state.buffered?.markReady(reservation)
                    enqueueReadyPresentations(&state)
                    return
                }
                guard !state.isRetired, !state.isPresenting, state.queuedPresentations < Self.presentationLimit else {
                    return
                }
                guard presentationCallbacks?.canAcquire() != false else {
                    state.presentationNeedsRetry = true
                    return
                }
                // Android can deliver Choreographer ticks faster than Vulkan can present.
                // Keep retirement from having to drain a backlog of frames for the old window.
                state.isPresenting = waitsForPresentation
                state.presentationNeedsRetry = false
                if limitsQueuedPresentations { state.queuedPresentations += 1 }
                enqueuePresentation(backbuffer, reservation: nil)
            }
        }

        private func enqueuePresentation(_ backbuffer: SAGAGPUTexture, reservation: UInt64?) {
            context.queue.enqueue(onUnavailable: { [self] in finishPresentation(reservation: reservation) }) { [self] device in
                var waitsOffQueue = false
                defer { if !waitsOffQueue { finishPresentation(reservation: reservation) } }
                let texture = try backbuffer.slot.get()
                let surfaceID = try surface.get()
                guard presentationCallbacks?.prepare() != false else {
                    self.state.withLock { $0.presentationNeedsRetry = !$0.isRetired }
                    return
                }
                let ticket: SubmissionTicket
                do {
                    ticket = try await device.present(texture, surface: surfaceID)
                } catch {
                    if presentationCallbacks != nil { updatePresentationRetry(true) }
                    throw error
                }
                self.state.withLock {
                    if let reservation {
                        $0.buffered?.record(ticket, for: reservation)
                    } else {
                        $0.lastPresentation = ticket
                    }
                }
                #if os(macOS) && SAGA_METAL
                let deferPresentation = waitsForPresentation && !context.debugErrors
                #else
                let deferPresentation = false
                #endif
                if (reservation != nil && !context.debugErrors) || limitsQueuedPresentations || deferPresentation {
                    waitsOffQueue = true
                    context.queue.enqueueRetirement(ordered: false) { [self] in
                        let span = reservation != nil ? AdaTrace.startSpan("SAGA presentation retirement") : nil
                        defer { span?.end() }
                        defer { finishPresentation(reservation: reservation) }
                        try await ticket.wait()
                    }
                } else if waitsForPresentation || reservation != nil {
                    do {
                        try await ticket.wait()
                    } catch {
                        updatePresentationRetry(true)
                        throw error
                    }
                }
            }
        }

        private func finishPresentation(reservation: UInt64?) {
            guard reservation != nil || waitsForPresentation || limitsQueuedPresentations else {
                return
            }
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                if let reservation {
                    state.buffered?.complete(reservation)
                } else {
                    state.isPresenting = false
                    if limitsQueuedPresentations { state.queuedPresentations -= 1 }
                    guard state.queuedPresentations < Self.presentationLimit else {
                        return []
                    }
                }
                return state.takePresentationWaiters()
            }
            Self.resume(waiters, available: true)
        }

        private static func resume(_ waiters: [AsyncStream<Bool>.Continuation], available: Bool) {
            for waiter in waiters {
                if available { waiter.yield(true) }
                waiter.finish()
            }
        }

        func retire(_ removeSurface: @escaping @Sendable (UInt32) async -> Void) {
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                guard !state.isRetired else {
                    return []
                }
                state.isRetired = true
                state.buffered?.invalidate()
                context.queue.enqueueCleanup { [self] in
                    guard let id = try? surface.get() else {
                        return
                    }
                    let tickets = self.state.withLock { state in
                        state.buffered?.pendingTickets ?? (state.lastPresentation.map { [$0] } ?? [])
                    }
                    let removeAfterRetirement: @Sendable () async throws -> Void = {
                        var firstError: (any Error)?
                        for ticket in tickets {
                            do {
                                try await ticket.wait()
                            } catch {
                                firstError = firstError ?? error
                            }
                        }
                        await removeSurface(id)
                        if let firstError {
                            throw firstError
                        }
                    }
                    if usesBufferedPresentation {
                        context.queue.enqueueRetirement(ordered: false, removeAfterRetirement)
                    } else {
                        try await removeAfterRetirement()
                    }
                }
                return state.takePresentationWaiters()
            }
            Self.resume(waiters, available: false)
        }
    }

    final class SAGASwapchain: Swapchain, @unchecked Sendable {
        let window: SAGAWindow

        init(window: SAGAWindow) {
            self.window = window
        }

        var drawablePixelFormat: PixelFormat { window.pixelFormat }

        func getNextDrawable(_: RenderDevice) -> (any Drawable)? {
            window.acquireDrawable()
        }

        func getNextDrawable(preservingColor: Bool) -> (any Drawable)? {
            window.acquireDrawable(preservingColor: preservingColor)
        }
    }

    final class SAGADrawable: Drawable, @unchecked Sendable {
        let texture: any GPUTexture
        private let backbuffer: SAGAGPUTexture
        private let window: SAGAWindow

        private let reservation: UInt64?

        init(texture: SAGAGPUTexture, window: SAGAWindow, reservation: UInt64? = nil) {
            self.texture = texture
            self.backbuffer = texture
            self.window = window
            self.reservation = reservation
        }

        deinit {
            if let reservation {
                window.abandonDrawable(reservation)
            }
        }

        func present() throws {
            window.present(backbuffer, reservation: reservation)
        }
    }
#endif
