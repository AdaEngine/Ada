import AdaEngine
@_spi(Internal) import AdaRender
import Math

/// Perihelion's cloud bank runs in the native 3D graph before tone mapping.
struct AlpineCloudsPlugin: Plugin {
    func setup(in app: borrowing AppWorlds) {
        guard let renderWorld = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        renderWorld.insertResource(AlpineCloudResources())
        do {
            try renderWorld.getRefResource(RenderGraph.self).wrappedValue.updateSubgraph(by: .main3D) { graph in
                graph.addNode(AlpineCloudNode())
                graph.addNodeEdge(from: Particles3DRenderNode.self, to: AlpineCloudNode.self)
                graph.addNodeEdge(from: AlpineCloudNode.self, to: AutoExposure3DRenderNode.self)
                graph.addNodeEdge(from: AlpineCloudNode.self, to: ScreenSpaceReflectionRenderNode.self)
            }
        } catch {
            preconditionFailure("Perihelion requires the 3D render graph: \(error)")
        }
    }
}

private struct AlpineView: Sendable {
    let inverseView: Transform3D
    let inverseProjection: Transform3D
    let settings: Vector4
    let horizon: Vector4
}

private struct AlpineCloudNode: RenderNode {
    static let name: RenderNodeLabel = "Perihelion.AlpineClouds"
    @Query<Entity, RenderViewTarget, GlobalViewUniform, ExtractedCameraSource> private var views
    @Res<ExtractedEnvironment3D> private var environments
    @ResMut<AlpineCloudResources> private var resources
    @Res<Render3DPerformanceMetrics?> private var metrics

    func update(from world: World) {
        views.update(from: world)
        _environments.update(from: world)
        _resources.update(from: world)
        _metrics.update(from: world)
    }

    func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard let view = context.viewEntity else {
            return []
        }
        try views.forEach { entity, target, uniform, source in
            guard entity == view, let color = target.sceneColor3DTexture, let position = target.viewPositionMetallic3DTexture,
                let time = environments.environments[source.entityId]?.atmosphere.clouds.time
            else { return }
            let inverseProjection = uniform.projectionMatrix.inverse
            let inverseView = uniform.viewMatrix.inverse
            // Transform only the view ray's direction. The camera translation
            // does not contribute to the horizon plane.
            let up = Vector3(inverseView.x.y, inverseView.y.y, inverseView.z.y)
            let dx = 2 * up.dot(inverseProjection.x.xyz)
            let dy = -2 * up.dot(inverseProjection.y.xyz)
            let offset = up.dot((inverseProjection.z + inverseProjection.w).xyz) - (dx + dy) * 0.5
            let edgePad = abs(dx) * 4 / Float(color.size.width) + abs(dy) * 4 / Float(color.size.height)
            try resources.render(
                color: color,
                position: position,
                view: AlpineView(
                    inverseView: inverseView,
                    inverseProjection: inverseProjection,
                    settings: [time, 0, 0, 0],
                    horizon: [dx, dy, offset, edgePad]
                ),
                context: renderContext,
                metrics: metrics
            )
        }
        return []
    }
}

private enum AlpineCloudError: Error {
    case unavailableComputePass
    case pipeline(String)
}

private struct AlpineCloudResources: Resource {
    private var noise: Texture2D?
    private var noisePipeline: (any ComputePipelineState)?
    private var marchPipeline: RenderPipeline?
    private var resolvePipeline: RenderPipeline?
    private var scratch: RenderTexture?
    private var retired: [(texture: RenderTexture, frames: Int)] = []
    private var constants: [BufferData<AlpineView>] = []
    private var currentFrame = 0
    private var generatedNoise = false

