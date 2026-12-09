import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math

/// Matches `Params` in `surface_cache_light_3d.wesl`.
private struct SurfaceCacheParams: Sendable {
    var level0: Vector4
    var level1: Vector4
    var level2: Vector4
    var level3: Vector4
    var cache: Vector4
    /// x: 1 when the field holds geometry that lights its neighbours without blocking light.
    var field: Vector4
}

/// Matches `Brick` in `surface_cache_light_3d.wesl`.
private struct SurfaceCacheBrick {
    /// xyz: the brick in the wrapping volume, w: level.
    var storage: SIMD4<Int32>
    /// xyz: the brick in world space, w: 1 when the stored radiance belongs to another place and is replaced, 2 when
    /// the brick lies in a region whose light changed.
    var coordinate: SIMD4<Int32>
}

/// What the cache did for one view in a frame.
struct SurfaceCacheReport: Sendable, Equatable {
    var refreshedBricks = 0
    var cachedVoxels = 0
    var occupiedBricks = 0
    var bounces = 0
}

/// The radiance volumes of the surface cache and the passes that refresh them.
struct SurfaceCacheResources3D: Resource {
    struct Volumes {
        /// One `rgba16f` volume per level: outgoing radiance in rgb, the coverage of surfaces in alpha.
        let radiance: [Texture2D]
        var isCleared = false
    }

    private(set) var volumes: [Entity.ID: Volumes] = [:]
    private var caches: [Entity.ID: SurfaceCache3D] = [:]

    /// Bricks of the view's cache that hold surfaces.
    func occupiedBricks(view: Entity.ID) -> Int? {
        caches[view]?.occupiedCount
    }
    private var frames: [Entity.ID: Int] = [:]
    private var lightPipeline: (any ComputePipelineState)?
    private var storePipeline: (any ComputePipelineState)?
    private var attemptedPipelines = false
    private var fieldSampler: (any Sampler)?
    private var results: (any Buffer)?
    private var uniforms = FrameUniformCache3D<SurfaceCacheParams>()
    private var clearUniforms = FrameUniformCache3D<Vector4>()
    private var storage = FrameStorageCache3D()
    /// The lights of the previous frame, so that the regions a change reaches are refreshed first.
    private var previousLights: [Entity.ID: SurfaceCacheLightUniform] = [:]

    /// The radiance of each level, for the surfaces that gather it.
    func radiance(view: Entity.ID) -> [Texture2D]? {
        volumes[view]?.radiance
    }

