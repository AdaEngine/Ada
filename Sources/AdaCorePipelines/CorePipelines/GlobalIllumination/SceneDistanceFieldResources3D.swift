import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math
import Synchronization

/// What a view needs to trace its scene distance field.
struct SceneDistanceFieldFrame3D {
    /// One volume per level: the distance to the geometry that blocks light.
    let levels: [Texture2D]
    /// One volume per level: the distance to the geometry that lights its neighbours without blocking light.
    let lightOnly: [Texture2D]
    /// Whether the field holds such geometry; the traces read ``lightOnly`` only then, so that a scene without it
    /// costs nothing more.
    let hasLightOnly: Bool
    /// xyz: the first voxel covered by the level, w: voxel size.
    let windows: [Vector4]
    /// The colour and the emission of the surfaces in each level, written when its bricks are composed.
    let albedo: [Texture2D]
    let emission: [Texture2D]
}

/// Adds up the GPU time of the command buffers of one view, so that one sample per frame is reported.
final class GlobalIlluminationTiming3D: Sendable {
    private let composition = Mutex<[Entity.ID: Double]>([:])

    func recordComposition(seconds: Double?, view: Entity.ID) {
        composition.withLock { $0[view, default: 0] += seconds ?? 0 }
    }

    /// Reports the trace together with the composition submitted before it.
    func recordTrace(seconds: Double?, view: Entity.ID, metrics: Render3DPerformanceMetrics) {
        guard let seconds else {
            return
        }
        let composed = composition.withLock { $0.removeValue(forKey: view) ?? 0 }
        metrics.record(pass: "globalIllumination", seconds: seconds + composed)
    }
}

/// The volume textures of the scene distance fields and the compute pass that composes them.
struct SceneDistanceFieldResources3D: Resource {
    /// One r32f volume per level.
    struct Volumes {
        let levels: [Texture2D]
        /// The distance to the geometry that lights its neighbours without blocking light, composed with ``levels``.
        var lightOnly: [Texture2D]
        var hasLightOnlyStorage: Bool { lightOnly[0].width > 1 }
        var needsLightOnlyClear = false
        var distanceBytes: Int {
            let full = SceneDistanceFieldResources3D.bytesPerView
            return hasLightOnlyStorage ? full : full / 2 + MemoryLayout<Float>.stride
        }
        /// `rgba8` colour of the surface voxels of each level, alpha one where there is a surface.
        let albedo: [Texture2D]
        /// `rgba8` emitted colour with the strength, in units of ``MeshSurfaceData/emissionScale``, in alpha.
        let emission: [Texture2D]
        var isCleared = false
    }

    /// Distance volumes of one view, two distances per voxel: to the geometry that blocks light, and to the geometry
    /// that lights its neighbours without blocking light. The albedo and emission volumes count as surface cache memory.
    static let bytesPerView = SceneDistanceField3D.levelCount * SceneDistanceField3D.resolution * SceneDistanceField3D.resolution
        * SceneDistanceField3D.resolution * 2 * MemoryLayout<Float>.stride

    let timing = GlobalIlluminationTiming3D()
    private(set) var volumes: [Entity.ID: Volumes] = [:]
    private(set) var frames: [Entity.ID: SceneDistanceFieldFrame3D] = [:]
    private var pipeline: (any ComputePipelineState)?
    private var materialPipeline: (any ComputePipelineState)?
    private var attemptedPipeline = false
    private var meshData: UploadedData3D?
    private var surfaceData: UploadedData3D?
    private var uniforms = FrameUniformCache3D<Vector4>()

