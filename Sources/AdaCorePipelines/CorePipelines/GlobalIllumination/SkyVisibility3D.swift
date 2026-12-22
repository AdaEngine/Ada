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

/// Matches `Sky` in `global_illumination_trace_3d.wgsl`.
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
    var previousDrawViewProjection: Transform3D
}

/// The half-resolution screen resources of the views that trace dynamic global illumination: the prepass, the
/// visibility of the directional lights, and the screen probes that carry the sky and the bounced light.
struct SkyVisibility3DViews: Resource {
    struct Targets {
        /// The depth prepass, readable by the trace.
        let depth: RenderTexture
        let depthAttachment: RenderTexture
        /// The interpolated world normal of the prepass, octahedral-encoded in xy, and the view depth in z.
        let normal: RenderTexture
        /// The visibility of the directional lights: the additional lights in rgb, in their order, the sun in alpha.
        /// The resolved result, alternating between this frame's and the history, which surfaces read.
        let lights: [RenderTexture]
        /// This frame's per-pixel trace of the directional lights, before the filter resolves it.
        let lightsTraced: RenderTexture
        var index = 0
        struct PreviousFrame {
            let viewProjection: Transform3D
            let drawViewProjection: Transform3D
            let camera: Vector3
            let projection: Transform3D
            let viewport: Rect
        }

        var previous: PreviousFrame?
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
        /// What a debug view shows of the probes at every pixel, if one shows them.
        var probeEvaluation: ScreenProbeEvaluation3D?
    }

    /// The share of the current frame in the accumulated result.
    static let frameWeight: Float = 0.15

    /// Views whose opaque shading used resolved GI in this frame.
    var viewsUsingResolvedLight: Set<Entity.ID> = []

    private var targets: [Entity.ID: Targets] = [:]
    private var depthUniforms = FrameUniformCache3D<DirectionalShadowViewUniform>()
    private var uniforms = FrameUniformCache3D<SkyVisibility3DUniform>()
    private var filterPipeline: (any ComputePipelineState)?
    private var directionalPipeline: (any ComputePipelineState)?
    private var attemptedPipeline = false
    private var fieldSampler: (any Sampler)?
    private var probes = ScreenProbeResources3D()

    /// Half of a full-resolution extent, rounded up.
    static func halfSize(_ size: SizeInt) -> SizeInt {
        SizeInt(width: (size.width + 1) / 2, height: (size.height + 1) / 2)
    }

    /// GPU bytes held for a view of the given render size: the prepass, the directional lights, the screen probes and
    /// their light resolved at every pixel.
    static func bytes(for size: SizeInt) -> Int {
        let half = halfSize(size)
        // r32f, depth-stencil, the rgba16f normal and three rgba16f textures of the directional lights: the trace and
        // the resolved result with its history.
        let screen = half.width * half.height * (4 + 8 + 8 + 3 * 8)
        let probes = ScreenProbeGrid3D(renderSize: size).map { $0.memoryBytes + ScreenProbePixels3D.bytes(size: half) } ?? 0
        return screen + probes
    }

