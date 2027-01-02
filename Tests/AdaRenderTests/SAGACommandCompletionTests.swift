#if SAGA_METAL || SAGA_METAL_NATIVE_PASS || (os(Windows) && SAGA_NATIVE)
    #if os(Windows)
        @_spi(Internal) import AdaECS
    #endif
    @_spi(Internal) @testable import AdaRender
    import AdaUtils
    import Math
    import SAGABackend
    import SAGACore
    import SAGAShaderIR
    import SAGATypes
    import Synchronization
    import Testing

    #if os(macOS)
        import MetalKit
        import QuartzCore
    #endif

    #if SAGA_METAL_NATIVE_PASS && os(macOS)
        import SAGAMetal
    #endif

    struct SAGACommandCompletionTests {
        @Test
        func completionRunsWhenTheDeviceCannotBeCreated() async throws {
            let context = try Self.unavailableContext()
            let commands = SAGACommandBuffer(context: context)
            let completions = Mutex(0)
            let outcomes = Mutex<[Bool]>([])
            commands.observeSubmissionResult { success in outcomes.withLock { $0.append(success) } }
            commands.addCompletedHandler { completions.withLock { $0 += 1 } }
            commands.addCompletedTimingHandler { _ in completions.withLock { $0 += 1 } }
            commands.commit()
            await context.queue.drain()

            #expect(completions.withLock { $0 } == 2, "A failed device must still notify both handlers")
            #expect(outcomes.withLock { $0 } == [false])
            #expect(context.errorLog.all.count == 1)
        }

        @Test
        func retirementRemovesAnAttachedSurfaceWhenTheDeviceCannotBeCreated() async throws {
            let context = try Self.unavailableContext()
            let window = SAGAWindow(
                context: context,
                windowId: WindowID(),
                size: SizeInt(width: 16, height: 16),
                scaleFactor: 1,
                pixelFormat: .bgra8,
                surfaceID: 11
            )
            context.queue.enqueue { _ in }
            let removed = Mutex<[UInt32]>([])
            window.retire { id in removed.withLock { $0.append(id) } }
            await context.queue.drain()

            #expect(removed.withLock { $0 } == [11], "An attached surface must retire even if device setup failed")
            #expect(context.errorLog.all.count == 1)
        }

        #if os(macOS)
            @Test
            func metalPresentationLeavesTheBridgeAvailableButHoldsTheBackbuffer() async throws {
                let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
                let backend = HeldSubmissionBackend(capabilities: capabilities)
                let context = SAGAContext(
                    capabilities: capabilities,
                    supportsPresentation: true,
                    shaderOutput: .msl,
                    debugErrors: false,
                    makeDevice: { try await Device.make(backend: backend) }
                )
                let window = SAGAWindow(
                    context: context,
                    windowId: WindowID(),
                    size: SizeInt(width: 16, height: 16),
                    scaleFactor: 1,
                    pixelFormat: .bgra8,
                    waitsForPresentation: true
                )
                let backbuffer = try #require(window.currentBackbuffer())
                window.present(backbuffer)
                let advanced = BackendCompletion()
                context.queue.enqueueCleanup { await advanced.finish(.success(())) }
                let didAdvance: Void? = try? await advanced.wait(timeout: .seconds(1))
                #expect(didAdvance != nil, "Presentation blocked later queue work")
                #expect(window.currentBackbuffer() == nil)
                await backend.release.finish(.success(()))
                await context.queue.drain()
                #expect(window.currentBackbuffer() === backbuffer)
                #expect(context.errorLog.all.isEmpty)
            }

            @MainActor
            @Test
            func metalWindowUsesSecondBackbufferWhilePresentationIsPending() async throws {
                let backend = try SAGAMetalRenderBackend()
                let windowID = WindowID()
                let size = SizeInt(width: 16, height: 16)
                let view = MTKView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
                let layer = try #require(view.layer as? CAMetalLayer)
                layer.maximumDrawableCount = 2
                do {
                    let mode = unsafe RenderEngine.presentationMode
                    defer { unsafe RenderEngine.presentationMode = mode }
                    unsafe RenderEngine.presentationMode = .synchronized
                    try backend.createWindow(windowID, for: view, size: size)
                }
                #expect(layer.maximumDrawableCount == 3, "Synchronized windows need three native drawables")
                let swapchain = try #require(backend.renderDevice.createSwapchain(from: windowID))

                let release = BackendCompletion()
                backend.context.queue.enqueueCleanup {
                    try await release.wait(timeout: .seconds(5))
                }
                let drawable = try #require(swapchain.getNextDrawable(backend.renderDevice))
                try drawable.present()

                var spare = swapchain.getNextDrawable(backend.renderDevice)
                let spareTexture = try #require(spare?.texture, "The second drawable must be available while the first present is pending")
                #expect(spareTexture !== drawable.texture)
                #expect(swapchain.getNextDrawable(backend.renderDevice) == nil)
                spare = nil
                let second = try #require(swapchain.getNextDrawable(backend.renderDevice))
                #expect(second.texture === spareTexture, "Releasing an unsubmitted drawable returns its reservation")
                try second.present()
                try backend.resizeWindow(windowID, newSize: SizeInt(width: 24, height: 20), scaleFactor: 1)
                #expect(swapchain.getNextDrawable(backend.renderDevice) == nil, "Resize cannot hand out a third buffer while both slots are busy")

                await release.finish(.success(()))
                await backend.context.queue.drain()
                let resized = try #require(swapchain.getNextDrawable(backend.renderDevice))
                #expect(resized.texture.size == SizeInt(width: 24, height: 20))
                #expect(resized.texture !== drawable.texture)
                #expect(resized.texture !== second.texture)
                #expect(layer.maximumDrawableCount == 3)
                try backend.destroyWindow(windowID)
                await backend.context.queue.drain()
                #expect(layer.maximumDrawableCount == 2, "Retirement restores the host drawable count")
            }

            @MainActor
            @Test
            func metalPlayerCapsOutstandingFramesAtTwo() async throws {
                let backend = try SAGAMetalRenderBackend()
                let windowID = WindowID()
                let size = SizeInt(width: 16, height: 16)
                let view = MTKView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
                do {
                    let mode = unsafe RenderEngine.presentationMode
                    defer { unsafe RenderEngine.presentationMode = mode }
                    unsafe RenderEngine.presentationMode = .synchronizedLatest
                    try backend.createWindow(windowID, for: view, size: size)
                }
                let layer = try #require(view.layer as? CAMetalLayer)
                #expect(layer.maximumDrawableCount == 2)
                let swapchain = try #require(backend.renderDevice.createSwapchain(from: windowID))
                let release = BackendCompletion()
                backend.context.queue.enqueueCleanup {
                    try await release.wait(timeout: .seconds(5))
                }
                for _ in 0..<2 {
                    let drawable = try #require(swapchain.getNextDrawable(backend.renderDevice))
                    try drawable.present()
                }
                #expect(swapchain.getNextDrawable(backend.renderDevice) == nil)
                await release.finish(.success(()))
                await backend.context.queue.drain()
                #expect(swapchain.getNextDrawable(backend.renderDevice) != nil)
                try backend.destroyWindow(windowID)
                await backend.context.queue.drain()
            }
        #endif

        #if SAGA_METAL_NATIVE_PASS && os(macOS)
            @MainActor
            @Test
            func nativeSubmissionKeepsResourcesUntilMetalCompletes() async throws {
                let device = try MetalBackend.makeDevice()
                let context = SAGAContext(
                    capabilities: device.capabilities,
                    supportsPresentation: false,
                    shaderOutput: .msl,
                    debugErrors: false,
                    makeDevice: { try await Device.make(backend: device) }
                )
                let event = try #require(device.metalDevice.makeSharedEvent())
                defer {
                    if event.signaledValue == 0 {
                        event.signaledValue = 1
                    }
                }

                let committed = BackendCompletion()
                let bridgeAdvanced = BackendCompletion()
                let resourceReleased = BackendCompletion()
                let metalFinished = BackendCompletion()
                let observedRetirement = BackendCompletion()
                let outcomes = Mutex<[Bool]>([])
                let gpuFinishedAtRelease = Mutex(false)
                let pass = NativePass.onMainActor(label: "Hold GPU retirement", uses: []) { context in
                    let metal = try #require(context as? MetalNativePassContext)
                    metal.commandBuffer.encodeWaitForEvent(event, value: 1)
                    metal.commandBuffer.encodeSignalEvent(event, value: 2)
                    metal.commandBuffer.addCompletedHandler { command in
                        let result: Result<Void, GPUError> = command.status == .completed
                            ? .success(())
                            : .failure(.validation("Metal did not complete the native pass"))
                        Task { await metalFinished.finish(result) }
                    }
                    metal.addCommittedHandler { Task { await committed.finish(.success(())) } }
                }

                let commands = SAGACommandBuffer(context: context)
                commands.append { .native(pass) }
                commands.observeSubmissionResult { success in
                    outcomes.withLock { $0.append(success && event.signaledValue == 2) }
                    Task { await observedRetirement.finish(.success(())) }
                }
                weak var resource: RetainedResourceProbe?
                do {
                    let probe = RetainedResourceProbe {
                        gpuFinishedAtRelease.withLock { $0 = event.signaledValue == 2 }
                        Task { await resourceReleased.finish(.success(())) }
                    }
                    resource = probe
                    commands.retainUntilRetired(probe)
                }
                commands.commit()
                context.queue.enqueueCleanup { await bridgeAdvanced.finish(.success(())) }

                try await committed.wait(timeout: .seconds(5))
                try await bridgeAdvanced.wait(timeout: .seconds(5))
                #expect(event.signaledValue == 0)
                #expect(resource != nil)
                #expect(outcomes.withLock { $0 }.isEmpty)

                event.signaledValue = 1
                try await resourceReleased.wait(timeout: .seconds(5))
                try await metalFinished.wait(timeout: .seconds(5))
                try await observedRetirement.wait(timeout: .seconds(5))
                #expect(outcomes.withLock { $0 } == [true], "Observation must report success only after Metal retirement.")
                #expect(gpuFinishedAtRelease.withLock { $0 })
                #expect(context.errorLog.all.isEmpty)
            }
        #endif

        private static func unavailableContext() throws -> SAGAContext {
            SAGAContext(
                capabilities: try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64),
                supportsPresentation: true,
                shaderOutput: .msl,
                debugErrors: false,
                makeDevice: { throw GPUError.adapterUnavailable }
            )
        }

        @Test(arguments: [false, true])
        func completionWaitsForDeviceRetirement(emptyFence: Bool) async throws {
            let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
            let backend = HeldSubmissionBackend(capabilities: capabilities)
            let context = SAGAContext(
                capabilities: capabilities,
                supportsPresentation: false,
                shaderOutput: .msl,
                debugErrors: false,
                makeDevice: { try await Device.make(backend: backend) }
            )
            let slot = context.createBuffer(.init(size: 4, usage: .copyDestination))
            let commands = SAGACommandBuffer(context: context)
            commands.append { .writeBytes(buffer: try slot.get(), offset: 0, bytes: [1, 2, 3, 4]) }
            let fence = emptyFence ? SAGACommandBuffer(context: context) : commands
            let callbacksSawRetirement = Mutex<[Bool]>([])
            fence.addCompletedHandler {
                callbacksSawRetirement.withLock { $0.append(backend.isRetired) }
            }
            fence.addCompletedTimingHandler { _ in
                callbacksSawRetirement.withLock { $0.append(backend.isRetired) }
            }
            commands.commit()
            if emptyFence {
                fence.commit()
            }

            try await backend.started.wait(timeout: .seconds(2))
            // Give the adapter an opportunity to dispatch an early callback while the backend is held.
            try await Task.sleep(for: .milliseconds(150))
            await backend.release.finish(.success(()))
            await context.queue.drain()

            #expect(callbacksSawRetirement.withLock { $0 } == [true, true], "Callbacks must observe completed device work")
            #expect(context.errorLog.all.isEmpty)
        }

        #if os(Windows)
            @MainActor
            @Test(arguments: WindowSchedule.allCases)
            func prepareBackpressuresOnlyAnUncappedPlayer(_ schedule: WindowSchedule) async throws {
                let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
                let backend = HeldSubmissionBackend(capabilities: capabilities)
                let context = SAGAContext(
                    capabilities: capabilities,
                    supportsPresentation: true,
                    shaderOutput: .spirv,
                    debugErrors: false,
                    makeDevice: { try await Device.make(backend: backend) }
                )
                let size = SizeInt(width: 16, height: 16)
                let primary = WindowID()
                let window = SAGAWindow(
                    context: context,
                    windowId: primary,
                    size: size,
                    scaleFactor: 1,
                    pixelFormat: .bgra8,
                    limitsQueuedPresentations: true
                )
                switch schedule {
                case .synchronized: window.setPresentationMode(.synchronized)
                case .synchronizedLatest: window.setPresentationMode(.synchronizedLatest)
                default: window.setPresentationMode(.uncapped)
                }
                // Use a private window list and the production SAGA swapchain.
                // No global renderer, display or driver is needed for this test.
                let host = HeadlessRenderBackend()
                try host.createWindow(primary, for: PacingSurface(), size: size)
                if schedule == .multiple {
                    try host.createWindow(WindowID(), for: PacingSurface(), size: size)
                }
                let device = SAGARenderDevice(context: context)
                let provider = PacingWindowProvider(window)
                device.windows = provider
                defer { withExtendedLifetime(provider) {} }
                let surfaces = WindowSurfaces(
                    windows: [:],
                    allowsWindowRendering: true,
                    allowedWindowIDs: schedule == .embedded ? [primary] : nil
                )
                let render = World(name: "Window preparation")
                render.setSchedulers([.prepare])
                render.insertResource(RenderEngineHandler(renderEngine: RenderEngine(renderBackend: host)))
                render.insertResource(RenderDeviceHandler(renderDevice: device))
                let ref: WindowRef = schedule == .nonPrimary ? .windowId(primary) : .primary
                if schedule != .nonPrimary {
                    render.insertResource(PrimaryWindowId(windowId: primary))
                }
                render.insertResource(surfaces)
                render.addSystem(CreateWindowSurfacesSystem.self, on: .prepare)
                await render.runScheduler(.prepare)
                let drawable = try #require(surfaces.windows[ref]?.currentDrawable)
                try drawable.present()
                try await backend.started.wait(timeout: .seconds(2))
                try drawable.present()
                #expect(window.currentBackbuffer() == nil)

                // Only the standalone player should wait. Leave the second
                // present outstanding so draining the whole queue would fail.
                let retired = Mutex(false)
                let release = Task {
                    guard schedule == .player || schedule == .retiring else {
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                    if schedule == .retiring {
                        retired.withLock { $0 = true }
                        window.retire { _ in }
                    } else {
                        await backend.release.finish(.success(()))
                    }
                }
                await render.runScheduler(.prepare)
                let acquired = surfaces.windows[ref]?.currentDrawable != nil
                #expect(acquired == (schedule == .player))
                #expect(retired.withLock { $0 } == (schedule == .retiring))
                #expect(window.hasPendingPresentation)
                await release.value
                if schedule != .player { await backend.release.finish(.success(())) }
                await backend.releaseSecondPresent.finish(.success(()))
                await context.queue.drain()
                #expect(context.errorLog.all.isEmpty)
                #expect(!window.hasPendingPresentation)
            }

            enum WindowSchedule: CaseIterable, Sendable {
                case player
                case retiring
                case synchronized
                case synchronizedLatest
                case nonPrimary
                case multiple
                case embedded
            }

            @Test
            func windowPacingWaitsForTheOlderPresentWithoutBlockingQueueAcceptance() async throws {
                let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
                let backend = HeldSubmissionBackend(capabilities: capabilities)
                let context = SAGAContext(
                    capabilities: capabilities,
                    supportsPresentation: true,
                    shaderOutput: .spirv,
                    debugErrors: false,
                    makeDevice: { try await Device.make(backend: backend) }
                )
                let window = SAGAWindow(
                    context: context,
                    windowId: WindowID(),
                    size: SizeInt(width: 16, height: 16),
                    scaleFactor: 1,
                    pixelFormat: .bgra8,
                    limitsQueuedPresentations: true
                )
                let backbuffer = try #require(window.currentBackbuffer())
                window.present(backbuffer)
                // A single outstanding present leaves room to prepare the next frame.
                let first = Task {
                    await window.pacePendingPresentation()
                }
                let bridgeAdvanced = BackendCompletion()
                context.queue.enqueueCleanup {
                    #expect(await first.value)
                    await bridgeAdvanced.finish(.success(()))
                }

                do {
                    try await backend.started.wait(timeout: .seconds(2))
                    try await bridgeAdvanced.wait(timeout: .seconds(2))
                } catch {
                    await backend.release.finish(.success(()))
                    await context.queue.drain()
                    throw error
                }

                window.present(backbuffer)
                #expect(window.currentBackbuffer() == nil)
                let ready = Mutex(false)
                let pacingResumed = BackendCompletion()
                let pacing = Task {
                    #expect(await window.pacePendingPresentation())
                    ready.withLock { $0 = true }
                    await pacingResumed.finish(.success(()))
                }
                try? await Task.sleep(for: .milliseconds(50))
                #expect(window.hasPendingPresentation)
                #expect(!ready.withLock { $0 })

                // The first native present was skipped after both frames had already been enqueued.
                window.updatePresentationRetry(true)
                await backend.release.finish(.success(()))
                do {
                    try await pacingResumed.wait(timeout: .seconds(2))
                    #expect(window.hasPendingPresentation, "Only the first present should have retired")
                    #expect(window.currentBackbuffer() != nil)
                } catch {
                    await backend.releaseSecondPresent.finish(.success(()))
                    await context.queue.drain()
                    throw error
                }
                window.updatePresentationRetry(false)
                await backend.releaseSecondPresent.finish(.success(()))
                await context.queue.drain()
                await pacing.value
                #expect(ready.withLock { $0 })
                #expect(!window.hasPendingPresentation)
                #expect(context.errorLog.all.isEmpty)
                window.retryPresentationIfNeeded()
                await context.queue.drain()
                #expect(backend.presentationCount == 2, "A newer successful present cancels an older retry")

                // A skipped native acquire must retry even if the UI has consumed its one redraw request.
                window.updatePresentationRetry(true)
                window.retryPresentationIfNeeded()
                await context.queue.drain()
                #expect(backend.presentationCount == 3)
                window.retryPresentationIfNeeded()
                await context.queue.drain()
                #expect(backend.presentationCount == 3)
                #expect(context.errorLog.all.isEmpty)
            }

            @Test(arguments: [false, true])
            func renderCompletionDoesNotBlockLaterWindowsCommands(emptyFence: Bool) async throws {
                let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
                let backend = HeldSubmissionBackend(capabilities: capabilities)
                let context = SAGAContext(
                    capabilities: capabilities,
                    supportsPresentation: false,
                    shaderOutput: .spirv,
                    debugErrors: false,
                    makeDevice: { try await Device.make(backend: backend) }
                )
                let slot = context.createBuffer(.init(size: 4, usage: .copyDestination))
                let commands = SAGACommandBuffer(context: context)
                commands.append { .writeBytes(buffer: try slot.get(), offset: 0, bytes: [1, 2, 3, 4]) }
                let fence = emptyFence ? SAGACommandBuffer(context: context) : commands
                let outcomes = Mutex<[Bool]>([])
                fence.addCompletedHandler { outcomes.withLock { $0.append(backend.isRetired) } }
                commands.commit()
                if emptyFence { fence.commit() }

                let bridgeAdvanced = BackendCompletion()
                context.queue.enqueueCleanup { await bridgeAdvanced.finish(.success(())) }

                do {
                    try await backend.started.wait(timeout: .seconds(2))
                    try await bridgeAdvanced.wait(timeout: .seconds(1))
                    #expect(outcomes.withLock { $0 }.isEmpty)
                } catch {
                    await backend.release.finish(.success(()))
                    await context.queue.drain()
                    throw error
                }
                await backend.release.finish(.success(()))
                await context.queue.drain()
                #expect(outcomes.withLock { $0 } == [true])
                #expect(context.errorLog.all.isEmpty)
            }
        #endif

        @Test
        func retainedResourcesDoNotDelayQueueAcceptance() async throws {
            let capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
            let backend = HeldSubmissionBackend(capabilities: capabilities)
            let context = SAGAContext(
                capabilities: capabilities,
                supportsPresentation: false,
                shaderOutput: .msl,
                debugErrors: false,
                makeDevice: { try await Device.make(backend: backend) }
            )
            let slot = context.createBuffer(.init(size: 4, usage: .copyDestination))
            let commands = SAGACommandBuffer(context: context)
            commands.append { .writeBytes(buffer: try slot.get(), offset: 0, bytes: [1, 2, 3, 4]) }
            let deallocated = BackendCompletion()
            let releasedAfterRetirement = Mutex(false)
            weak var resource: RetainedResourceProbe?
            do {
                let probe = RetainedResourceProbe {
                    releasedAfterRetirement.withLock { $0 = backend.isRetired }
                    Task { await deallocated.finish(.success(())) }
                }
                resource = probe
                commands.retainUntilRetired(probe)
            }
            commands.commit()
            let bridgeAdvanced = BackendCompletion()
            context.queue.enqueueCleanup { await bridgeAdvanced.finish(.success(())) }

            do {
                try await backend.started.wait(timeout: .seconds(2))
                try await bridgeAdvanced.wait(timeout: .seconds(2))
                #expect(resource != nil)
                #expect(!backend.isRetired)
            } catch {
                await backend.release.finish(.success(()))
                throw error
            }
            await backend.release.finish(.success(()))
            try await deallocated.wait(timeout: .seconds(2))
            #expect(releasedAfterRetirement.withLock { $0 })
        }
    }

    #if os(Windows)
        @MainActor
        private struct PacingSurface: RenderSurface {
            let scaleFactor: Float = 1
            let prefferedPixelFormat: AdaRender.PixelFormat = .bgra8
        }

        private final class PacingWindowProvider: SAGAWindowProvider {
            let primary: SAGAWindow

            init(_ primary: SAGAWindow) {
                self.primary = primary
            }

            func window(for id: WindowID) -> SAGAWindow? {
                id == primary.windowId ? primary : nil
            }
        }
    #endif

    private final class RetainedResourceProbe: Sendable {
        private let onRelease: @Sendable () -> Void

        init(onRelease: @escaping @Sendable () -> Void) {
            self.onRelease = onRelease
        }

        deinit {
            onRelease()
        }
    }

    private final class HeldSubmissionBackend: PresentationBackendDevice {
        let capabilities: DeviceCapabilities
        let supportsPresentation = true
        let started = BackendCompletion()
        let release = BackendCompletion()
        let releaseSecondPresent = BackendCompletion()
        private let retired = Mutex(false)
        private let presentations = Mutex(0)

        var isRetired: Bool { retired.withLock { $0 } }

        #if os(Windows)
            var presentationCount: Int { presentations.withLock { $0 } }
        #endif

        init(capabilities: DeviceCapabilities) {
            self.capabilities = capabilities
        }

        func allocateBuffer(id: ResourceID, descriptor: BufferDescriptor) async throws {}
        func destroyBuffer(id: ResourceID) async {}
        func submit(_ submission: Submission) async throws {}
        func allocateTexture(id: ResourceID, descriptor: SAGATypes.TextureDescriptor) async throws {}
        func destroyTexture(id: ResourceID) async {}
        func allocateRenderPipeline(_ pipeline: SAGATypes.RenderPipeline, vertex: RenderStageArtifact, fragment: RenderStageArtifact) async throws {}
        func destroyRenderPipeline(id: ResourceID) async {}

        func present(_ submission: Submission, source: ResourceID) async throws {
            let number = presentations.withLock { count in
                count += 1
                return count
            }
            // Each completion is single-use. A retry is a new presentation
            // and must never consume the second slot's completion again.
            if number == 1 {
                await started.finish(.success(()))
                try await release.wait(timeout: .seconds(5))
            } else if number == 2 {
                try await releaseSecondPresent.wait(timeout: .seconds(5))
            }
        }

        func submitCommands(_ submission: Submission, commands: [BufferCommand]) async throws -> [[UInt32]] {
            await started.finish(.success(()))
            try await release.wait(timeout: .seconds(5))
            retired.withLock { $0 = true }
            return []
        }
    }
#endif
