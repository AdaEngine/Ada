import AdaAssets
import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

/// Matches `Debug` in `global_illumination_debug_3d.wesl`.
struct GlobalIlluminationDebug3DUniform: Sendable {
    var inverseViewProjection: Transform3D
    var camera: Vector4
    var viewport: Vector4
    var renderViewport: Vector4
    var level0: Vector4
    var level1: Vector4
    var level2: Vector4
    var level3: Vector4
}

/// The fullscreen pipeline and per-view uniforms of ``GlobalIlluminationDebug3DRenderNode``.
struct GlobalIlluminationDebug3DPipelines: Resource {
    var uniforms = FrameUniformCache3D<GlobalIlluminationDebug3DUniform>()
    private var cached: RenderPipeline?

    mutating func pipeline(device: RenderDevice) -> RenderPipeline {
        if let cached {
            return cached
        }
        let shader = CorePipelineShaders.loadRequiredBuiltin("global_illumination_debug_3d")
        var descriptor = RenderPipelineDescriptor(
            vertex: shader.asset.requiredShader(for: .vertex),
            fragment: shader.asset.getShader(for: .fragment),
            debugName: "Global illumination debug view",
            backfaceCulling: false,
            depthPixelFormat: .none
        )
        descriptor.colorAttachments = [.init(format: .bgra8)]
        let result = device.createRenderPipeline(from: descriptor)
        cached = result
        return result
    }
}

/// Draws the camera's global illumination debug view over the final 3D image, after the last color writer.
///
/// A camera that asks for a debug view while dynamic lighting does not run keeps the ordinary image.
public struct GlobalIlluminationDebug3DRenderNode: RenderNode {
    public static let name: RenderNodeLabel = "Main3D.GlobalIlluminationDebug"

    @Query<Entity, Camera, RenderViewTarget, GlobalViewUniform, ExtractedCameraSource> private var views
    @Res<ExtractedEnvironment3D> private var environments
    @Res<SceneDistanceFieldResources3D> private var resources
    @Res<SkyVisibility3DViews> private var sky
    @Res<SurfaceCacheResources3D> private var cache
    @ResMut<GlobalIlluminationDebug3DPipelines> private var pipelines
    @Res<RenderDeviceHandler> private var device
    @Res<Render3DPerformanceMetrics?> private var metrics
    @Res<ExtractedDebugLines3D> private var overlays
    private let notifiesCompletion: Bool

    public init(notifiesCompletion: Bool = true) {
        self.notifiesCompletion = notifiesCompletion
    }

    public func update(from world: World) {
        views.update(from: world)
        _environments.update(from: world)
        _resources.update(from: world)
        _sky.update(from: world)
        _cache.update(from: world)
        _pipelines.update(from: world)
        _device.update(from: world)
        _metrics.update(from: world)
        _overlays.update(from: world)
        var activeViews: [Entity.ID] = []
        views.forEach { _, _, _, _, source in activeViews.append(source.entityId) }
        pipelines.uniforms.retainViews(activeViews)
    }

