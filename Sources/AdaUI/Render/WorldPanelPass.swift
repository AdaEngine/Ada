import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

/// Draw the retained colours after camera effects with the same projection and opaque depth.
struct WorldPanelPass: Sendable {
    private struct Key: Hashable {
        let color: PixelFormat
        let depth: PixelFormat?
    }

    var uniforms = FrameUniformCache3D<GlobalViewUniform>()
    private var vertices: VertexBuffer?
    private var pipelines: [Key: RenderPipeline] = [:]

    private mutating func pipeline(_ color: RenderTexture, _ depth: RenderTexture?, device: RenderDevice) -> RenderPipeline {
        let key = Key(color: color.pixelFormat, depth: depth?.pixelFormat)
        if let result = pipelines[key] {
            return result
        }
        var descriptor = QuadPipeline().descriptor()
        descriptor.debugName = "World Space AdaUI"
        descriptor.colorAttachments = [.init(format: color.pixelFormat, isBlendingEnabled: true, sourceRGBBlendFactor: .one)]
        if let depth {
            descriptor.depthPixelFormat = depth.pixelFormat
            descriptor.depthStencilDescriptor = .init(isDepthTestEnabled: true, isDepthWriteEnabled: true, depthCompareOperator: .lessOrEqual)
        }
        let result = device.createRenderPipeline(from: descriptor)
        pipelines[key] = result
        return result
    }

    private mutating func quad(device: RenderDevice) -> VertexBuffer {
        if let vertices {
            return vertices
        }
        let corners: [Vector2] = [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]
        var data = corners.map { uv in
            QuadVertexData(position: [uv.x - 0.5, 0.5 - uv.y, 0, 1], color: .white, textureCoordinate: uv, textureIndex: 0)
        }
        let buffer = device.createVertexBuffer(label: "AdaUI panel", length: data.count * MemoryLayout<QuadVertexData>.stride, binding: 0)
        buffer.setElements(&data)
        vertices = buffer
        return buffer
    }

    mutating func drawPanels(
        _ draws: [SpatialUIFrame.Draw],
        target: RenderViewTarget,
        camera: Camera,
        uniform: GlobalViewUniform,
        view: Entity.ID,
        context: RenderContext,
        device: RenderDevice
    ) {
        guard let output = target.outputTexture ?? target.mainTexture else {
            return
        }
        let depth = target.depthTexture.flatMap { $0.size == output.size ? $0 : nil }
        let load = OperationDescriptor(loadAction: .load, storeAction: .store)
        let command = context.commandQueue.makeCommandBuffer()
        let quad = quad(device: device)
        let sorted = draws.sorted {
            (uniform.viewMatrix * $0.matrix).origin.z > (uniform.viewMatrix * $1.matrix).origin.z
        }
        for testsDepth in [true, false] where sorted.contains(where: { $0.depth == testsDepth }) {
            let buffer = testsDepth ? depth : nil
            let state = pipeline(output, buffer, device: device)
            let pass = command.beginRenderPass(RenderPassDescriptor(
                label: "World Space AdaUI",
                colorAttachments: [.init(texture: output, operation: load)],
                depthStencilAttachment: buffer.map { .init(texture: $0, depthOperation: load) }
            ))
            pass.setRenderPipelineState(state)
            pass.setViewport(camera.viewport.rect)
            pass.setVertexBuffer(quad, offset: 0, slot: 0)
            for (index, draw) in sorted.enumerated() where draw.depth == testsDepth {
                let pose = GlobalViewUniform(viewProjectionMatrix: uniform.viewProjectionMatrix * draw.matrix)
                let constants = uniforms.write(pose, view: view, pass: index, device: device)
                pass.setVertexBuffer(constants, offset: 0, slot: GlobalBufferIndex.viewUniform)
                pass.setResourceSet(RenderResourceSet(bindings: [
                    .init(binding: 0, shaderStages: .fragment, resource: .texture(draw.texture)),
                    .init(binding: 1, shaderStages: .fragment, resource: .sampler(draw.texture.sampler))
                ]), index: 0)
                pass.draw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1)
            }
            pass.endRenderPass()
        }
        command.commit()
    }
}