    mutating func render(
        color: RenderTexture,
        position: RenderTexture,
        view: AlpineView,
        context: RenderContext,
        metrics: Render3DPerformanceMetrics?
    ) throws {
        if noise == nil {
            try prepare(device: context.device, colorFormat: color.pixelFormat)
        }
        guard let noise, let noisePipeline, let marchPipeline, let resolvePipeline else {
            return
        }
        if let failure = noisePipeline.creationFailure ?? marchPipeline.creationFailure ?? resolvePipeline.creationFailure {
            throw AlpineCloudError.pipeline(failure)
        }
        guard noisePipeline.isReady, marchPipeline.isReady, resolvePipeline.isReady else {
            return
        }

        let command = context.commandQueue.makeCommandBuffer()
        command.label = "Perihelion cloud bank"
        if !generatedNoise {
            guard let compute = command.beginComputePass(.init(label: "Alpine cloud noise")) else {
                throw AlpineCloudError.unavailableComputePass
            }
            compute.setComputePipelineState(noisePipeline)
            compute.setResourceSet(
                .init(bindings: [
                    .init(binding: 5, resource: .storageTexture(noise, mipLevel: 0))
                ]),
                index: 0
            )
            compute.dispatch(threadgroups: [16, 16, 16])
            compute.endComputePass()
            generatedNoise = true
        }

        let volume = volumeTarget(like: color)
        let slot = currentFrame % constants.count
        constants[slot].elements[0] = view
        constants[slot].write(to: context.device)
        currentFrame += 1

        let march = command.beginRenderPass(
            .init(
                label: "Depth-limited cloud integration",
                colorAttachments: [
                    .init(texture: volume, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .clear)
                ],
                depthStencilAttachment: nil
            )
        )
        march.setViewport(Rect(x: 0, y: 0, width: Float(volume.size.width), height: Float(volume.size.height)))
        march.setRenderPipelineState(marchPipeline)
        march.setFragmentBuffer(constants[slot], offset: 0, slot: 3)
        march.setResourceSet(
            .init(bindings: [
                .init(binding: 0, shaderStages: .fragment, resource: .texture(position)),
                .init(binding: 1, shaderStages: .fragment, resource: .texture(noise)),
                .init(binding: 2, shaderStages: .fragment, resource: .sampler(noise.sampler)),
            ]),
            index: 0
        )
        march.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        march.endRenderPass()

        let resolve = command.beginRenderPass(
            .init(
                label: "Depth-aware HDR cloud composite",
                colorAttachments: [
                    .init(texture: color, operation: .init(loadAction: .load, storeAction: .store))
                ],
                depthStencilAttachment: nil
            )
        )
        resolve.setViewport(Rect(x: 0, y: 0, width: Float(color.size.width), height: Float(color.size.height)))
        resolve.setRenderPipelineState(resolvePipeline)
        resolve.setFragmentBuffer(constants[slot], offset: 0, slot: 3)
        resolve.setResourceSet(
            .init(bindings: [
                .init(binding: 0, shaderStages: .fragment, resource: .texture(position)),
                .init(binding: 4, shaderStages: .fragment, resource: .texture(volume)),
            ]),
            index: 0
        )
        resolve.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        resolve.endRenderPass()
        if let metrics {
            command.addCompletedTimingHandler { metrics.record(pass: "alpineCloud", seconds: $0) }
        }
        command.commit()
    }

    private mutating func prepare(device: RenderDevice, colorFormat: PixelFormat) throws {
        let vertex = Shader(source: alpineCloudsShader, entryPoint: "fullscreen", stage: .vertex)
        let fragment = Shader(source: alpineCloudsShader, entryPoint: "march", stage: .fragment)
        let composite = Shader(source: alpineCloudsShader, entryPoint: "resolve", stage: .fragment)
        let compute = Shader(source: alpineCloudsShader, entryPoint: "noise", stage: .compute)
        for shader in [vertex, fragment, composite, compute] {
            try shader.compile()
        }
        guard let noisePipeline = device.createComputePipeline(from: .init(shader: compute, debugName: "Alpine cloud noise")) else {
            throw AlpineCloudError.unavailableComputePass
        }
        var march = RenderPipelineDescriptor(
            vertex: vertex,
            fragment: fragment,
            debugName: "Alpine clouds",
            backfaceCulling: false,
            depthPixelFormat: .none
        )
        march.colorAttachments = [.init(format: .rgba_16f)]
        var blend = RenderPipelineDescriptor(
            vertex: vertex,
            fragment: composite,
            debugName: "Alpine cloud resolve",
            backfaceCulling: false,
            depthPixelFormat: .none
        )
        blend.colorAttachments = [.init(format: colorFormat, isBlendingEnabled: true, sourceRGBBlendFactor: .one)]
        var texture = TextureDescriptor(
            width: 64,
            height: 64,
            pixelFormat: .rgba_16f,
            textureUsage: [.read, .storage],
            textureType: .texture3D,
            debugLabel: "Alpine 3D noise",
            samplerDescription: .init(
                minFilter: .linear,
                magFilter: .linear,
                mipFilter: .notMipmapped,
                addressModeU: .repeat,
                addressModeV: .repeat,
                addressModeW: .repeat
            )
        )
        texture.depth = 64
        self.noisePipeline = noisePipeline
        marchPipeline = device.createRenderPipeline(from: march)
        resolvePipeline = device.createRenderPipeline(from: blend)
        noise = Texture2D(descriptor: texture)
        let slots = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
        constants = (0..<slots).map { _ in
            BufferData(
                label: "Alpine cloud view",
                elements: [
                    AlpineView(inverseView: .identity, inverseProjection: .identity, settings: .zero, horizon: .zero)
                ]
            )
        }
    }

    private mutating func volumeTarget(like color: RenderTexture) -> RenderTexture {
        let size = SizeInt(width: (color.size.width + 1) / 2, height: (color.size.height + 1) / 2)
        retired = retired.compactMap { old in
            old.frames > 1 ? (old.texture, old.frames - 1) : nil
        }
        if let scratch, scratch.size == size {
            return scratch
        }
        if let scratch { retired.append((scratch, constants.count + 1)) }
        let target = RenderTexture(size: size, scaleFactor: 1, format: .rgba_16f, debugLabel: "Alpine cloud volume")
        scratch = target
        return target
    }
}