    public func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard let view = context.viewEntity else {
            return []
        }
        var submitted: CommandBuffer?
        views.forEach { entity, camera, target, uniform, source in
            guard entity == view,
                let mode = environments.environments[source.entityId]?.globalIlluminationDebugView, mode != GlobalIlluminationDebugView3D.none,
                let output = target.mainTexture
            else {
                return
            }
            // Earlier passes leave the presentation to this one, so the command is submitted even without a view to draw.
            let command = renderContext.commandQueue.makeCommandBuffer()
            command.label = "Global illumination debug view"
            draw(
                mode,
                view: source.entityId,
                camera: camera,
                target: target,
                uniform: uniform,
                output: output,
                command: command
            )
            if notifiesCompletion, !overlays.hasOverlay, let drawable = target.outputTexture, drawable === output {
                command.addCompletedHandler { [drawable] in drawable.notifyRenderCompleted() }
            }
            submitted = command
        }
        if let submitted {
            if let metrics {
                await metrics.commit(submitted)
            } else {
                submitted.commit()
            }
        }
        return []
    }

    private func draw(
        _ mode: GlobalIlluminationDebugView3D,
        view: Entity.ID,
        camera: Camera,
        target: RenderViewTarget,
        uniform: GlobalViewUniform,
        output: RenderTexture,
        command: any CommandBuffer
    ) {
        guard let field = resources.frames[view] else {
            return
        }
        // The sky visibility, indirect light and probe views show the screen probes evaluated at every half-resolution
        // pixel; the probe view has the probes marked on the indirect light.
        var visibility: Texture2D = .whiteTexture
        if mode == .skyVisibility || mode == .indirectLight || mode == .screenProbes {
            guard let evaluated = sky.latestEvaluated(view: view) else {
                return
            }
            visibility = mode == .skyVisibility ? evaluated.sky : evaluated.indirect
        }
        // The views that do not read the surface cache bind the field volumes in its place.
        var albedo = field.levels
        var radiance = field.levels
        if mode == .surfaceColor || mode == .surfaceLight {
            guard field.albedo.count == field.levels.count, let stored = cache.radiance(view: view), stored.count == field.levels.count else {
                return
            }
            albedo = field.albedo
            radiance = stored
        }
        let code: Float
        switch mode {
        case .distanceField: code = 1
        case .skyVisibility: code = 2
        case .surfaceColor: code = 3
        case .surfaceLight: code = 4
        case .indirectLight: code = 5
        case .screenProbes: code = 6
        case .none: return
        }
        let render = camera.viewport.rect
        let presented = target.temporalUpscalingActive
            ? Rect(x: 0, y: 0, width: Float(output.size.width), height: Float(output.size.height)) : render
        let constants = pipelines.uniforms.write(
            GlobalIlluminationDebug3DUniform(
                inverseViewProjection: uniform.viewProjectionMatrix.inverse,
                camera: Vector4(uniform.viewMatrix.inverse.origin, code),
                viewport: Vector4(presented.origin.x, presented.origin.y, presented.size.width, presented.size.height),
                renderViewport: Vector4(render.origin.x, render.origin.y, render.size.width, render.size.height),
                level0: field.windows[0],
                level1: field.windows[1],
                level2: field.windows[2],
                level3: field.windows[3]
            ),
            view: view,
            device: device.renderDevice
        )
        let pass = command.beginRenderPass(
            RenderPassDescriptor(
                label: "Global illumination debug view",
                colorAttachments: [.init(texture: output, operation: .init(loadAction: .load, storeAction: .store), clearColor: .black)],
                depthStencilAttachment: nil
            )
        )
        pass.setViewport(presented)
        pass.setRenderPipelineState(pipelines.pipeline(device: device.renderDevice))
        pass.setFragmentBuffer(constants, offset: 0, slot: 5)
        pass.setResourceSet(
            RenderResourceSet(bindings: [
                .init(binding: 0, shaderStages: .fragment, resource: .texture(field.levels[0])),
                .init(binding: 1, shaderStages: .fragment, resource: .texture(field.levels[1])),
                .init(binding: 2, shaderStages: .fragment, resource: .texture(field.levels[2])),
                .init(binding: 3, shaderStages: .fragment, resource: .texture(field.levels[3])),
                .init(binding: 4, shaderStages: .fragment, resource: .texture(visibility))
            ] + (0..<4).map { level in
                RenderResourceSet.Binding(binding: 6 + level, shaderStages: .fragment, resource: .texture(albedo[level]))
            } + (0..<4).map { level in
                RenderResourceSet.Binding(binding: 10 + level, shaderStages: .fragment, resource: .texture(radiance[level]))
            }),
            index: 0
        )
        pass.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        pass.endRenderPass()
    }
}
