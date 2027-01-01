//
//  CameraPlugin.swift
//  AdaEngine
//
//  Created by v.prusakov on 2/19/23.
//

import AdaApp
import AdaAssets
import AdaECS
import AdaTransform
import AdaUtils
import Math

public struct CameraPlugin: Plugin, DeferredRenderSnapshotPlugin {
    public init() {}

    public func setup(in app: AppWorlds) {
        DisplayLayout.registerRuntimeType()
        if app.main.getResource(DisplayLayout.self) == nil {
            app.main.insertResource(DisplayLayout.standard(size: Size(width: 1, height: 1)))
        }
        app.addSystem(WindowDisplayLayoutSystem.self, on: .preUpdate)
        Camera.registerComponent()
        app.addSystem(CameraSystem.self, on: .preUpdate)

        guard let renderWorld = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }

        renderWorld
            .insertResource(ExtractedCameraRenderViewTargets())
            .addSystem(ExtractCameraSystem.self, on: .extract)
            .addSystem(ConfigurateRenderViewTargetSystem.self, on: .prepare)
            .addSystem(CacheCameraRenderTargetsSystem.self, on: .postUpdate)
            .getRefResource(RenderGraph.self)
            .wrappedValue
            .addNode(CameraRenderNode())
    }
}

@Component
public struct RenderViewTarget: @unchecked Sendable {
    public var mainTexture: RenderTexture?
    public var outputTexture: RenderTexture?
    private var usesWindowDrawableAsMainTexture = false
    /// Presentation coordinates in the drawable. All earlier passes operate in local coordinates.
    package var presentationViewport: Rect?
    package var postEffectResolved: RenderTexture?
    package var postEffectOutput: RenderTexture?
    package var postEffectScene: RenderTexture?
    /// Depth-stencil target allocated lazily by render pipelines that require depth testing.
    public var depthTexture: RenderTexture?
    var retiredFrameTextures: [RetiredFrameTexture] = []

    /// Scene albedo when the 2D lighting pipeline is active; otherwise unused.
    public var sceneColorTexture: RenderTexture?
    /// Additive light accumulation (same size as ``mainTexture``).
    public var lightAccumTexture: RenderTexture?
    /// Shadow mask written before each lit pass (same size as ``mainTexture``).
    public var shadowMaskTexture: RenderTexture?

    /// Scene color written by the 3D geometry pass before environment compositing.
    public var sceneColor3DTexture: RenderTexture?
    /// View-space normal in RGB and roughness in A.
    public var normalRoughness3DTexture: RenderTexture?
    /// View-space position in RGB and metallic factor in A.
    public var viewPositionMetallic3DTexture: RenderTexture?

    /// Opaque indirect-light contribution, attenuated by transparent foreground coverage.
    public var indirectLighting3DTexture: RenderTexture?
    /// Opaque base specular BRDF response for replacing baked IBL with screen-space hits.
    public var reflectionResponse3DTexture: RenderTexture?
    /// Linear diffuse reflectance for screen-space diffuse transport. Allocated only when requested.
    public var diffuseSurface3DTexture: RenderTexture?
    public var ambientOcclusion3DRawTexture: RenderTexture?
    public var ambientOcclusion3DTexture: RenderTexture?
    public var antiAliasing3DInputTexture: RenderTexture?

    /// Temporal scene input and full-resolution resolve; UI is drawn only into mainTexture after resolve.
    public var temporalInputTexture: RenderTexture?
    public var temporalResolvedTexture: RenderTexture?
    public var temporalPresentationTexture: RenderTexture?
    public var temporalMotionTexture: RenderTexture?
    public var temporalReactiveTexture: RenderTexture?
    public var temporalOutputDepthTexture: RenderTexture?
    public var temporalJitter: Vector2 = .zero
    public var temporalPreviousViewProjection: Transform3D = .identity
    public var temporalPreviousView: Transform3D = .identity
    public var temporalReset = true
    public var temporalUpscalingActive = false
    public var irradianceGridActive = false
    /// The main pass writes the path tracer's first-hit surface: base colour into ``diffuseSurface3DTexture`` and
    /// emission into ``reflectionResponse3DTexture`` (see `Documentation/Designs/path-tracing-denoising.md`).
    public var pathTracingSurfaceActive = false
    /// This view's temporal upscaler can denoise a path-traced frame (DLSS Ray Reconstruction).
    public var rayReconstructionAvailable = false
    public var rayReconstructionSpecularHitDistanceAvailable = false

