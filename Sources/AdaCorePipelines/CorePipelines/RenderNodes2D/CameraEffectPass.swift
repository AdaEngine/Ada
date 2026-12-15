import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

enum CameraEffectPass {
    static func encode(
        effect: CameraPostEffect,
        source: Texture2D,
        destination: RenderTexture,
        world: World,
        renderContext: RenderContext,
        timing: (@Sendable (Double?) -> Void)? = nil
    ) throws {
        guard source !== destination, source.size == destination.size,
              source.size.width > 0, source.size.height > 0,
              let fullscreen = world.getResource(UpscalePipeline.self) else {
            throw CameraEffectError.unavailableTarget
        }
        let device = renderContext.device
        let pipeline = try effect.pipeline(base: fullscreen.cameraDescriptor, device: device)
        var upload = effect.packed(
            width: Float(source.size.width),
            height: Float(source.size.height),
            seconds: world.getResource(ShaderGraphClock.self)?.elapsed ?? 0
        )
        let buffer = device.createUniformBuffer(Float.self, count: upload.count, binding: 2)
        buffer.setElements(&upload)
        let commands = renderContext.commandQueue.makeCommandBuffer()
        commands.label = "Camera post-effect"
        let pass = commands.beginRenderPass(RenderPassDescriptor(
            label: "Camera post-effect",
            colorAttachments: [
                .init(
                    texture: destination,
                    operation: OperationDescriptor(loadAction: .clear, storeAction: .store),
                    clearColor: .clear
                )
            ],
            depthStencilAttachment: nil
        ))
        pass.setRenderPipelineState(pipeline)
        pass.setResourceSet(RenderResourceSet(bindings: [
            .init(binding: 0, shaderStages: .fragment, resource: .texture(source)),
            .init(binding: 1, shaderStages: .fragment, resource: .sampler(fullscreen.sampler)),
            .init(binding: 2, shaderStages: .fragment, resource: .uniformBuffer(buffer, offset: 0))
        ]), index: 0)
        pass.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        pass.endRenderPass()
        if let timing {
            commands.addCompletedTimingHandler(timing)
        }
        commands.commit()
    }
}