    /// Nil when the device cannot run compute passes.
    mutating func composePipeline(device: RenderDevice) -> (any ComputePipelineState)? {
        if attemptedPipeline {
            return pipeline
        }
        attemptedPipeline = true
        guard device.supportsComputePasses,
            let shader = CorePipelineShaders.loadRequiredBuiltin("scene_distance_field_3d").asset.getShader(for: .compute),
            let material = CorePipelineShaders.loadRequiredBuiltin("surface_cache_material_3d").asset.getShader(for: .compute)
        else {
            return nil
        }
        pipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: shader, debugName: "Scene distance field"))
        materialPipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: material, debugName: "Surface cache material"))
        return pipeline
    }

    /// What the device reported if the composition or the material pass could not be created.
    mutating func pipelineFailure(device: RenderDevice) -> String? {
        _ = composePipeline(device: device)
        return GlobalIlluminationConditions3D.creationFailure(of: [pipeline, materialPipeline])
    }

    /// Whether the composition and the material pass can run. Both compile asynchronously.
    mutating func pipelinesReady(device: RenderDevice) -> Bool {
        guard let pipeline = composePipeline(device: device), pipeline.isReady, let materialPipeline else {
            return false
        }
        return materialPipeline.isReady
    }

    mutating func volumes(view: Entity.ID, needsLightOnly: Bool = false) -> Volumes {
        func texture(_ format: PixelFormat, _ label: String, size: Int) -> Texture2D {
            var descriptor = TextureDescriptor(
                width: size,
                height: size,
                pixelFormat: format,
                textureUsage: [.read, .storage],
                textureType: .texture3D
            )
            descriptor.depth = size
            descriptor.debugLabel = label
            return Texture2D(descriptor: descriptor)
        }
        func volume(_ format: PixelFormat, _ label: String) -> [Texture2D] {
            (0..<SceneDistanceField3D.levelCount).map { level in
                texture(format, "\(label) level \(level)", size: SceneDistanceField3D.resolution)
            }
        }
        // Keep the extra channel once allocated. Intermittent visibility must not
        // repeatedly allocate 32 MiB or invalidate bricks in the blocking field.
        if var existing = volumes[view] {
            if needsLightOnly && !existing.hasLightOnlyStorage {
                existing.lightOnly = volume(.r32f, "Scene distance field light-only")
                existing.needsLightOnlyClear = true
                volumes[view] = existing
            }
            return existing
        }
        let created = Volumes(
            levels: volume(.r32f, "Scene distance field"),
            lightOnly: needsLightOnly ? volume(.r32f, "Scene distance field light-only")
                : Array(repeating: texture(.r32f, "Unused light-only binding", size: 1), count: SceneDistanceField3D.levelCount),
            albedo: volume(.rgba8, "Surface cache albedo"),
            emission: volume(.rgba8, "Surface cache emission")
        )
        volumes[view] = created
        return created
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        volumes = volumes.filter { active.contains($0.key) }
        frames = frames.filter { active.contains($0.key) }
        uniforms.retainViews(Array(active))
        if active.isEmpty {
            meshData = nil
            surfaceData = nil
        }
    }

    /// Writes the bricks of the update. Returns false when nothing could be encoded.
    mutating func encode(
        _ update: SceneDistanceField3D.Update,
        meshData samples: SharedData3D<Int16>,
        surfaceData surfaces: SharedData3D<UInt32>,
        view: Entity.ID,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> Bool {
        let needsLightOnly = update.instances.contains { $0.contributesLight && !$0.occludes }
        var target = volumes(view: view, needsLightOnly: needsLightOnly)
        if target.isCleared && !target.needsLightOnlyClear {
            publish(target, update: update, view: view)
        }
        guard !update.bricks.isEmpty || !target.isCleared || target.needsLightOnlyClear, let pipeline = composePipeline(device: device),
            let pass = command.beginComputePass(ComputePassDescriptor(label: "Scene distance field"))
        else {
            return false
        }
        pass.setComputePipelineState(pipeline)
        let data = UploadedData3D.upload(samples, into: &meshData, label: "Mesh distance fields", device: device)
        let instances = Self.buffer(update.instances.map(GPUInstance.init), label: "Scene distance field instances", device: device)
        var materialJobs: [(level: Int, bricks: any Buffer, lists: any Buffer, brickCount: Int, clears: Bool)] = []
        for level in 0..<SceneDistanceField3D.levelCount {
            let voxel = SceneDistanceField3D.voxelSize(level: level)
            let far = voxel * SceneDistanceField3D.influenceVoxels
            var bricks: [GPUBrick] = []
            var brickInstances: [UInt32] = []
            for brick in update.bricks where brick.level == level {
                bricks.append(GPUBrick(brick, firstInstance: brickInstances.count))
                brickInstances.append(contentsOf: brick.instances.map { UInt32($0) })
            }
            let clears = !target.isCleared
            guard clears || target.needsLightOnlyClear || !bricks.isEmpty else {
                continue
            }
            let brickBuffer = Self.buffer(bricks, label: "Scene distance field bricks", device: device)
            let listBuffer = Self.buffer(brickInstances, label: "Scene distance field lists", device: device)
            if clears || !bricks.isEmpty {
                materialJobs.append((level, brickBuffer, listBuffer, bricks.count, clears))
            }
            let shared: [ComputeResourceSet.Binding] = [
                .init(binding: 0, resource: .storageTexture(target.levels[level], mipLevel: 0)),
                .init(binding: 1, resource: .buffer(brickBuffer)),
                .init(binding: 2, resource: .buffer(listBuffer)),
                .init(binding: 3, resource: .buffer(instances)),
                .init(binding: 4, resource: .buffer(data)),
                .init(binding: 6, resource: .storageTexture(target.lightOnly[level], mipLevel: 0))
            ]
            func dispatch(clear: Bool, threadgroups: SIMD3<Int>) {
                let clearMode: Float = clear ? (clears ? 1 : 2) : 0
                let values = Vector4(voxel, far, clearMode, target.hasLightOnlyStorage ? 1 : 0)
                let constants = uniforms.write(values, view: view, pass: level * 2 + (clear ? 1 : 0), device: device)
                guard let buffer = constants.buffer else {
                    return
                }
                pass.setResourceSet(ComputeResourceSet(bindings: shared + [.init(binding: 5, resource: .buffer(buffer))]), index: 0)
                pass.dispatch(threadgroups: threadgroups)
            }
            if clears || target.needsLightOnlyClear {
                let groups = SceneDistanceField3D.resolution / 4
                dispatch(clear: true, threadgroups: SIMD3(groups, groups, groups))
            }
            if !bricks.isEmpty {
                // Eight 4x4x4 workgroups per brick.
                dispatch(clear: false, threadgroups: SIMD3(8, bricks.count, 1))
            }
        }
        pass.endComputePass()
        encodeMaterial(
            materialJobs,
            target: target,
            instances: instances,
            meshData: data,
            surfaceData: UploadedData3D.upload(surfaces, into: &surfaceData, label: "Mesh surface data", device: device),
            view: view,
            command: command,
            device: device
        )
        target.isCleared = true
        target.needsLightOnlyClear = false
        volumes[view] = target
        publish(target, update: update, view: view)
        return true
    }

    /// Writes the colour and emission of the surface voxels of the composed bricks, in a pass of its own because it
    /// reads the distances that the composition just wrote.
    private mutating func encodeMaterial(
        _ jobs: [(level: Int, bricks: any Buffer, lists: any Buffer, brickCount: Int, clears: Bool)],
        target: Volumes,
        instances: any Buffer,
        meshData: any Buffer,
        surfaceData: any Buffer,
        view: Entity.ID,
        command: any CommandBuffer,
        device: RenderDevice
    ) {
        guard !jobs.isEmpty, let materialPipeline, materialPipeline.isReady,
            let pass = command.beginComputePass(ComputePassDescriptor(label: "Surface cache material"))
        else {
            return
        }
        defer { pass.endComputePass() }
        pass.setComputePipelineState(materialPipeline)
        for job in jobs {
            let lighting = target.hasLightOnlyStorage ? target.lightOnly : target.levels
            let shared: [ComputeResourceSet.Binding] = [
                .init(binding: 0, resource: .storageTexture(target.albedo[job.level], mipLevel: 0)),
                .init(binding: 1, resource: .storageTexture(target.emission[job.level], mipLevel: 0)),
                .init(binding: 2, resource: .buffer(job.bricks)),
                .init(binding: 3, resource: .buffer(job.lists)),
                .init(binding: 4, resource: .buffer(instances)),
                .init(binding: 5, resource: .buffer(meshData)),
                .init(binding: 6, resource: .buffer(surfaceData)),
                .init(binding: 8, resource: .sampledTexture(target.levels[job.level], mipLevel: nil)),
                // min(blocking, blocking) is the same distance when no light-only surfaces exist.
                .init(binding: 9, resource: .sampledTexture(lighting[job.level], mipLevel: nil))
            ]
            func dispatch(clear: Bool, threadgroups: SIMD3<Int>) {
                let voxel = SceneDistanceField3D.voxelSize(level: job.level)
                let constants = uniforms.write(Vector4(voxel, clear ? 1 : 0, 0, 0), view: view, pass: 16 + job.level * 2 + (clear ? 1 : 0), device: device)
                guard let buffer = constants.buffer else {
                    return
                }
                pass.setResourceSet(ComputeResourceSet(bindings: shared + [.init(binding: 7, resource: .buffer(buffer))]), index: 0)
                pass.dispatch(threadgroups: threadgroups)
            }
            if job.clears {
                let groups = SceneDistanceField3D.resolution / 4
                dispatch(clear: true, threadgroups: SIMD3(groups, groups, groups))
            }
            if job.brickCount > 0 {
                dispatch(clear: false, threadgroups: SIMD3(8, job.brickCount, 1))
            }
        }
    }

    private mutating func publish(_ volumes: Volumes, update: SceneDistanceField3D.Update, view: Entity.ID) {
        frames[view] = SceneDistanceFieldFrame3D(
            levels: volumes.levels,
            lightOnly: volumes.lightOnly,
            hasLightOnly: update.instances.contains { $0.contributesLight && !$0.occludes },
            windows: update.firstVoxels.enumerated().map { level, first in
                Vector4(Float(first.x), Float(first.y), Float(first.z), SceneDistanceField3D.voxelSize(level: level))
            },
            albedo: volumes.albedo,
            emission: volumes.emission
        )
    }

    /// A storage buffer holding the values; never empty, because a binding needs storage.
    private static func buffer<Element>(_ values: [Element], label: String, device: RenderDevice) -> any Buffer {
        let length = max(values.count * MemoryLayout<Element>.stride, 256)
        let buffer = device.createBuffer(label: label, length: (length + 3) & ~3, options: .storageShared)
        var copy = values
        unsafe copy.withUnsafeMutableBytes { bytes in
            if !values.isEmpty, let base = bytes.baseAddress {
                unsafe buffer.setData(base, byteCount: bytes.count, offset: 0)
            }
        }
        return buffer
    }
}

