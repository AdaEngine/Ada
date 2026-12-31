#if os(macOS) && (SAGA_METAL || SAGA_METAL_NATIVE_PASS)
@_spi(Internal) @testable import AdaRender
import AdaUtils
import Math
import SAGABackend
import SAGACore
import SAGAShaderIR
import SAGATypes
import Synchronization
import Testing

struct SAGAWindowBackbufferTests {
    @Test
    func aFastDisplayLinkCannotQueueAThirdPendingFrame() async throws {
        let (window, backend) = try makeWindow()
        let first = try #require(window.acquireDrawable())
        try first.present()
        try await backend.started.wait(timeout: .seconds(2))
        let second = try #require(window.acquireDrawable())
        #expect(first.texture !== second.texture)
        try second.present()
        for _ in 0..<120 {
            #expect(window.acquireDrawable() == nil)
        }
        await backend.release.finish(.success(()))
        await window.context.queue.drain()
        #expect(backend.presented.count == 2)
        #expect(window.acquireDrawable() != nil)
    }

    @Test
    func queuesOutOfOrderRequestsInFIFOAndReusesTheLatestColor() async throws {
        let (window, backend) = try makeWindow()
        let first = try #require(window.acquireDrawable())
        let second = try #require(window.acquireDrawable())
        try second.present()
        await window.context.queue.drain()
        #expect(backend.presented.isEmpty, "A later ready frame cannot pass an earlier reservation.")

        try first.present()
        try await backend.started.wait(timeout: .seconds(2))
        #expect(window.acquireDrawable(preservingColor: true) == nil)
        await backend.release.finish(.success(()))
        await window.context.queue.drain()

        let firstTexture = try #require(first.texture as? SAGAGPUTexture)
        let secondTexture = try #require(second.texture as? SAGAGPUTexture)
        let expected = try [firstTexture.slot.get(), secondTexture.slot.get()]
        #expect(backend.presented == expected)
        let preserved = try #require(window.acquireDrawable(preservingColor: true))
        #expect(preserved.texture === second.texture)
    }

    @Test
    func closingAWindowLetsTheBridgeAdvanceBeforeItsPresentationRetires() async throws {
        let (window, backend) = try makeWindow()
        let first = try #require(window.acquireDrawable())
        let second = try #require(window.acquireDrawable())
        try first.present()
        try second.present()
        try await backend.started.wait(timeout: .seconds(2))

        let removed = Mutex(false)
        let advanced = BackendCompletion()
        window.retire { _ in removed.withLock { $0 = true } }
        window.context.queue.enqueueCleanup { await advanced.finish(.success(())) }
        let didAdvance: Void? = try? await advanced.wait(timeout: .seconds(1))

        #expect(didAdvance != nil, "Surface retirement must leave the bridge available to other windows.")
        #expect(!removed.withLock { $0 })
        #expect(window.acquireDrawable() == nil)
        #expect(await window.pacePendingPresentation() == false)
        await backend.release.finish(.success(()))
        await window.context.queue.drain()
        #expect(removed.withLock { $0 })
        #expect(window.context.errorLog.all.isEmpty)
    }

    private func makeWindow() throws -> (SAGAWindow, HeldPresentationBackend) {
        let backend = try HeldPresentationBackend()
        let context = SAGAContext(
            capabilities: backend.capabilities,
            supportsPresentation: true,
            shaderOutput: .msl,
            debugErrors: false,
            makeDevice: { try await Device.make(backend: backend) }
        )
        return (SAGAWindow(
            context: context,
            windowId: WindowID(),
            size: SizeInt(width: 16, height: 16),
            scaleFactor: 1,
            pixelFormat: .bgra8,
            usesBufferedPresentation: true
        ), backend)
    }
}

private final class HeldPresentationBackend: PresentationBackendDevice {
    let capabilities: DeviceCapabilities
    let supportsPresentation = true
    let started = BackendCompletion()
    let release = BackendCompletion()
    private let sources = Mutex<[ResourceID]>([])

    var presented: [ResourceID] { sources.withLock { $0 } }

    init() throws {
        capabilities = try DeviceCapabilities(maxBufferSize: 4096, maxTextureDimension2D: 64)
    }

    func allocateBuffer(id _: ResourceID, descriptor _: BufferDescriptor) async throws {}
    func destroyBuffer(id _: ResourceID) async {}
    func submit(_: Submission) async throws {}
    func submitCommands(_: Submission, commands _: [BufferCommand]) async throws -> [[UInt32]] { [] }
    func allocateTexture(id _: ResourceID, descriptor _: SAGATypes.TextureDescriptor) async throws {}
    func destroyTexture(id _: ResourceID) async {}
    func allocateRenderPipeline(_: SAGATypes.RenderPipeline, vertex _: RenderStageArtifact, fragment _: RenderStageArtifact) async throws {}
    func destroyRenderPipeline(id _: ResourceID) async {}

    func present(_: Submission, source: ResourceID) async throws {
        let isFirst = sources.withLock {
            $0.append(source)
            return $0.count == 1
        }
        if isFirst {
            await started.finish(.success(()))
            try await release.wait(timeout: .seconds(5))
        }
    }
}
#endif
