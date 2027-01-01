@_spi(Internal) import AdaECS
@_spi(Internal) @testable import AdaRender
import AdaTransform
import AdaUtils
import AdaUtilsTesting
import Foundation
import Math
import Testing

@Suite("Camera target availability", .serialized, .environments {
    $0.ecs.useSystemDependencies = false
})
struct CameraTargetAvailabilityTests {
    @Test("Full-window cameras use only the current drawable", arguments: [RenderGraph.Label.camera2D, .camera3D])
    @MainActor
    func nativeWindowCameraUsesDrawable(graph: RenderGraph.Label) async throws {
        let fixture = try Fixture(camera: Camera(), graph: graph)
        let device = unsafe RenderEngine.shared.renderDevice
        let swapchain = try #require(await device.createSwapchain(from: RID()))
        let backbuffer = RenderTexture(size: [16, 16], scaleFactor: 1, format: .bgra8)
        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: TestDrawable(renderTexture: backbuffer))

        let first = try await fixture.prepareFrame()
        let firstTarget = try #require(first.components[RenderViewTarget.self])
        let firstOutput = try #require(firstTarget.outputTexture)
        #expect(firstTarget.mainTexture === firstOutput, "A native window camera submitted an unnecessary fullscreen copy")
        #expect(firstOutput.gpuTexture === backbuffer.gpuTexture)
        await fixture.render.runScheduler(.postUpdate)
        let cached = try #require(fixture.cache.targets[fixture.source.id])
        #expect(cached.mainTexture == nil)
        #expect(cached.outputTexture == nil)

        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: nil)
        let unavailable = try await fixture.prepareFrame()
        #expect(unavailable.components[RenderViewTarget.self]?.mainTexture == nil)
        #expect(unavailable.components[Camera.self]?.isActive == false)

        let nextBackbuffer = RenderTexture(size: [16, 16], scaleFactor: 1, format: .bgra8)
        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: TestDrawable(renderTexture: nextBackbuffer))
        let next = try await fixture.prepareFrame()
        let nextTarget = try #require(next.components[RenderViewTarget.self])
        let nextOutput = try #require(nextTarget.outputTexture)
        #expect(nextTarget.mainTexture === nextOutput)
        #expect(nextOutput.gpuTexture === nextBackbuffer.gpuTexture)
        #expect(nextOutput !== firstOutput)
    }

    @Test("A 3D camera keeps its intermediate when needed and retires it on return to a full window")
    @MainActor
    func native3DWindowRestoresDirectOutput() async throws {
        var camera = Camera()
        camera.clearFlags = .loadExistingColor
        let fixture = try Fixture(camera: camera, graph: .camera3D)
        let device = unsafe RenderEngine.shared.renderDevice
        let swapchain = try #require(await device.createSwapchain(from: RID()))
        let backbuffer = RenderTexture(size: [16, 16], scaleFactor: 1, format: .bgra8)
        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: TestDrawable(renderTexture: backbuffer))

        let loading = try await fixture.prepareFrame()
        let target = try #require(loading.components[RenderViewTarget.self])
        let intermediate = try #require(target.mainTexture)
        #expect(intermediate !== target.outputTexture)
        let depth = RenderTexture(size: backbuffer.size, scaleFactor: 1, format: .depth_32f_stencil8)
        var withDepth = target
        withDepth.depthTexture = depth
        loading.components[RenderViewTarget.self] = withDepth
        await fixture.render.runScheduler(.postUpdate)

        camera = try #require(fixture.source.components[Camera.self])
        camera.clearFlags = .solid
        fixture.source.components[Camera.self] = camera
        let direct = try await fixture.prepareFrame()
        let frame = try #require(direct.components[RenderViewTarget.self])
        #expect(frame.mainTexture === frame.outputTexture)
        #expect(frame.depthTexture === depth)
        #expect(frame.retiredFrameTextures.contains { $0.texture === intermediate })
        await fixture.render.runScheduler(.postUpdate)
        let cached = try #require(fixture.cache.targets[fixture.source.id])
        #expect(cached.mainTexture == nil)
        #expect(cached.depthTexture === depth)

        camera.temporalUpscalingEnabled = true
        fixture.source.components[Camera.self] = camera
        let temporal = try await fixture.prepareFrame()
        let scaled = try #require(temporal.components[RenderViewTarget.self])
        #expect(scaled.mainTexture != nil)
        #expect(scaled.mainTexture !== scaled.outputTexture)
    }

    @Test("Switching off temporal upscaling retires the attachments once, including on resize")
    @MainActor
    func native3DWindowRetiresAttachments() async throws {
        var camera = Camera()
        camera.temporalUpscalingEnabled = true
        let fixture = try Fixture(camera: camera, graph: .camera3D)
        let device = unsafe RenderEngine.shared.renderDevice
        let swapchain = try #require(await device.createSwapchain(from: RID()))
        func supplyWindow(size: SizeInt) {
            let buffer = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
            fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: TestDrawable(renderTexture: buffer))
        }
        supplyWindow(size: [16, 16])
        let first = try await fixture.prepareFrame()
        var temporal = try #require(first.components[RenderViewTarget.self])
        let textures = (0..<6).map { _ in RenderTexture(size: [16, 16], scaleFactor: 1, format: .rgba_16f) }
        temporal.temporalUpscalingActive = true
        temporal.temporalInputTexture = textures[0]
        temporal.temporalResolvedTexture = textures[1]
        temporal.temporalPresentationTexture = textures[2]
        temporal.temporalMotionTexture = textures[3]
        temporal.temporalReactiveTexture = textures[4]
        temporal.temporalOutputDepthTexture = textures[5]
        temporal.mainTexture = textures[2]
        first.components[RenderViewTarget.self] = temporal
        await fixture.render.runScheduler(.postUpdate)

        camera = try #require(fixture.source.components[Camera.self])
        camera.temporalUpscalingEnabled = false
        fixture.source.components[Camera.self] = camera
        let second = try await fixture.prepareFrame()
        var native = try #require(second.components[RenderViewTarget.self])
        #expect(native.mainTexture === native.outputTexture)
        for texture in textures {
            #expect(native.retiredFrameTextures.count { $0.texture === texture } == 1, "Retire every temporal attachment once")
        }
        let depth = RenderTexture(size: [16, 16], scaleFactor: 1, format: .depth_32f_stencil8)
        let color = RenderTexture(size: [16, 16], scaleFactor: 1, format: .rgba_16f)
        native.depthTexture = depth
        native.sceneColor3DTexture = color
        second.components[RenderViewTarget.self] = native
        await fixture.render.runScheduler(.postUpdate)
        let cached = try #require(fixture.cache.targets[fixture.source.id])
        #expect(cached.temporalInputTexture == nil)
        #expect(cached.temporalResolvedTexture == nil)
        #expect(cached.temporalPresentationTexture == nil)
        #expect(cached.temporalMotionTexture == nil)
        #expect(cached.temporalReactiveTexture == nil)
        #expect(cached.temporalOutputDepthTexture == nil)

        supplyWindow(size: [32, 32])
        camera.viewport.rect = Rect(x: 0, y: 0, width: 32, height: 32)
        fixture.source.components[Camera.self] = camera
        let resized = try await fixture.prepareFrame()
        let frame = try #require(resized.components[RenderViewTarget.self])
        #expect(frame.mainTexture === frame.outputTexture)
        #expect(frame.depthTexture == nil)
        #expect(frame.sceneColor3DTexture == nil)
        #expect(frame.retiredFrameTextures.contains { $0.texture === depth })
        #expect(frame.retiredFrameTextures.contains { $0.texture === color })
    }

    @Test("2D viewport composition, scaling, and post-effects keep their intermediate targets")
    @MainActor
    func windowCameraIntermediateTargets() async throws {
        let fixture = try Fixture(camera: Camera(), graph: .camera2D)
        let device = unsafe RenderEngine.shared.renderDevice
        let swapchain = try #require(await device.createSwapchain(from: RID()))
        let backbuffer = RenderTexture(size: [16, 16], scaleFactor: 1, format: .bgra8)
        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: TestDrawable(renderTexture: backbuffer))

        var camera = try #require(fixture.source.components[Camera.self])
        camera.windowViewport = Rect(x: 4, y: 4, width: 8, height: 8)
        camera.viewport.rect = try #require(camera.windowViewport)
        fixture.source.components[Camera.self] = camera
        let partial = try await fixture.prepareFrame()
        let partialTarget = try #require(partial.components[RenderViewTarget.self])
        #expect(partialTarget.mainTexture !== partialTarget.outputTexture)
        #expect(partialTarget.mainTexture?.size == SizeInt(width: 8, height: 8))
        #expect(partialTarget.presentationViewport == camera.windowViewport)

        camera.windowViewport = nil
        camera.viewport.rect = Rect(x: 0, y: 0, width: 16, height: 16)
        camera.pixelPerfect = PixelPerfectSettings(resolution: [8, 8])
        fixture.source.components[Camera.self] = camera
        let scaled = try await fixture.prepareFrame()
        let scaledTarget = try #require(scaled.components[RenderViewTarget.self])
        #expect(scaledTarget.mainTexture !== scaledTarget.outputTexture)
        #expect(scaledTarget.mainTexture?.size == SizeInt(width: 8, height: 8))
        #expect(scaledTarget.pixelPerfect == camera.pixelPerfect)

        camera.pixelPerfect = nil
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let effectData = try Data(contentsOf: root.appendingPathComponent("Examples/CanvasShaders/GameAssets/grayscale.cameraeffect"))
        try camera.setPostEffect(CameraPostEffect(data: effectData))
        fixture.source.components[Camera.self] = camera
        let effected = try await fixture.prepareFrame()
        let effectedTarget = try #require(effected.components[RenderViewTarget.self])
        #expect(effectedTarget.mainTexture !== effectedTarget.outputTexture)
        #expect(effectedTarget.postEffectOutput != nil)
    }

    @Test("Drawable samplers are reused only on their owning device")
    func drawableSamplerDeviceReplacement() {
        let backend = HeadlessRenderBackend()
        let firstDevice = backend.createLocalRenderDevice()
        let secondDevice = backend.createLocalRenderDevice()
        var cache = ExtractedCameraRenderViewTargets()
        let first = cache.drawableSampler(for: firstDevice)
        #expect(cache.drawableSampler(for: firstDevice) === first)
        let second = cache.drawableSampler(for: secondDevice)
        #expect(second !== first)
        #expect(cache.drawableSampler(for: secondDevice) === second)
        #expect(first.descriptor == second.descriptor)
    }

    @Test("Missing windows skip repeated frames without allocating render targets")
    @MainActor
    func missingWindowSkipsFrames() async throws {
        let fixture = try Fixture(camera: Camera(window: .windowId(RID())))
        for _ in 0..<3 {
            let extracted = try await fixture.prepareFrame()
            #expect(extracted.components[Camera.self]?.isActive == false)
            #expect(extracted.components[RenderViewTarget.self]?.mainTexture == nil)
            #expect(extracted.components[RenderViewTarget.self]?.outputTexture == nil)
            #expect(fixture.source.components[Camera.self]?.isActive == true)
        }
        #expect(fixture.cache.targets.isEmpty)
    }

    @Test("Drawable loss skips rendering and a new frame resumes with cached textures")
    @MainActor
    func drawableLossAndRecovery() async throws {
        let fixture = try Fixture(camera: Camera())
        let device = unsafe RenderEngine.shared.renderDevice
        let swapchain = try #require(await device.createSwapchain(from: RID()))
        let output = RenderTexture(size: SizeInt(width: 16, height: 16), scaleFactor: 1, format: .bgra8)
        fixture.surfaces.windows[.primary] = WindowSurface(
            swapchain: swapchain,
            currentDrawable: TestDrawable(renderTexture: output)
        )
        let first = try await fixture.prepareFrame()
        let mainTexture = try #require(first.components[RenderViewTarget.self]?.mainTexture)
        let initialOutput = try #require(first.components[RenderViewTarget.self]?.outputTexture)
        #expect(first.components[Camera.self]?.isActive == true)
        #expect(first.components[RenderViewTarget.self]?.outputTexture != nil)

        fixture.surfaces.windows[.primary] = WindowSurface(swapchain: swapchain, currentDrawable: nil)
        let unavailable = try await fixture.prepareFrame()
        #expect(unavailable.components[Camera.self]?.isActive == false)
        #expect(unavailable.components[RenderViewTarget.self]?.outputTexture == nil)
        #expect(unavailable.components[RenderViewTarget.self]?.mainTexture === mainTexture)

        fixture.surfaces.windows.removeAll()
        let closed = try await fixture.prepareFrame()
        #expect(closed.components[Camera.self]?.isActive == false)
        #expect(closed.components[RenderViewTarget.self]?.outputTexture == nil)

        fixture.surfaces.windows[.primary] = WindowSurface(
            swapchain: swapchain,
            currentDrawable: TestDrawable(renderTexture: output)
        )
        let recovered = try await fixture.prepareFrame()
        #expect(recovered.components[Camera.self]?.isActive == true)
        #expect(recovered.components[RenderViewTarget.self]?.mainTexture === mainTexture)
        let recoveredOutput = try #require(recovered.components[RenderViewTarget.self]?.outputTexture)
        #expect(recoveredOutput !== initialOutput)
        #expect(recoveredOutput.sampler === initialOutput.sampler)
        #expect(fixture.source.components[Camera.self]?.isActive == true)
    }

    @Test("Inactive cameras do not allocate targets")
    @MainActor
    func inactiveCameraSkipsPreparation() async throws {
        var camera = Camera()
        camera.isActive = false
        let fixture = try Fixture(camera: camera)
        let extracted = try await fixture.prepareFrame()
        #expect(extracted.components[RenderViewTarget.self]?.mainTexture == nil)
        #expect(fixture.cache.targets.isEmpty)
    }

    @Test("Offscreen depth targets survive extraction without retaining the output drawable")
    @MainActor
    func offscreenTargetsAreRetained() async throws {
        try Fixture.initializeRenderer()
        let output = RenderTexture(size: SizeInt(width: 16, height: 16), scaleFactor: 1, format: .bgra8)
        let fixture = try Fixture(camera: Camera(renderTarget: output))
        let first = try await fixture.prepareFrame()
        let depth = RenderTexture(size: output.size, scaleFactor: 1, format: .depth_32f_stencil8)
        var target = try #require(first.components[RenderViewTarget.self])
        target.depthTexture = depth
        first.components[RenderViewTarget.self] = target
        await fixture.render.runScheduler(.postUpdate)
        let second = try await fixture.prepareFrame()
        #expect(second.components[RenderViewTarget.self]?.depthTexture === depth)
        #expect(second.components[RenderViewTarget.self]?.outputTexture === output)
        #expect(fixture.cache.targets[fixture.source.id]?.outputTexture == nil)
    }

    @Test("Texture cameras render without a window surface")
    @MainActor
    func textureCameraDoesNotRequireSurface() async throws {
        try Fixture.initializeRenderer()
        let texture = RenderTexture(size: SizeInt(width: 16, height: 16), scaleFactor: 1, format: .bgra8)
        let fixture = try Fixture(camera: Camera(renderTarget: texture))
        let extracted = try await fixture.prepareFrame()
        #expect(extracted.components[Camera.self]?.isActive == true)
        #expect(extracted.components[RenderViewTarget.self]?.mainTexture === texture)
        #expect(extracted.components[RenderViewTarget.self]?.outputTexture === texture)
    }
}

