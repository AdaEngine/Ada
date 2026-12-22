//
//  SAGAWindow.swift
//  AdaEngine
//

#if SAGA_RENDER && canImport(SAGACompiler)
    import Math
    import SAGA
    import SAGACore
    import SAGATypes
    import Synchronization

    /// Hands out the windows of a SAGA render backend to its device.
    protocol SAGAWindowProvider: AnyObject {
        func window(for id: WindowID) -> SAGAWindow?
    }

    /// A window is an offscreen color texture that is copied to the canvas on `present`.
    final class SAGAWindow: @unchecked Sendable {
        let context: SAGAContext
        let windowId: WindowID
        let pixelFormat: PixelFormat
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
            var lastPresentation: SubmissionTicket?
            var queuedPresentations = 0
            var presentationNeedsRetry = false
            var presentationWaiters: [AsyncStream<Bool>.Continuation] = []
            #if SAGA_NATIVE
                var presentationMode: RenderPresentationMode = .synchronized
            #endif
            var isPresenting = false
            var isRetired = false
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
            presentationCallbacks: PresentationCallbacks? = nil
        ) {
            self.context = context
            self.windowId = windowId
            self.pixelFormat = pixelFormat
            self.waitsForPresentation = waitsForPresentation
            self.limitsQueuedPresentations = limitsQueuedPresentations
            self.presentationCallbacks = presentationCallbacks
            if let surfaceID { surface.fulfill(surfaceID) }
            self.state = Mutex(State(size: size, scaleFactor: scaleFactor, backbuffer: nil))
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

        /// Wait only at the next acquisition. A single-buffered Metal window must
        /// finish its previous present before the backbuffer can be written again.
        func pacePendingPresentation() async -> Bool {
            guard waitsForPresentation || limitsQueuedPresentations else {
                return false
            }
            let (stream, pending) = state.withLock { state -> (AsyncStream<Bool>?, Bool) in
                guard !state.isRetired, state.isPresenting || state.queuedPresentations > 0 else {
                    return (nil, false)
                }
                guard state.isPresenting || state.queuedPresentations >= Self.presentationLimit else {
                    return (nil, true)
                }
                let (stream, waiter) = AsyncStream<Bool>.makeStream()
                state.presentationWaiters.append(waiter)
                return (stream, true)
            }
            guard let stream else {
                return pending
            }
            var iterator = stream.makeAsyncIterator()
            return await iterator.next() ?? false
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
            state.withLock {
                $0.size = size
                if let scaleFactor { $0.scaleFactor = scaleFactor }
                $0.backbuffer = nil
            }
        }

        /// Returns the texture for the current frame, creating it after a resize.
        func currentBackbuffer() -> SAGAGPUTexture? {
            state.withLock { state in
                guard !state.isRetired, !state.isPresenting, state.queuedPresentations < Self.presentationLimit,
                      presentationCallbacks?.canAcquire() != false else {
                    return nil
                }
                if let backbuffer = state.backbuffer {
                    return backbuffer
                }
                let width = max(1, Int(Float(state.size.width) * state.scaleFactor))
                let height = max(1, Int(Float(state.size.height) * state.scaleFactor))
                let descriptor = TextureDescriptor(
                    width: width,
                    height: height,
                    pixelFormat: pixelFormat,
                    textureUsage: [.renderTarget, .read],
                    textureType: .texture2D,
                    debugLabel: "Window backbuffer"
                )
                state.backbuffer = try? SAGAGPUTexture(context: context, descriptor: descriptor)
                return state.backbuffer
            }
        }

        func present(_ backbuffer: SAGAGPUTexture) {
            state.withLock { state in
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
                context.queue.enqueue(onUnavailable: { [self] in finishPresentation() }) { [self] device in
                    var waitsOffQueue = false
                    defer { if !waitsOffQueue { finishPresentation() } }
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
                    self.state.withLock { $0.lastPresentation = ticket }
                    #if os(macOS) && SAGA_METAL
                    let deferPresentation = waitsForPresentation && !context.debugErrors
                    #else
                    let deferPresentation = false
                    #endif
                    if limitsQueuedPresentations || deferPresentation {
                        waitsOffQueue = true
                        context.queue.enqueueRetirement(ordered: false) { [self] in
                            defer { finishPresentation() }
                            try await ticket.wait()
                        }
                    } else if waitsForPresentation {
                        do {
                            try await ticket.wait()
                        } catch {
                            updatePresentationRetry(true)
                            throw error
                        }
                    }
                }
            }
        }

        private func finishPresentation() {
            guard waitsForPresentation || limitsQueuedPresentations else {
                return
            }
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                state.isPresenting = false
                if limitsQueuedPresentations { state.queuedPresentations -= 1 }
                guard state.queuedPresentations < Self.presentationLimit else {
                    return []
                }
                defer { state.presentationWaiters.removeAll(keepingCapacity: true) }
                return state.presentationWaiters
            }
            for waiter in waiters {
                waiter.yield(true)
                waiter.finish()
            }
        }

        func retire(_ removeSurface: @escaping @Sendable (UInt32) async -> Void) {
            let waiters = state.withLock { state -> [AsyncStream<Bool>.Continuation] in
                guard !state.isRetired else {
                    return []
                }
                state.isRetired = true
                context.queue.enqueueCleanup { [self] in
                    guard let id = try? surface.get() else {
                        return
                    }
                    let ticket = self.state.withLock { $0.lastPresentation }
                    do {
                        try await ticket?.wait()
                    } catch {
                        await removeSurface(id)
                        throw error
                    }
                    await removeSurface(id)
                }
                defer { state.presentationWaiters.removeAll(keepingCapacity: true) }
                return state.presentationWaiters
            }
            for waiter in waiters { waiter.finish() }
        }
    }

    final class SAGASwapchain: Swapchain, @unchecked Sendable {
        let window: SAGAWindow

        init(window: SAGAWindow) {
            self.window = window
        }

        var drawablePixelFormat: PixelFormat { window.pixelFormat }

        func getNextDrawable(_: RenderDevice) -> (any Drawable)? {
            guard let texture = window.currentBackbuffer() else {
                return nil
            }
            return SAGADrawable(texture: texture, window: window)
        }
    }

    final class SAGADrawable: Drawable, @unchecked Sendable {
        let texture: any GPUTexture
        private let backbuffer: SAGAGPUTexture
        private let window: SAGAWindow

        init(texture: SAGAGPUTexture, window: SAGAWindow) {
            self.texture = texture
            self.backbuffer = texture
            self.window = window
        }

        func present() throws {
            window.present(backbuffer)
        }
    }
#endif