    /// Nil when the device cannot run compute passes.
    mutating func tracePipeline(device: RenderDevice) -> (any ComputePipelineState)? {
        if attemptedPipeline {
            return directionalPipeline
        }
        attemptedPipeline = true
        guard device.supportsComputePasses,
            let filter = CorePipelineShaders.loadRequiredBuiltin("sky_visibility_filter_3d").asset.getShader(for: .compute),
            let directional = CorePipelineShaders.loadRequiredBuiltin("directional_visibility_3d").asset.getShader(for: .compute)
        else {
            return nil
        }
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
        directionalPipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: directional, debugName: "Directional visibility"))
        return directionalPipeline
    }

    /// What the device reported if a trace, filter or probe pass could not be created.
    mutating func pipelineFailure(device: RenderDevice) -> String? {
        _ = tracePipeline(device: device)
        return GlobalIlluminationConditions3D.creationFailure(of: [filterPipeline, directionalPipeline])
            ?? probes.pipelineFailure(device: device)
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
            normal: texture(GlobalIlluminationDepthNormal3DPipeline.normalFormat, usage: [.renderTarget, .read], label: "Global illumination normals"),
            lights: (0..<2).map { texture(.rgba_16f, usage: [.read, .storage], label: "Directional light visibility \($0)") },
            lightsTraced: texture(.rgba_16f, usage: [.read, .storage], label: "Traced directional light visibility")
        )
        targets[view] = created
        return created
    }

    mutating func remove(view: Entity.ID) {
        targets.removeValue(forKey: view)
        probes.remove(view: view)
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        viewsUsingResolvedLight.removeAll(keepingCapacity: true)
        targets = targets.filter { active.contains($0.key) }
        probes.retain(active)
        depthUniforms.retainViews(Array(active))
        uniforms.retainViews(Array(active))
    }

    /// Draws the prepass of the opaque surfaces, places and traces the screen probes on it and traces the directional
    /// lights. False when the view has no distance field or the passes are not ready.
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
    ) throws -> Bool {
        guard let resources = world.getResource(SceneDistanceFieldResources3D.self), let field = resources.frames[view.camera] else {
            return false
        }
        let stall = PerformanceStallProbe.begin()
        defer { PerformanceStallProbe.end("Main3D.SkyVisibility", since: stall) }
        let targets = targets(view: view.camera, size: view.size)
        let own = metrics.map { _ in queue.makeCommandBuffer() }
        let encoding = own ?? command
        try drawDepth(into: targets, view: view, items: items, world: world, command: encoding, device: device)
        let radiance = world.getResource(SurfaceCacheResources3D.self)?.radiance(view: view.camera)
        let tuning = world.getResource(ScreenProbeTuning3D.self) ?? ScreenProbeTuning3D()
        let result = trace(view: view, field: field, radiance: radiance, tuning: tuning, command: encoding, device: device)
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

    /// The screen probes of the last frame of the view.
    func latestProbes(view: Entity.ID) -> ScreenProbeSet3D? {
        guard targets[view]?.previous != nil else {
            return nil
        }
        return probes.probes(view: view)
    }

    /// The sky visibility (r, with the camera distance in g) and the bounced light that the probes give every
    /// half-resolution pixel in the last frame, when a debug view asked for them.
    func latestEvaluated(view: Entity.ID) -> (sky: Texture2D, indirect: Texture2D)? {
        guard let evaluated = latestProbes(view: view)?.evaluated else {
            return nil
        }
        return (evaluated.sky, evaluated.indirect)
    }

    /// The visibility of the directional lights resolved in the last frame of the view: the additional lights in rgb,
    /// the sun in alpha.
    func latestDirectionalVisibility(view: Entity.ID) -> Texture2D? {
        guard let state = targets[view], state.previous != nil else {
            return nil
        }
        return state.lights[state.index]
    }

    /// The probe counters of the view's last completed frame; nil when the view has no probes.
    func screenProbeCounters(view: Entity.ID) async throws -> ScreenProbeCounters? {
        try await probes.counters(view: view)
    }

    /// The prepass normals of the last frame of the view, with the view depth in z.
    func latestNormals(view: Entity.ID) -> Texture2D? {
        guard let state = targets[view], state.previous != nil else {
            return nil
        }
        return state.normal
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
        let normal = RenderPassColorAttachmentDescriptor(
            texture: targets.normal,
            operation: OperationDescriptor(loadAction: .clear, storeAction: .store),
            clearColor: Color(red: 0, green: 0, blue: 0, alpha: 0)
        )
        let depth = DepthStencilAttachmentDescriptor(
            texture: targets.depthAttachment,
            depthOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare),
            stencilOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare)
        )
        let encoder = command.beginRenderPass(
            RenderPassDescriptor(label: "Global illumination depth and normal prepass", colorAttachments: [color, normal], depthStencilAttachment: depth)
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
        // The depth-normal variants of the contact shadow prepass draw the same surfaces.
        let active = world.getRefResource(ActiveGIDepthNormal3DPass.self)
        active.wrappedValue.isEnabled = true
        defer { active.wrappedValue.isEnabled = false }
        let opaque = items.filter { ($0.material as? PBRMaterial)?.effectiveAlphaMode != .blend }
        try RenderItems<Opaque3DRenderItem>(items: opaque).render(with: encoder, world: world, view: view.entity)
    }

    private mutating func trace(
        view: View,
        field: SceneDistanceFieldFrame3D,
        radiance: [Texture2D]?,
        tuning: ScreenProbeTuning3D,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> Bool {
        let viewport = view.viewport
        let uniform = view.uniform
        let drawUniform = view.drawUniform
        guard var state = targets[view.camera], let directionalPipeline = tracePipeline(device: device), directionalPipeline.isReady,
            let filterPipeline, filterPipeline.isReady, let fieldSampler, let radiance, radiance.count == SceneDistanceField3D.levelCount
        else {
            return false
        }
        let camera = uniform.viewMatrix.inverse.origin
        // Both histories use pixel coordinates in this viewport. A different viewport starts a new history.
        let previous = state.previous.flatMap { $0.viewport == viewport ? $0 : nil }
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
                field: Vector4(field.hasLightOnly ? 1 : 0, 0, 0, 0),
                previousDrawViewProjection: previous?.drawViewProjection ?? drawUniform.viewProjectionMatrix
            ),
            view: view.camera,
            device: device
        )
        guard let buffer = constants.buffer else {
            return false
        }
        // The bindings of global_illumination_trace_3d. The linker keeps only the declarations a shader reaches, and a
        // pass must bind exactly those: the directional lights read the field and the prepass, the probe trace the
        // field and the cache.
        let levels: [ComputeResourceSet.Binding] = [
            .init(binding: 1, resource: .sampledTexture(field.levels[0], mipLevel: nil)),
            .init(binding: 2, resource: .sampledTexture(field.levels[1], mipLevel: nil)),
            .init(binding: 3, resource: .sampledTexture(field.levels[2], mipLevel: nil)),
            .init(binding: 4, resource: .sampledTexture(field.levels[3], mipLevel: nil)),
            .init(binding: 7, resource: .buffer(buffer)),
            .init(binding: 8, resource: .sampler(fieldSampler))
        ]
        let surfaces: [ComputeResourceSet.Binding] = levels + [
            .init(binding: 0, resource: .sampledTexture(state.depth, mipLevel: nil)),
            .init(binding: 21, resource: .sampledTexture(state.normal, mipLevel: nil))
        ]
        let cache: [ComputeResourceSet.Binding] = levels + [
            .init(binding: 11, resource: .sampledTexture(radiance[0], mipLevel: nil)),
            .init(binding: 12, resource: .sampledTexture(radiance[1], mipLevel: nil)),
            .init(binding: 13, resource: .sampledTexture(radiance[2], mipLevel: nil)),
            .init(binding: 14, resource: .sampledTexture(radiance[3], mipLevel: nil)),
            .init(binding: 17, resource: .sampledTexture(field.lightOnly[0], mipLevel: nil)),
            .init(binding: 18, resource: .sampledTexture(field.lightOnly[1], mipLevel: nil)),
            .init(binding: 19, resource: .sampledTexture(field.lightOnly[2], mipLevel: nil)),
            .init(binding: 20, resource: .sampledTexture(field.lightOnly[3], mipLevel: nil))
        ]
        // The sky and the bounced light, through the screen probes. A camera that jumps farther than the finest level of
        // the field in one frame, or changes its projection, cuts: the probes drop their history (research.md R13).
        let finestRange = field.windows[0].w * Float(SceneDistanceField3D.resolution)
        let continuous = previous.map { ($0.camera - camera).length <= finestRange && $0.projection == uniform.projectionMatrix } ?? false
        let traced = probes.encode(
            view: view.camera,
            renderSize: view.size,
            inputs: ScreenProbeResources3D.Inputs(field: cache, depth: state.depth, normal: state.normal, view: buffer),
            continuous: continuous,
            tuning: tuning,
            evaluate: view.probeEvaluation,
            command: command,
            device: device
        )
        guard traced != nil else {
            return false
        }
        // The directional lights, per pixel, in a pass of their own.
        guard let directionalPass = command.beginComputePass(ComputePassDescriptor(label: "Directional visibility")) else {
            return false
        }
        let groups = SIMD3((state.lightsTraced.size.width + 7) / 8, (state.lightsTraced.size.height + 7) / 8, 1)
        directionalPass.setComputePipelineState(directionalPipeline)
        directionalPass.setResourceSet(
            ComputeResourceSet(bindings: surfaces + [.init(binding: 15, resource: .storageTexture(state.lightsTraced, mipLevel: 0))]),
            index: 0
        )
        directionalPass.dispatch(threadgroups: groups)
        directionalPass.endComputePass()
        // A pass of its own, so that the trace is complete before it is read.
        guard let filterPass = command.beginComputePass(ComputePassDescriptor(label: "Directional visibility filter")) else {
            return false
        }
        filterPass.setComputePipelineState(filterPipeline)
        filterPass.setResourceSet(
            ComputeResourceSet(bindings: [
                .init(binding: 0, resource: .sampledTexture(state.depth, mipLevel: nil)),
                .init(binding: 7, resource: .buffer(buffer)),
                .init(binding: 21, resource: .sampledTexture(state.normal, mipLevel: nil)),
                .init(binding: 34, resource: .sampledTexture(state.lightsTraced, mipLevel: nil)),
                .init(binding: 35, resource: .storageTexture(state.lights[1 - state.index], mipLevel: 0)),
                .init(binding: 36, resource: .sampledTexture(state.lights[state.index], mipLevel: nil))
            ]),
            index: 0
        )
        filterPass.dispatch(threadgroups: groups)
        filterPass.endComputePass()
        state.index = 1 - state.index
        state.previous = Targets.PreviousFrame(
            viewProjection: uniform.viewProjectionMatrix,
            drawViewProjection: drawUniform.viewProjectionMatrix,
            camera: camera,
            projection: uniform.projectionMatrix,
            viewport: viewport
        )
        state.frame += 1
        targets[view.camera] = state
        return true
    }
}