    /// Resolved pixel-perfect settings for this frame. Nil when the camera is not pixel perfect or a feature that
    /// takes precedence (temporal upscaling, foveation) is active.
    public var pixelPerfect: PixelPerfectSettings?

    /// When true, ``Main2DRenderNode`` writes albedo to ``sceneColorTexture``; lighting composite writes ``mainTexture``.
    public var lighting2DUsesDeferredTargets: Bool = false
    /// When true, the main 3D pass writes the environment geometry buffers.
    public var rendering3DUsesEnvironmentTargets: Bool = false

    public init() {}

    mutating func clearFrameOutput() {
        if usesWindowDrawableAsMainTexture {
            mainTexture = nil
            usesWindowDrawableAsMainTexture = false
        }
        outputTexture = nil
    }

    mutating func useDrawableAsMainTexture(_ drawable: RenderTexture) {
        if let mainTexture {
            retiredFrameTextures.append(contentsOf: retireFrameTextures([mainTexture]))
        }
        mainTexture = drawable
        usesWindowDrawableAsMainTexture = true
    }

    package func scheduleColorOutputCompletion(for texture: RenderTexture, on commandBuffer: any CommandBuffer) {
        guard texture === outputTexture else {
            return
        }
        if usesWindowDrawableAsMainTexture {
            texture.scheduleRenderCompletion(on: commandBuffer)
        } else {
            commandBuffer.addCompletedHandler { [texture] in
                texture.notifyRenderCompleted()
            }
        }
    }

    var cacheableCopy: Self {
        var copy = self
        copy.clearFrameOutput()
        copy.presentationViewport = nil
        // The effect node exposes its result as mainTexture to UI, including its clip and glass passes.
        if let scene = copy.postEffectScene {
            copy.mainTexture = scene
            copy.postEffectScene = nil
        }
        return copy
    }
}

struct RetiredFrameTexture: Sendable {
    var texture: RenderTexture
    var remainingFrames: Int
}

public struct ExtractedCameraRenderViewTargets: Resource {
    var targets: [Entity.ID: RenderViewTarget] = [:]
    /// Authoritative source cameras, available even while extracted proxy entities are deferred.
    package var activeCameraIDs: Set<Entity.ID> = []
    /// Source cameras that still request temporal reconstruction, including suspended offscreen views.
    package var temporalCameraIDs: Set<Entity.ID> = []
    private var drawableSamplerDevice: (any RenderDevice)?
    private var cachedDrawableSampler: (any Sampler)?

    mutating func drawableSampler(for device: any RenderDevice) -> any Sampler {
        if drawableSamplerDevice === device, let cachedDrawableSampler {
            return cachedDrawableSampler
        }
        let sampler = device.createSampler(from: SamplerDescriptor())
        drawableSamplerDevice = device
        cachedDrawableSampler = sampler
        return sampler
    }
}

@Component
public struct ExtractedCameraSource: Sendable {
    public let entityId: Entity.ID

    public init(entityId: Entity.ID) {
        self.entityId = entityId
    }
}