@MainActor
private struct Fixture {
    let main = World(name: "CameraTargetMain")
    let render = World(name: "CameraTargetRender")
    let surfaces = WindowSurfaces(windows: [:])
    let cache: Ref<ExtractedCameraRenderViewTargets>
    let source: Entity

    init(camera: Camera, graph: RenderGraph.Label = "TestCameraGraph") throws {
        try Self.initializeRenderer()
        var camera = camera
        camera.viewport = Viewport(rect: Rect(x: 0, y: 0, width: 16, height: 16))
        source = main.spawn("SourceCamera") {
            camera
            Transform()
            VisibleEntities()
            GlobalViewUniform()
            CameraRenderGraph(subgraphLabel: graph, inputSlot: "view")
        }
        main.insertResource(PrimaryWindowId(windowId: RID()))
        render.setSchedulers([.extract, .prepare, .postUpdate])
        render.insertResource(surfaces)
        render.insertResource(ExtractedCameraRenderViewTargets())
        cache = render.getRefResource(ExtractedCameraRenderViewTargets.self)
        render.insertResource(unsafe RenderDeviceHandler(renderDevice: RenderEngine.shared.renderDevice))
        render.addSystem(ExtractCameraSystem.self, on: .extract)
        render.addSystem(ConfigurateRenderViewTargetSystem.self, on: .prepare)
        render.addSystem(CacheCameraRenderTargetsSystem.self, on: .postUpdate)
    }

    static func initializeRenderer() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    func prepareFrame() async throws -> Entity {
        await RenderWorldExctractor().exctract(from: main, to: render)
        await render.runScheduler(.prepare)
        return try #require(render.getEntities().first)
    }
}

private final class TestDrawable: Drawable {
    let renderTexture: RenderTexture

    var texture: any GPUTexture { renderTexture.gpuTexture }

    init(renderTexture: RenderTexture) {
        self.renderTexture = renderTexture
    }

    func present() throws {}
}
