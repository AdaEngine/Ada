import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math

/// Marks the draws of the main pass, so that lit opaque materials read the sky visibility of the view.
package struct ActiveSkyVisibility3DPass: Resource {
    package var isEnabled = false

    package init() {}
}

/// Matches `Sky` in `sky_visibility_3d.wesl`.
struct SkyVisibility3DUniform: Sendable {
    var viewProjection: Transform3D
    var inverseViewProjection: Transform3D
    var previousViewProjection: Transform3D
    var camera: Vector4
    var previousCamera: Vector4
    var viewport: Vector4
    var level0: Vector4
    var level1: Vector4
    var level2: Vector4
    var level3: Vector4
    /// xyz: direction to the sun in world space, w: 1 when the sun is traced.
    var sun: Vector4
    /// The additional directional lights of the image, in its order; w is 1 when the light is traced.
    var additional0: Vector4
    var additional1: Vector4
    var additional2: Vector4
    /// x: 1 when the field holds geometry that lights its neighbours without blocking light.
    var field: Vector4
}

/// The half-resolution screen resources of the views that trace sky visibility.
struct SkyVisibility3DViews: Resource {
    struct Targets {
        /// The depth prepass, readable by the trace.
        let depth: RenderTexture
        let depthAttachment: RenderTexture
        /// Visibility, camera distance and normal, alternating between the accumulation and its history.
        let history: [RenderTexture]
        /// The accumulation smoothed over neighbouring pixels, which surfaces read.
        let filtered: RenderTexture
        /// The light that rays bring back from the surface cache, accumulated and filtered like the visibility.
        let indirect: [RenderTexture]
        let indirectFiltered: RenderTexture
        /// The visibility of the additional directional lights, one per channel, accumulated and filtered alike.
        let lights: [RenderTexture]
        let lightsFiltered: RenderTexture
        var index = 0
        var previous: (viewProjection: Transform3D, camera: Vector3)?
        var frame = 0
    }

    /// The camera whose surfaces are traced.
    struct View {
        let camera: Entity.ID
        /// The render world entity the draws belong to.
        let entity: Entity
        let size: SizeInt
        let viewport: Rect
        let uniform: GlobalViewUniform
        /// The uniform the surfaces are drawn with, including temporal jitter.
        let drawUniform: GlobalViewUniform
        /// The world direction to the directional light whose visibility the scene field traces, if one shines.
        var sun: Vector3?
        /// The world directions to the additional directional lights of the image, in its order; nil for one that
        /// does not shine. At most three are traced.
        var additional: [Vector3?] = []
    }

    /// The share of the current frame in the accumulated result.
    static let frameWeight: Float = 0.15

    private var targets: [Entity.ID: Targets] = [:]
    private var depthUniforms = FrameUniformCache3D<DirectionalShadowViewUniform>()
    private var uniforms = FrameUniformCache3D<SkyVisibility3DUniform>()
    private var pipeline: (any ComputePipelineState)?
    private var filterPipeline: (any ComputePipelineState)?
    private var attemptedPipeline = false
    private var fieldSampler: (any Sampler)?

    /// Half of a full-resolution extent, rounded up.
    static func halfSize(_ size: SizeInt) -> SizeInt {
        SizeInt(width: (size.width + 1) / 2, height: (size.height + 1) / 2)
    }

    /// GPU bytes held for a view of the given render size: the depth prepass and two histories.
    static func bytes(for size: SizeInt) -> Int {
        let half = halfSize(size)
        // r32f, depth-stencil and nine rgba16f textures: visibility, indirect light and the visibility of the additional
        // directional lights, each with two histories and a filtered copy.
        return half.width * half.height * (4 + 8 + 9 * 8)
    }