@System(
    dependencies: [.after("AdaRender.CreateWindowSurfacesSystem")]
)
func ConfigurateRenderViewTarget(
    _ query: Query<Ref<Camera>, Ref<RenderViewTarget>, ExtractedCameraSource, CameraRenderGraph>,
    _ surfaces: Res<WindowSurfaces>,
    _ primaryWindow: Res<PrimaryWindowId?>,
    _ renderDevice: Res<RenderDeviceHandler>,
    _ cachedViewTargets: ResMut<ExtractedCameraRenderViewTargets>
) {
    query.forEach { camera, renderViewTarget, source, graph in
        // Restore the low-resolution scene target cached before the previous temporal resolve.
        if renderViewTarget.temporalUpscalingActive {
            renderViewTarget.mainTexture = renderViewTarget.temporalInputTexture
        }
        renderViewTarget.temporalUpscalingActive = false
        renderViewTarget.rayReconstructionAvailable = false
        renderViewTarget.rayReconstructionSpecularHitDistanceAvailable = false
        renderViewTarget.temporalJitter = .zero
        renderViewTarget.pixelPerfect = nil
        // A drawable belongs to this frame only, including frames we cannot render.
        renderViewTarget.wrappedValue.clearFrameOutput()
        ageRetiredFrameTextures(renderViewTarget)
        if camera.postEffect == nil && renderViewTarget.postEffectOutput != nil {
            renderViewTarget.postEffectOutput = nil
            renderViewTarget.postEffectResolved = nil
            cachedViewTargets.targets[source.entityId] = renderViewTarget.wrappedValue.cacheableCopy
        }
        guard camera.isActive else {
            return
        }

        var outputViewport = camera.viewport.rect
        var outputSize = outputViewport.size.toSizeInt()

        guard outputSize.width > 0 && outputSize.height > 0 else {
            camera.isActive = false
            return
        }

        let scale = camera.computedData.targetScaleFactor
        let pixelPerfect = camera.pixelPerfect.flatMap { settings in
            settings.isValid && camera.temporalUpscaling == nil && camera.rasterizationRateMap == nil ? settings : nil
        }

        // A whole-surface presenter cannot safely draw a partial viewport.
        if camera.windowViewport != nil && !camera.wrappedValue.supportsPostEffect {
            camera.isActive = false
            return
        }

        // A pixel-perfect camera always renders into its own low-resolution target, even when it draws to a texture.
        if case let .texture(asset) = camera.renderTarget, camera.temporalUpscaling == nil, pixelPerfect == nil, camera.postEffect == nil {
            let outputTexture = asset.asset
            renderViewTarget.outputTexture = outputTexture
            renderViewTarget.mainTexture = outputTexture
            renderViewTarget.temporalInputTexture = nil
            renderViewTarget.temporalResolvedTexture = nil
            renderViewTarget.temporalPresentationTexture = nil
            renderViewTarget.temporalMotionTexture = nil
            renderViewTarget.temporalReactiveTexture = nil
            renderViewTarget.temporalOutputDepthTexture = nil
            renderViewTarget.retiredFrameTextures.removeAll(keepingCapacity: false)
            renderViewTarget.sceneColorTexture = nil
            renderViewTarget.lightAccumTexture = nil
            renderViewTarget.shadowMaskTexture = nil
            cachedViewTargets.targets[source.entityId] = renderViewTarget.wrappedValue.cacheableCopy
            return
        }

        if case let .window(ref) = camera.renderTarget {
            // Windows can disappear between extraction and preparation, and a
            // live window can temporarily have no drawable. Skip this extracted
            // camera for the frame; the source camera stays active for recovery.
            guard
                let surface = resolveWindowSurface(for: ref, in: surfaces.wrappedValue, primaryWindow: primaryWindow.wrappedValue),
                let swapchain = surface.swapchain,
                let drawable = surface.currentDrawable
            else {
                camera.isActive = false
                return
            }
            if camera.postEffect != nil || camera.windowViewport != nil {
                // Drawable size can change after the main world updates its viewport.
                let bounds = Rect(origin: .zero, size: drawable.texture.size.toSize())
                outputViewport = outputViewport.intersection(bounds)
                outputSize = outputViewport.size.toSizeInt()
                guard outputSize.width > 0, outputSize.height > 0 else {
                    camera.isActive = false
                    return
                }
            }
            if let effect = camera.postEffect,
                swapchain.drawablePixelFormat != .bgra8 && swapchain.drawablePixelFormat != .rgba8 {
                effect.report("Post-effects require an SDR unorm window.")
                camera.postEffect = nil
                renderViewTarget.postEffectOutput = nil
                renderViewTarget.postEffectResolved = nil
            }
            renderViewTarget.outputTexture = RenderTexture(
                gpuTexture: drawable.texture,
                sampler: cachedViewTargets.wrappedValue.drawableSampler(for: renderDevice.renderDevice),
                format: swapchain.drawablePixelFormat,
                scaleFactor: scale
            )
        }

        if case let .texture(asset) = camera.renderTarget { renderViewTarget.outputTexture = asset.asset }

        renderViewTarget.pixelPerfect = pixelPerfect
        let upscaling = unsafe camera.wrappedValue.resolvedUpscaling(default: RenderEngine.configurations.upscaling)
        let viewportSize = pixelPerfect?.resolution ?? resolveRenderSize(
            outputSize: outputSize,
            mode: camera.rasterizationRateMap != nil ? .disabled : camera.temporalUpscaling.map { .spatial(renderScale: $0.renderScale) } ?? upscaling,
            // The portable temporal method needs no vendor SDK, so it can lower the render size on every device.
            supportsSpatialUpscaling: renderDevice.renderDevice.supportsSpatialUpscaling || camera.temporalUpscaling != nil
        )
        let viewportScale = Float(viewportSize.width) / Float(outputSize.width)
        if camera.postEffect != nil || camera.windowViewport != nil {
            renderViewTarget.presentationViewport = outputViewport
        }
        camera.viewport.rect = pixelPerfect != nil || renderViewTarget.presentationViewport != nil
            ? Rect(x: 0, y: 0, width: Float(viewportSize.width), height: Float(viewportSize.height))
            : Rect(
                x: outputViewport.origin.x * viewportScale,
                y: outputViewport.origin.y * viewportScale,
                width: Float(viewportSize.width),
                height: Float(viewportSize.height)
            )
        // The low-resolution picture has one texel per art pixel; the output's scale factor does not apply to it.
        let mainScale: Float = pixelPerfect != nil ? 1 : scale

        let nativeDrawable: RenderTexture?
        if case .window = camera.renderTarget,
            graph.subgraphLabel == .camera2D || (graph.subgraphLabel == .camera3D && camera.clearFlags.contains(.solid)),
            let drawable = renderViewTarget.outputTexture,
            drawable.pixelFormat == .bgra8,
            outputViewport == Rect(origin: .zero, size: drawable.size.toSize()),
            viewportSize == drawable.size,
            upscaling == .disabled || !renderDevice.renderDevice.supportsSpatialUpscaling,
            camera.windowViewport == nil,
            camera.postEffect == nil,
            camera.temporalUpscaling == nil,
            camera.rasterizationRateMap == nil,
            pixelPerfect == nil,
            !camera.clearFlags.contains(.loadExistingColor) {
            nativeDrawable = drawable
        } else {
            nativeDrawable = nil
        }

        // A drawable never survives the frame. Use a retained attachment to
        // detect a resize, and retire temporal history before returning to SDR.
        let previous = renderViewTarget.mainTexture
        let attachment = previous ?? renderViewTarget.depthTexture ?? renderViewTarget.sceneColor3DTexture
        let resized = attachment.map { $0.size != viewportSize || $0.scaleFactor != mainScale } ?? false
        let leavingTemporal = camera.temporalUpscaling == nil
            && (renderViewTarget.temporalInputTexture != nil || (previous?.pixelFormat ?? .bgra8) != .bgra8)
        if (previous == nil && nativeDrawable == nil) || previous?.isSceneViewSurface == true || resized || leavingTemporal {
            let retiredTextures = [
                previous,
                renderViewTarget.depthTexture,
                renderViewTarget.sceneColorTexture,
                renderViewTarget.lightAccumTexture,
                renderViewTarget.shadowMaskTexture,
                renderViewTarget.sceneColor3DTexture,
                renderViewTarget.normalRoughness3DTexture,
                renderViewTarget.viewPositionMetallic3DTexture,
                renderViewTarget.indirectLighting3DTexture,
                renderViewTarget.reflectionResponse3DTexture,
                renderViewTarget.diffuseSurface3DTexture,
                renderViewTarget.ambientOcclusion3DRawTexture,
                renderViewTarget.ambientOcclusion3DTexture,
                renderViewTarget.antiAliasing3DInputTexture,
                renderViewTarget.temporalInputTexture === previous ? nil : renderViewTarget.temporalInputTexture,
                renderViewTarget.temporalResolvedTexture,
                renderViewTarget.temporalPresentationTexture,
                renderViewTarget.temporalMotionTexture,
                renderViewTarget.temporalReactiveTexture,
                renderViewTarget.temporalOutputDepthTexture,
            ]
            .compactMap { $0 }
            renderViewTarget.retiredFrameTextures.append(contentsOf: retireFrameTextures(retiredTextures))
            let maxRetainedTextures = unsafe RenderEngine.configurations.maxFramesInFlight * max(1, retiredTextures.count)
            if renderViewTarget.retiredFrameTextures.count > maxRetainedTextures {
                renderViewTarget.retiredFrameTextures.removeFirst(
                    renderViewTarget.retiredFrameTextures.count - maxRetainedTextures
                )
            }
            renderViewTarget.mainTexture = nil
            renderViewTarget.depthTexture = nil
            renderViewTarget.sceneColorTexture = nil
            renderViewTarget.lightAccumTexture = nil
            renderViewTarget.shadowMaskTexture = nil
            renderViewTarget.sceneColor3DTexture = nil
            renderViewTarget.normalRoughness3DTexture = nil
            renderViewTarget.viewPositionMetallic3DTexture = nil
            renderViewTarget.indirectLighting3DTexture = nil
            renderViewTarget.reflectionResponse3DTexture = nil
            renderViewTarget.diffuseSurface3DTexture = nil
            renderViewTarget.ambientOcclusion3DRawTexture = nil
            renderViewTarget.ambientOcclusion3DTexture = nil
            renderViewTarget.antiAliasing3DInputTexture = nil
            renderViewTarget.temporalInputTexture = nil
            renderViewTarget.temporalResolvedTexture = nil
            renderViewTarget.temporalPresentationTexture = nil
            renderViewTarget.temporalMotionTexture = nil
            renderViewTarget.temporalReactiveTexture = nil
            renderViewTarget.temporalOutputDepthTexture = nil
        }

        if let nativeDrawable {
            // The final composite or antialiasing pass writes the drawable.
            // UpscaleNode skips identical targets.
            renderViewTarget.wrappedValue.useDrawableAsMainTexture(nativeDrawable)
        } else if renderViewTarget.mainTexture == nil {
            renderViewTarget.mainTexture = RenderTexture(
                size: viewportSize,
                scaleFactor: mainScale,
                format: .bgra8,
                debugLabel: "Camera Main Texture",
                usage: camera.temporalUpscaling != nil ? [.renderTarget, .read, .write] : [.renderTarget, .read],
                usesPrivateStorage: camera.temporalUpscaling != nil
            )
        }

        if camera.postEffect != nil {
            renderViewTarget.postEffectOutput = effectTexture(
                reusing: renderViewTarget.postEffectOutput, size: outputSize, scale: scale, resolve: false
            )
            renderViewTarget.postEffectResolved = viewportSize == outputSize ? nil : effectTexture(
                reusing: renderViewTarget.postEffectResolved, size: outputSize, scale: scale, resolve: true
            )
        }

        cachedViewTargets.targets[source.entityId] = renderViewTarget.wrappedValue.cacheableCopy
    }
}