/// Data shared by every placement, such as the samples of the mesh fields.
struct SharedData3D<Element> {
    var values: [Element]
    /// Changes whenever ``values`` changes.
    var revision: Int
    /// Changes only when ``values`` is packed again; between them, values are only appended.
    var layout: Int

    init(_ values: [Element], revision: Int, layout: Int) {
        self.values = values
        self.revision = revision
        self.layout = layout
    }
}

/// A storage buffer holding shared data. Appended values are written after the ones already there, so that a
/// new field does not copy every field again; a buffer that frames in flight may still read is never rewritten.
struct UploadedData3D {
    let buffer: any Buffer
    let revision: Int
    let layout: Int
    let count: Int
    let capacity: Int

    /// The buffer for the data, written again only where it changed.
    static func upload<Element>(_ data: SharedData3D<Element>, into uploaded: inout Self?, label: String, device: RenderDevice) -> any Buffer {
        if let current = uploaded, current.revision == data.revision {
            return current.buffer
        }
        let stride = MemoryLayout<Element>.stride
        if let current = uploaded, current.layout == data.layout, current.count <= data.values.count, data.values.count <= current.capacity {
            data.values.withUnsafeBytes { bytes in
                let start = current.count * stride
                if let base = bytes.baseAddress, bytes.count > start {
                    unsafe current.buffer.setData(UnsafeMutableRawPointer(mutating: base + start), byteCount: bytes.count - start, offset: start)
                }
            }
            uploaded = Self(buffer: current.buffer, revision: data.revision, layout: data.layout, count: data.values.count, capacity: current.capacity)
            return current.buffer
        }
        // Room to grow, so that the next appended fields fit.
        let capacity = max(data.values.count + data.values.count / 2, 256 / stride)
        let buffer = device.createBuffer(label: label, length: (capacity * stride + 3) & ~3, options: .storageShared)
        data.values.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress, !bytes.isEmpty {
                // The buffer only reads the values.
                unsafe buffer.setData(UnsafeMutableRawPointer(mutating: base), byteCount: bytes.count, offset: 0)
            }
        }
        uploaded = Self(buffer: buffer, revision: data.revision, layout: data.layout, count: data.values.count, capacity: capacity)
        return buffer
    }
}