    /// Nil when the device cannot run compute passes.
    mutating func tracePipeline(device: RenderDevice) -> (any ComputePipelineState)? {
        if attemptedPipeline {
            return pipeline
        }
        attemptedPipeline = true
        guard device.supportsComputePasses,
            let shader = CorePipelineShaders.loadRequiredBuiltin("sky_visibility_3d").asset.getShader(for: .compute),
            let filter = CorePipelineShaders.loadRequiredBuiltin("sky_visibility_filter_3d").asset.getShader(for: .compute)
        else {
            return nil
        }
        pipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: shader, debugName: "Sky visibility"))
        // The distance field volumes wrap around as the camera moves.
        fieldSampler = device.createSampler(
            from: .init(
                minFilter: .linear,
                magFilter: .linear,
                mipFilter: .notMipmapped,
                addressModeU: .repeat,
                addressModeV: .repeat,
                addressModeW: .repeat
            )
        )
        filterPipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: filter, debugName: "Sky visibility filter"))
        return pipeline
    }

    /// What the device reported if the trace or the filter pass could not be created.
    mutating func pipelineFailure(device: RenderDevice) -> String? {
        _ = tracePipeline(device: device)
        return GlobalIlluminationConditions3D.creationFailure(of: [pipeline, filterPipeline])
    }

    private mutating func targets(view: Entity.ID, size: SizeInt) -> Targets {
        let half = Self.halfSize(size)
        if let existing = targets[view], existing.depth.size == half {
            return existing
        }
        func texture(_ format: PixelFormat, usage: Texture.Usage, label: String) -> RenderTexture {
            RenderTexture(size: half, scaleFactor: 1, format: format, debugLabel: label, usage: usage)
        }
        let created = Targets(
            depth: texture(.r32f, usage: [.renderTarget, .read], label: "Sky visibility depth"),
            depthAttachment: texture(.depth_32f_stencil8, usage: [.renderTarget], label: "Sky visibility depth attachment"),
            history: (0..<2).map { texture(.rgba_16f, usage: [.read, .storage], label: "Sky visibility \($0)") },
            filtered: texture(.rgba_16f, usage: [.read, .storage], label: "Filtered sky visibility"),
            indirect: (0..<2).map { texture(.rgba_16f, usage: [.read, .storage], label: "Indirect light \($0)") },
            indirectFiltered: texture(.rgba_16f, usage: [.read, .storage], label: "Filtered indirect light"),
            lights: (0..<2).map { texture(.rgba_16f, usage: [.read, .storage], label: "Directional light visibility \($0)") },
            lightsFiltered: texture(.rgba_16f, usage: [.read, .storage], label: "Filtered directional light visibility")
        )
        targets[view] = created
        return created
    }

    mutating func remove(view: Entity.ID) {
        targets.removeValue(forKey: view)
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        targets = targets.filter { active.contains($0.key) }
        depthUniforms.retainViews(Array(active))
        uniforms.retainViews(Array(active))
    }

    /// Draws the depth of the opaque surfaces, traces the cones from it and returns the visibility texture,
    /// or nil when the view has no distance field.
    ///
    /// While timings are collected the passes get a command buffer of their own: `command` moves to
    /// `preceding`, followed by that buffer, and is replaced by a new one for the rest of the main pass.
    mutating func encode(
        view: View,
        items: [Opaque3DRenderItem],
        world: World,
        queue: any CommandQueue,
        metrics: Render3DPerformanceMetrics?,
        command: inout any CommandBuffer,
        preceding: inout [any CommandBuffer],
        device: RenderDevice
    ) throws -> Texture2D? {
        guard let resources = world.getResource(SceneDistanceFieldResources3D.self), let field = resources.frames[view.camera] else {
            return nil
        }
        let stall = PerformanceStallProbe.begin()
        defer { PerformanceStallProbe.end("Main3D.SkyVisibility", since: stall) }
        let targets = targets(view: view.camera, size: view.size)
        let own = metrics.map { _ in queue.makeCommandBuffer() }
        let encoding = own ?? command
        try drawDepth(into: targets, view: view, items: items, world: world, command: encoding, device: device)
        let radiance = world.getResource(SurfaceCacheResources3D.self)?.radiance(view: view.camera)
        let result = trace(view: view, field: field, radiance: radiance, command: encoding, device: device)
        if let own, let metrics {
            own.label = "Sky visibility"
            own.addCompletedTimingHandler { [timing = resources.timing, camera = view.camera] in
                timing.recordTrace(seconds: $0, view: camera, metrics: metrics)
            }
            command.addCompletedTimingHandler { metrics.record(pass: "geometryPreparation", seconds: $0) }
            preceding += [command, own]
            command = queue.makeCommandBuffer()
            command.label = "Main 3d Render Pass"
        }
        return result
    }

    /// The visibility traced in the last frame of the view.
    func latest(view: Entity.ID) -> Texture2D? {
        guard let state = targets[view], state.previous != nil else {
            return nil
        }
        return state.filtered
    }

    /// The bounced light traced in the last frame of the view.
    func latestIndirect(view: Entity.ID) -> Texture2D? {
        guard let state = targets[view], state.previous != nil else {
            return nil
        }
        return state.indirectFiltered
    }

    /// The visibility of the additional directional lights traced in the last frame of the view.
    func latestAdditionalVisibility(view: Entity.ID) -> Texture2D? {
        guard let state = targets[view], state.previous != nil else {
            return nil
        }
        return state.lightsFiltered
    }

    /// A directional light for the trace: its direction, and w 1 when it shines.
    private static func traced(_ direction: Vector3?) -> Vector4 {
        direction.map { Vector4($0, 1) } ?? Vector4(0, 1, 0, 0)
    }

    /// The additional light at the index, or one that is not traced when there is none.
    private static func traced(_ directions: [Vector3?], at index: Int) -> Vector4 {
        traced(directions.indices.contains(index) ? directions[index] : nil)
    }

    private mutating func drawDepth(
        into targets: Targets,
        view: View,
        items: [Opaque3DRenderItem],
        world: World,
        command: any CommandBuffer,
        device: RenderDevice
    ) throws {
        let size = targets.depth.size
        let color = RenderPassColorAttachmentDescriptor(
            texture: targets.depth,
            operation: OperationDescriptor(loadAction: .clear, storeAction: .store),
            clearColor: .white
        )
        let depth = DepthStencilAttachmentDescriptor(
            texture: targets.depthAttachment,
            depthOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare),
            stencilOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare)
        )
        let encoder = command.beginRenderPass(
            RenderPassDescriptor(label: "Sky visibility depth prepass", colorAttachments: [color], depthStencilAttachment: depth)
        )
        defer { encoder.endRenderPass() }
        let constants = depthUniforms.write(
            DirectionalShadowViewUniform(
                viewProjection: view.drawUniform.viewProjectionMatrix,
                tileBounds: [0, 0, Float(size.width), Float(size.height)]
            ),
            view: view.camera,
            device: device
        )
        encoder.setVertexBuffer(constants, offset: 0, slot: GlobalBufferIndex.viewUniform)
        let viewport = view.viewport
        encoder.setViewport(
            Rect(x: viewport.origin.x / 2, y: viewport.origin.y / 2, width: viewport.size.width / 2, height: viewport.size.height / 2)
        )
        // The depth-only variants of the contact shadow prepass draw the same surfaces.
        let active = world.getRefResource(ActiveContactDepth3DPass.self)
        active.wrappedValue.isEnabled = true
        defer { active.wrappedValue.isEnabled = false }
        let opaque = items.filter { ($0.material as? PBRMaterial)?.effectiveAlphaMode != .blend }
        try RenderItems<Opaque3DRenderItem>(items: opaque).render(with: encoder, world: world, view: view.entity)
    }

    private mutating func trace(
        view: View,
        field: SceneDistanceFieldFrame3D,
        radiance: [Texture2D]?,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> Texture2D? {
        let viewport = view.viewport
        let uniform = view.uniform
        let drawUniform = view.drawUniform
        guard var state = targets[view.camera], let pipeline = tracePipeline(device: device), pipeline.isReady,
            let filterPipeline, filterPipeline.isReady, let fieldSampler, let radiance, radiance.count == SceneDistanceField3D.levelCount
        else {
            return nil
        }
        let camera = uniform.viewMatrix.inverse.origin
        let previous = state.previous
        let constants = uniforms.write(
            SkyVisibility3DUniform(
                viewProjection: drawUniform.viewProjectionMatrix,
                inverseViewProjection: drawUniform.viewProjectionMatrix.inverse,
                previousViewProjection: previous?.viewProjection ?? uniform.viewProjectionMatrix,
                camera: Vector4(camera, Float(state.frame % 64)),
                previousCamera: Vector4(previous?.camera ?? camera, previous == nil ? 1 : Self.frameWeight),
                viewport: Vector4(viewport.origin.x, viewport.origin.y, viewport.size.width, viewport.size.height),
                level0: field.windows[0],
                level1: field.windows[1],
                level2: field.windows[2],
                level3: field.windows[3],
                sun: Self.traced(view.sun),
                additional0: Self.traced(view.additional, at: 0),
                additional1: Self.traced(view.additional, at: 1),
                additional2: Self.traced(view.additional, at: 2),
                field: Vector4(field.hasLightOnly ? 1 : 0, 0, 0, 0)
            ),
            view: view.camera,
            device: device
        )
        guard let buffer = constants.buffer, let pass = command.beginComputePass(ComputePassDescriptor(label: "Sky visibility")) else {
            return nil
        }
        let output = state.history[1 - state.index]
        let indirectOutput = state.indirect[1 - state.index]
        let lightsOutput = state.lights[1 - state.index]
        pass.setComputePipelineState(pipeline)
        pass.setResourceSet(
            ComputeResourceSet(bindings: [
                .init(binding: 0, resource: .sampledTexture(state.depth, mipLevel: nil)),
                .init(binding: 1, resource: .sampledTexture(field.levels[0], mipLevel: nil)),
                .init(binding: 2, resource: .sampledTexture(field.levels[1], mipLevel: nil)),
                .init(binding: 3, resource: .sampledTexture(field.levels[2], mipLevel: nil)),
                .init(binding: 4, resource: .sampledTexture(field.levels[3], mipLevel: nil)),
                .init(binding: 5, resource: .sampledTexture(state.history[state.index], mipLevel: nil)),
                .init(binding: 6, resource: .storageTexture(output, mipLevel: 0)),
                .init(binding: 7, resource: .buffer(buffer)),
                .init(binding: 8, resource: .sampler(fieldSampler)),
                .init(binding: 9, resource: .storageTexture(indirectOutput, mipLevel: 0)),
                .init(binding: 10, resource: .sampledTexture(state.indirect[state.index], mipLevel: nil)),
                .init(binding: 11, resource: .sampledTexture(radiance[0], mipLevel: nil)),
                .init(binding: 12, resource: .sampledTexture(radiance[1], mipLevel: nil)),
                .init(binding: 13, resource: .sampledTexture(radiance[2], mipLevel: nil)),
                .init(binding: 14, resource: .sampledTexture(radiance[3], mipLevel: nil)),
                .init(binding: 15, resource: .storageTexture(lightsOutput, mipLevel: 0)),
                .init(binding: 16, resource: .sampledTexture(state.lights[state.index], mipLevel: nil)),
                .init(binding: 17, resource: .sampledTexture(field.lightOnly[0], mipLevel: nil)),
                .init(binding: 18, resource: .sampledTexture(field.lightOnly[1], mipLevel: nil)),
                .init(binding: 19, resource: .sampledTexture(field.lightOnly[2], mipLevel: nil)),
                .init(binding: 20, resource: .sampledTexture(field.lightOnly[3], mipLevel: nil))
            ]),
            index: 0
        )
        pass.dispatch(threadgroups: SIMD3((output.size.width + 7) / 8, (output.size.height + 7) / 8, 1))
        pass.endComputePass()
        // A pass of its own, so that the accumulation is complete before it is read.
        guard let filterPass = command.beginComputePass(ComputePassDescriptor(label: "Sky visibility filter")) else {
            return nil
        }
        filterPass.setComputePipelineState(filterPipeline)
        filterPass.setResourceSet(
            ComputeResourceSet(bindings: [
                .init(binding: 0, resource: .sampledTexture(output, mipLevel: nil)),
                .init(binding: 1, resource: .storageTexture(state.filtered, mipLevel: 0)),
                .init(binding: 2, resource: .sampledTexture(indirectOutput, mipLevel: nil)),
                .init(binding: 3, resource: .storageTexture(state.indirectFiltered, mipLevel: 0)),
                .init(binding: 4, resource: .sampledTexture(lightsOutput, mipLevel: nil)),
                .init(binding: 5, resource: .storageTexture(state.lightsFiltered, mipLevel: 0))
            ]),
            index: 0
        )
        filterPass.dispatch(threadgroups: SIMD3((output.size.width + 7) / 8, (output.size.height + 7) / 8, 1))
        filterPass.endComputePass()
        state.index = 1 - state.index
        state.previous = (uniform.viewProjectionMatrix, camera)
        state.frame += 1
        targets[view.camera] = state
        return state.filtered
    }
}