private func effectTexture(reusing texture: RenderTexture?, size: SizeInt, scale: Float, resolve: Bool) -> RenderTexture {
    if let texture, texture.size == size, texture.scaleFactor == scale {
        return texture
    }
    return RenderTexture(
        size: size,
        scaleFactor: scale,
        format: .bgra8,
        debugLabel: resolve ? "Camera Resolved Scene" : "Camera Effect Output",
        usage: resolve ? [.renderTarget, .read, .write] : [.renderTarget, .read],
        usesPrivateStorage: resolve
    )
}

func resolveRenderSize(
    outputSize: SizeInt,
    mode: RenderUpscalingMode,
    supportsSpatialUpscaling: Bool
) -> SizeInt {
    guard supportsSpatialUpscaling, case let .spatial(requestedScale) = mode else {
        return outputSize
    }

    guard requestedScale.isFinite else {
        return outputSize
    }
    let renderScale = min(max(requestedScale, 0.5), 1)
    return SizeInt(
        width: max(1, Int((Float(outputSize.width) * renderScale).rounded(.up))),
        height: max(1, Int((Float(outputSize.height) * renderScale).rounded(.up)))
    )
}

private func retireFrameTextures(_ textures: [RenderTexture]) -> [RetiredFrameTexture] {
    let remainingFrames = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
    return textures.map {
        RetiredFrameTexture(texture: $0, remainingFrames: remainingFrames)
    }
}