    /// Nil when the device cannot run compute passes.
    mutating func pipelines(device: RenderDevice) -> (light: any ComputePipelineState, store: any ComputePipelineState)? {
        if !attemptedPipelines {
            attemptedPipelines = true
            if device.supportsComputePasses,
                let light = CorePipelineShaders.loadRequiredBuiltin("surface_cache_light_3d").asset.getShader(for: .compute),
                let store = CorePipelineShaders.loadRequiredBuiltin("surface_cache_store_3d").asset.getShader(for: .compute) {
                lightPipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: light, debugName: "Surface cache light"))
                storePipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: store, debugName: "Surface cache store"))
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
            }
        }
        guard let lightPipeline, let storePipeline else {
            return nil
        }
        return (lightPipeline, storePipeline)
    }

    /// What the device reported if the light or the store pass could not be created.
    mutating func pipelineFailure(device: RenderDevice) -> String? {
        _ = pipelines(device: device)
        return GlobalIlluminationConditions3D.creationFailure(of: [lightPipeline, storePipeline])
    }

    /// Whether the light and store passes can run. Both compile asynchronously; bricks composed before then would
    /// never receive light, because the passes record which bricks hold surfaces.
    mutating func pipelinesReady(device: RenderDevice) -> Bool {
        guard let (light, store) = pipelines(device: device) else {
            return false
        }
        return light.isReady && store.isReady
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        volumes = volumes.filter { active.contains($0.key) }
        caches = caches.filter { active.contains($0.key) }
        frames = frames.filter { active.contains($0.key) }
        previousLights = previousLights.filter { active.contains($0.key) }
        uniforms.retainViews(Array(active))
        clearUniforms.retainViews(Array(active))
        storage.retainViews(Array(active))
        if active.isEmpty {
            results = nil
        }
    }

    private mutating func volumes(view: Entity.ID) -> Volumes {
        if let existing = volumes[view] {
            return existing
        }
        let created = Volumes(
            radiance: (0..<SceneDistanceField3D.levelCount).map { level in
                var descriptor = TextureDescriptor(
                    width: SceneDistanceField3D.resolution,
                    height: SceneDistanceField3D.resolution,
                    pixelFormat: .rgba_16f,
                    textureUsage: [.read, .storage],
                    textureType: .texture3D
                )
                descriptor.depth = SceneDistanceField3D.resolution
                descriptor.debugLabel = "Surface cache radiance level \(level)"
                return Texture2D(descriptor: descriptor)
            }
        )
        volumes[view] = created
        return created
    }

    /// Refreshes the bricks that the plan names. Returns nil when nothing could be encoded.
    mutating func encode(
        composed update: SceneDistanceField3D.Update,
        frame field: SceneDistanceFieldFrame3D,
        lights: SurfaceCacheLights3D,
        camera: Vector3,
        view: Entity.ID,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> SurfaceCacheReport? {
        guard let (lightPipeline, storePipeline) = pipelines(device: device), lightPipeline.isReady, storePipeline.isReady, let fieldSampler,
            field.windows.count == SceneDistanceField3D.levelCount
        else {
            return nil
        }
        var target = volumes(view: view)
        var cache = caches[view] ?? SurfaceCache3D()
        if let previous = previousLights[view] {
            let change = lights.uniform.changes(since: previous)
            cache.markChanged(everywhere: change.everywhere, regions: change.regions)
        }
        previousLights[view] = lights.uniform
        let plan = cache.plan(composed: update.bricks, camera: camera)
        caches[view] = cache
        let needsClear = !target.isCleared
        guard needsClear || !plan.bricks.isEmpty || !plan.cleared.isEmpty else {
            return SurfaceCacheReport(occupiedBricks: plan.occupied, bounces: plan.bounces)
        }

        // A moving light does not speed the refreshes up: that would keep the bounced light noisy for as long as it moves.
        let frame = frames[view, default: 0]
        frames[view] = frame + 1
        let weight = frame < SurfaceCache3D.startFrames ? SurfaceCache3D.startWeight : SurfaceCache3D.historyWeight

        let results = resultsBuffer(device: device)
        var bricksByLevel = Array(repeating: [SurfaceCacheBrick](), count: SceneDistanceField3D.levelCount)
        for brick in plan.bricks {
            let flag: Int32 = plan.resetting.contains(brick) ? 1 : plan.boosted.contains(brick) ? 2 : 0
            bricksByLevel[brick.level].append(Self.gpuBrick(brick, flag: flag))
        }
        // Bricks that took a new place lose the light of the old one before any gather can read it: those refreshed
        // now and those still waiting for their refresh.
        var clearedByLevel = Array(repeating: [SurfaceCacheBrick](), count: SceneDistanceField3D.levelCount)
        for brick in plan.cleared + plan.bricks.filter({ plan.resetting.contains($0) }) {
            clearedByLevel[brick.level].append(Self.gpuBrick(brick, flag: 1))
        }
        let lightBuffer = storage.write(lights.uniform.packed, view: view, pass: 0, label: "Surface cache lights", device: device)

        if needsClear, let pass = command.beginComputePass(ComputePassDescriptor(label: "Surface cache clear")) {
            pass.setComputePipelineState(storePipeline)
            let groups = SceneDistanceField3D.resolution / 4
            for level in 0..<SceneDistanceField3D.levelCount {
                let constants = clearUniforms.write(Vector4(1, 0, 0, 0), view: view, pass: level, device: device)
                guard let buffer = constants.buffer else {
                    continue
                }
                pass.setResourceSet(
                    ComputeResourceSet(bindings: [
                        .init(binding: 0, resource: .storageTexture(target.radiance[level], mipLevel: 0)),
                        .init(binding: 1, resource: .buffer(results)),
                        .init(binding: 2, resource: .buffer(results)),
                        .init(binding: 3, resource: .buffer(buffer))
                    ]),
                    index: 0
                )
                pass.dispatch(threadgroups: SIMD3(groups, groups, groups))
            }
            pass.endComputePass()
            target.isCleared = true
            volumes[view] = target
        }
        var offsets: [Int] = []
        var next = 0
        for bricks in bricksByLevel {
            offsets.append(next)
            next += bricks.count * 512
        }
        var brickBuffers: [any Buffer] = []
        for level in 0..<SceneDistanceField3D.levelCount {
            brickBuffers.append(storage.write(bricksByLevel[level], view: view, pass: 1 + level, label: "Surface cache bricks", device: device))
        }
        if clearedByLevel.contains(where: { !$0.isEmpty }) {
            guard let clearPass = command.beginComputePass(ComputePassDescriptor(label: "Surface cache clear bricks")) else {
                return nil
            }
            let clearedBuffers = (0..<SceneDistanceField3D.levelCount).map { level in
                storage.write(clearedByLevel[level], view: view, pass: 5 + level, label: "Surface cache cleared bricks", device: device)
            }
            encodeStore(clearPass, pipeline: storePipeline, mode: 2, bricks: (clearedByLevel, clearedBuffers), target: target, results: results, offsets: offsets, view: view, device: device)
        }
        if !plan.bricks.isEmpty {
            guard let lightPass = command.beginComputePass(ComputePassDescriptor(label: "Surface cache light")) else {
                return nil
            }
            encodeLight(
                lightPass,
                pipeline: lightPipeline,
                field: field,
                target: target,
                bricksByLevel: bricksByLevel,
                brickBuffers: brickBuffers,
                lightBuffer: lightBuffer,
                results: results,
                fieldSampler: fieldSampler,
                frame: frame,
                weight: weight,
                offsets: offsets,
                view: view,
                device: device
            )
            // A pass of its own, so that no refresh reads what another one writes.
            guard let storePass = command.beginComputePass(ComputePassDescriptor(label: "Surface cache store")) else {
                return nil
            }
            encodeStore(storePass, pipeline: storePipeline, mode: 0, bricks: (bricksByLevel, brickBuffers), target: target, results: results, offsets: offsets, view: view, device: device)
        }

        return SurfaceCacheReport(
            refreshedBricks: plan.bricks.count,
            cachedVoxels: plan.bricks.count * 512,
            occupiedBricks: plan.occupied,
            bounces: plan.bounces
        )
    }

    /// Copies the refreshed radiance of the bricks into the volumes (mode 0), or clears the bricks there (mode 2).
    private mutating func encodeStore(
        _ storePass: any ComputeCommandEncoder,
        pipeline storePipeline: any ComputePipelineState,
        mode: Float,
        bricks: (byLevel: [[SurfaceCacheBrick]], buffers: [any Buffer]),
        target: Volumes,
        results: any Buffer,
        offsets: [Int],
        view: Entity.ID,
        device: RenderDevice
    ) {
        storePass.setComputePipelineState(storePipeline)
        for level in 0..<SceneDistanceField3D.levelCount where !bricks.byLevel[level].isEmpty {
            let pass = mode == 0 ? 8 + level : 12 + level
            let constants = clearUniforms.write(Vector4(mode, Float(offsets[level]), 0, 0), view: view, pass: pass, device: device)
            guard let buffer = constants.buffer else {
                continue
            }
            storePass.setResourceSet(
                ComputeResourceSet(bindings: [
                    .init(binding: 0, resource: .storageTexture(target.radiance[level], mipLevel: 0)),
                    .init(binding: 1, resource: .buffer(bricks.buffers[level])),
                    .init(binding: 2, resource: .buffer(results)),
                    .init(binding: 3, resource: .buffer(buffer))
                ]),
                index: 0
            )
            storePass.dispatch(threadgroups: SIMD3(8, bricks.byLevel[level].count, 1))
        }
        storePass.endComputePass()
    }

    private static func gpuBrick(_ brick: SurfaceCache3D.Brick, flag: Int32) -> SurfaceCacheBrick {
        SurfaceCacheBrick(
            storage: SIMD4(Int32(brick.storage.x), Int32(brick.storage.y), Int32(brick.storage.z), Int32(brick.level)),
            coordinate: SIMD4(Int32(brick.coordinate.x), Int32(brick.coordinate.y), Int32(brick.coordinate.z), flag)
        )
    }

    private mutating func encodeLight(
        _ lightPass: any ComputeCommandEncoder,
        pipeline lightPipeline: any ComputePipelineState,
        field: SceneDistanceFieldFrame3D,
        target: Volumes,
        bricksByLevel: [[SurfaceCacheBrick]],
        brickBuffers: [any Buffer],
        lightBuffer: any Buffer,
        results: any Buffer,
        fieldSampler: any Sampler,
        frame: Int,
        weight: Float,
        offsets: [Int],
        view: Entity.ID,
        device: RenderDevice
    ) {
        lightPass.setComputePipelineState(lightPipeline)
        for level in 0..<SceneDistanceField3D.levelCount where !bricksByLevel[level].isEmpty {
            let constants = uniforms.write(
                SurfaceCacheParams(
                    level0: field.windows[0],
                    level1: field.windows[1],
                    level2: field.windows[2],
                    level3: field.windows[3],
                    cache: Vector4(Float(level), Float(frame % 4096), weight, Float(offsets[level])),
                    field: Vector4(field.hasLightOnly ? 1 : 0, 0, 0, 0)
                ),
                view: view,
                pass: level,
                device: device
            )
            guard let buffer = constants.buffer else {
                continue
            }
            lightPass.setResourceSet(
                ComputeResourceSet(bindings: [
                    .init(binding: 0, resource: .sampledTexture(field.albedo[level], mipLevel: nil)),
                    .init(binding: 1, resource: .sampledTexture(field.emission[level], mipLevel: nil)),
                    .init(binding: 2, resource: .sampledTexture(field.levels[0], mipLevel: nil)),
                    .init(binding: 3, resource: .sampledTexture(field.levels[1], mipLevel: nil)),
                    .init(binding: 4, resource: .sampledTexture(field.levels[2], mipLevel: nil)),
                    .init(binding: 5, resource: .sampledTexture(field.levels[3], mipLevel: nil)),
                    .init(binding: 6, resource: .sampledTexture(target.radiance[0], mipLevel: nil)),
                    .init(binding: 7, resource: .sampledTexture(target.radiance[1], mipLevel: nil)),
                    .init(binding: 8, resource: .sampledTexture(target.radiance[2], mipLevel: nil)),
                    .init(binding: 9, resource: .sampledTexture(target.radiance[3], mipLevel: nil)),
                    .init(binding: 10, resource: .buffer(results)),
                    .init(binding: 11, resource: .buffer(brickBuffers[level])),
                    .init(binding: 12, resource: .buffer(lightBuffer)),
                    .init(binding: 13, resource: .buffer(buffer)),
                    .init(binding: 14, resource: .sampler(fieldSampler)),
                    .init(binding: 15, resource: .sampledTexture(field.lightOnly[0], mipLevel: nil)),
                    .init(binding: 16, resource: .sampledTexture(field.lightOnly[1], mipLevel: nil)),
                    .init(binding: 17, resource: .sampledTexture(field.lightOnly[2], mipLevel: nil)),
                    .init(binding: 18, resource: .sampledTexture(field.lightOnly[3], mipLevel: nil))
                ]),
                index: 0
            )
            lightPass.dispatch(threadgroups: SIMD3(8, bricksByLevel[level].count, 1))
        }
        lightPass.endComputePass()
    }

    private mutating func resultsBuffer(device: RenderDevice) -> any Buffer {
        if let results {
            return results
        }
        let buffer = device.createBuffer(
            label: "Surface cache results",
            length: SurfaceCache3D.resultsBytes,
            options: .storagePrivate
        )
        results = buffer
        return buffer
    }
}