/// Matches `Brick` in `scene_distance_field_3d.wesl`.
private struct GPUBrick {
    var storage: SIMD4<Int32>
    var coordinate: SIMD4<Int32>

    init(_ brick: SceneDistanceField3D.BrickUpdate, firstInstance: Int) {
        storage = SIMD4(Int32(brick.storage.x), Int32(brick.storage.y), Int32(brick.storage.z), Int32(firstInstance))
        coordinate = SIMD4(Int32(brick.coordinate.x), Int32(brick.coordinate.y), Int32(brick.coordinate.z), Int32(brick.instances.count))
    }
}

/// Matches `Instance` in `scene_distance_field_3d.wesl`.
private struct GPUInstance {
    var worldToLocal: Transform3D
    var resolution: SIMD4<UInt32>
    var minimum: Vector4
    var range: Vector4
    var surface: SIMD4<UInt32>
    var surfaceMinimum: Vector4
    var flags: Vector4

    init(_ instance: SceneDistanceFieldInstance3D) {
        let matrix = instance.transform
        worldToLocal = matrix.inverse
        let field = instance.field
        resolution = SIMD4(UInt32(field.resolution.x), UInt32(field.resolution.y), UInt32(field.resolution.z), UInt32(field.dataOffset))
        minimum = Vector4(field.minimum.x, field.minimum.y, field.minimum.z, field.voxelSize)
        // The smallest axis scale keeps local distances conservative in world space.
        let scale = min(matrix.x.xyz.length, matrix.y.xyz.length, matrix.z.xyz.length)
        range = Vector4(field.range, scale, 0, 0)
        if let surface = instance.surface {
            self.surface = SIMD4(UInt32(surface.resolution.x), UInt32(surface.resolution.y), UInt32(surface.resolution.z), UInt32(surface.dataOffset))
            surfaceMinimum = Vector4(surface.minimum.x, surface.minimum.y, surface.minimum.z, surface.voxelSize)
        } else {
            self.surface = .zero
            surfaceMinimum = Vector4(0, 0, 0, 1)
        }
        flags = Vector4(instance.contributesLight ? 1 : 0, instance.occludes ? 1 : 0, 0, 0)
    }
}