private func ageRetiredFrameTextures(_ renderViewTarget: Ref<RenderViewTarget>) {
    guard !renderViewTarget.retiredFrameTextures.isEmpty else {
        return
    }

    for index in renderViewTarget.retiredFrameTextures.indices {
        renderViewTarget.retiredFrameTextures[index].remainingFrames -= 1
    }
    renderViewTarget.retiredFrameTextures.removeAll { $0.remainingFrames <= 0 }
}

func resolveWindowSurface(
    for ref: WindowRef,
    in surfaces: WindowSurfaces,
    primaryWindow: PrimaryWindowId?
) -> WindowSurface? {
    let windows: SparseSet<WindowRef, WindowSurface> = surfaces.windows
    if let surface = windows[ref] {
        return surface
    }

    guard
        case let .windowId(windowId) = ref,
        primaryWindow?.windowId == windowId
    else {
        return nil
    }

    return windows[.primary]
}

struct CameraRenderNode: RenderNode {
    @Query<Entity, Camera, CameraRenderGraph>
    private var query

    func update(from world: World) {
        query.update(from: world)
    }

    func execute(context: inout Context, renderContext _: RenderContext) async -> [RenderSlotValue] {
        query.forEach { entity, camera, renderSubGraph in
            guard camera.isActive else {
                return
            }

            context.runSubgraph(
                renderSubGraph.subgraphLabel,
                inputs: [
                    RenderSlotValue(name: renderSubGraph.inputSlot, value: .entity(entity))
                ],
                viewEntity: entity
            )
        }
        return []
    }
}

