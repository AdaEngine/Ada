import AdaCorePipelines
@_spi(Internal) import AdaRender
#if os(Windows)
import AdaUtils
#endif
import Math

/// One optional half-pixel horizontal scratch target per render world.
struct GlassHorizontalPrefilter {
    struct Binding {
        let texture: RenderTexture
        let pipeline: any RenderPipeline
    }

    #if os(Windows)
    private struct Passes {
        let binding: Binding
        let horizontal: any RenderPipeline
        let readiness: @Sendable () -> Bool?
    }

    // RGBA16Float uses eight bytes per pixel.
    private static let scratchPixelLimit = 64 * 1024 * 1024 / 8
    // The ordered render queue can reuse the same storage. Keep the initial capacity so
    // a resize or another window cannot leave a second large allocation in flight.
    private var passes: Passes?
    private var unavailable = false
    #endif

    private static let physicalRadius: Float = 14

    static func region(
        vertices: [GlassVertexData], capture: Rect, viewport: Rect, textureSize: SizeInt, scaleFactor: Float
    ) -> Rect? {
        let horizontalMargin = max(Float(textureSize.width) * 0.001, 1) + 1
        guard vertices.count == 4,
            capture.minX >= horizontalMargin, capture.maxX <= Float(textureSize.width) - horizontalMargin,
            vertices.allSatisfy({ vertex in
                let point = Point(
                    viewport.minX + vertex.position.x * scaleFactor,
                    viewport.minY - vertex.position.y * scaleFactor
                )
                return vertex.glassParams0.x * max(vertex.glassInfo0.z, 1) == physicalRadius
                    && viewport.contains(point: point) && point.y >= 0 && point.y <= Float(textureSize.height)
            })
        else {
            return nil
        }

        let origin = vertices[0].position
        let a = vertices[1].position - origin
        let b = vertices[2].position - origin
        let area = abs(a.x * b.y - a.y * b.x) * scaleFactor * scaleFactor
        guard area >= 32_768, capture.width * capture.height <= 2.5 * area else {
            return nil
        }

        // The capture includes the horizontal radius and two extra pixels on each side.
        // The last half-grid point would interpolate across the uncopied right edge.
        return Rect(
            x: (capture.minX + physicalRadius) * 2,
            y: capture.minY,
            width: (capture.width - 2 * physicalRadius) * 2 - 1,
            height: capture.height
        )
    }

    mutating func encode(
        background: RenderTexture,
        vertices: [GlassVertexData],
        capture: Rect,
        viewport: Rect,
        scaleFactor: Float,
        device: RenderDevice,
        commands: any CommandBuffer
    ) -> Binding? {
        #if os(Windows)
        let size = SizeInt(width: background.width, height: background.height)
        guard !unavailable, device.isWindowsVulkan,
            let region = Self.region(vertices: vertices, capture: capture, viewport: viewport, textureSize: size, scaleFactor: scaleFactor)
        else {
            return nil
        }
        if passes == nil {
            let fullSize = SizeInt(width: size.width * 2, height: size.height)
            let requiredSize = SizeInt(width: Int(region.maxX), height: Int(region.maxY))
            let scratchSize = (fullSize.width * fullSize.height <= Self.scratchPixelLimit) ? fullSize : requiredSize
            guard scratchSize.width * scratchSize.height <= Self.scratchPixelLimit else {
                return nil
            }
            let preparation = device.cachedOptionalVulkanPipelines(key: "AdaUI.GlassHorizontalPrefilter") {
                try [GlassPipeline.horizontalDescriptor(), GlassPipeline.prefilteredDescriptor()]
            }
            let pipelines: [any RenderPipeline]
            switch preparation {
            case .preparing:
                return nil
            case .unavailable:
                unavailable = true
                return nil
            case .ready(let prepared):
                pipelines = prepared
            }
            guard pipelines.count == 2, !pipelines.contains(where: { $0.creationFailure != nil }),
                let allocation = device.makeOptionalVulkanRenderTarget(size: scratchSize, format: .rgba_16f, label: "Glass Horizontal Scratch")
            else {
                unavailable = true
                return nil
            }
            passes = Passes(
                binding: Binding(texture: allocation.texture, pipeline: pipelines[1]),
                horizontal: pipelines[0],
                readiness: allocation.readiness
            )
        }
        guard let passes else {
            return nil
        }
        let readiness = passes.readiness()
        if readiness == false || passes.horizontal.creationFailure != nil || passes.binding.pipeline.creationFailure != nil {
            unavailable = true
            self.passes = nil
            return nil
        }
        guard readiness == true, passes.horizontal.isReady, passes.binding.pipeline.isReady,
            region.maxX <= Float(passes.binding.texture.width), region.maxY <= Float(passes.binding.texture.height)
        else {
            return nil
        }
        let texture = passes.binding.texture
        let encoder = commands.beginRenderPass(RenderPassDescriptor(label: "Glass Horizontal Filter", colorAttachments: [
            .init(texture: texture, operation: .init(loadAction: .load, storeAction: .store), clearColor: .clear)
        ]))
        encoder.setViewport(Rect(x: 0, y: 0, width: Float(texture.width), height: Float(texture.height)))
        encoder.setScissorRect(region)
        encoder.setRenderPipelineState(passes.horizontal)
        encoder.setResourceSet(RenderResourceSet(bindings: [
            .init(binding: 0, shaderStages: .fragment, resource: .texture(background)),
            .init(binding: 1, shaderStages: .fragment, resource: .sampler(background.sampler))
        ]), index: 0)
        encoder.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        encoder.endRenderPass()
        return passes.binding
        #else
        return nil
        #endif
    }
}