extension RenderNodeLabel {
    package static var cameraRender: Self { CameraRenderNode.name }
}

extension RenderGraph.Label {
    package static let camera2D: RenderGraph.Label = "Scene 2D Render Graph"
    package static let camera3D: RenderGraph.Label = "Scene 3D Render Graph"
}

@Component
public struct CameraRenderGraph {
    public let subgraphLabel: RenderGraph.Label
    public let inputSlot: RenderSlot.Label

    public init(subgraphLabel: RenderGraph.Label, inputSlot: RenderSlot.Label) {
        self.subgraphLabel = subgraphLabel
        self.inputSlot = inputSlot
    }
}

@System
@inline(__always)
public func ExtractCamera(
    _: World,
    _ commands: Commands,
    _ surfaces: Res<WindowSurfaces>,
    _ cachedViewTargets: ResMut<ExtractedCameraRenderViewTargets>,
    _ query: Extract<
        Query<
            Entity,
            Camera,
            Transform,
            VisibleEntities,
            GlobalViewUniform,
            CameraRenderGraph
        >
    >
) {
    var activeCameraIds = Set<Entity.ID>()
    var temporalCameraIds = Set<Entity.ID>()

    query.wrappedValue.forEach { entity, camera, transform, visibleEntities, uniform, graph in
        // A SceneView may temporarily target its window when the display ring is full.
        // The source camera is still alive: keep its render targets and temporal history.
        activeCameraIds.insert(entity.id)
        if camera.isActive, camera.temporalUpscaling != nil, camera.rasterizationRateMap == nil {
            temporalCameraIds.insert(entity.id)
        }
        // Embedded scenes render into textures. Authored window cameras belong
        // to the game and have no native surface in this render world.
        if case .window = camera.renderTarget, !surfaces.allowsWindowRendering {
            return
        }
        let renderViewTarget = cachedViewTargets.targets[entity.id]?.cacheableCopy ?? RenderViewTarget()
        var extracted = camera
        if let effect = camera.postEffect {
            if graph.subgraphLabel == .camera2D && camera.supportsPostEffect {
                extracted.postEffect = effect.snapshot()
            } else {
                effect.report("Post-effects require a window-backed 2D camera without Pixel Perfect, temporal upscaling or rate mapping.")
                extracted.postEffect = nil
            }
        }
        let frameCamera = extracted
        commands.spawn("ExtractedCameraEntity") {
            frameCamera
            transform
            visibleEntities
            uniform
            renderViewTarget
            ExtractedCameraSource(entityId: entity.id)
            graph
        }
    }

    cachedViewTargets.targets = cachedViewTargets.targets.filter { activeCameraIds.contains($0.key) }
    cachedViewTargets.activeCameraIDs = activeCameraIds
    cachedViewTargets.temporalCameraIDs = temporalCameraIds
}

// Preserve targets after the 3D preparation systems have allocated their geometry buffers.
@System
func CacheCameraRenderTargets(
    _ query: Query<RenderViewTarget, ExtractedCameraSource>,
    _ cached: ResMut<ExtractedCameraRenderViewTargets>
) {
    query.forEach { target, source in
        cached.targets[source.entityId] = target.cacheableCopy
    }
}
