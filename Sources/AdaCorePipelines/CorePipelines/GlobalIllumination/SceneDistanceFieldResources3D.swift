import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math
import Synchronization

/// What a view needs to trace its scene distance field.
struct SceneDistanceFieldFrame3D {
    /// One volume per level.
    let levels: [Texture2D]
    /// xyz: the first voxel covered by the level, w: voxel size.
    let windows: [Vector4]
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
        var isCleared = false
    }

    static let bytesPerView = SceneDistanceField3D.levelCount * SceneDistanceField3D.resolution * SceneDistanceField3D.resolution
        * SceneDistanceField3D.resolution * MemoryLayout<Float>.stride

    let timing = GlobalIlluminationTiming3D()
    private(set) var volumes: [Entity.ID: Volumes] = [:]
    private(set) var frames: [Entity.ID: SceneDistanceFieldFrame3D] = [:]
    private var pipeline: (any ComputePipelineState)?
    private var attemptedPipeline = false
    private var meshData: (revision: Int, buffer: any Buffer)?
    private var uniforms = FrameUniformCache3D<Vector4>()

    /// Nil when the device cannot run compute passes.
    mutating func composePipeline(device: RenderDevice) -> (any ComputePipelineState)? {
        if attemptedPipeline {
            return pipeline
        }
        attemptedPipeline = true
        guard device.supportsComputePasses,
            let shader = CorePipelineShaders.loadRequiredBuiltin("scene_distance_field_3d").asset.getShader(for: .compute)
        else {
            return nil
        }
        pipeline = device.createComputePipeline(from: ComputePipelineDescriptor(shader: shader, debugName: "Scene distance field"))
        return pipeline
    }

    mutating func volumes(view: Entity.ID) -> Volumes {
        if let existing = volumes[view] {
            return existing
        }
        let created = Volumes(
            levels: (0..<SceneDistanceField3D.levelCount).map { level in
                var descriptor = TextureDescriptor(
                    width: SceneDistanceField3D.resolution,
                    height: SceneDistanceField3D.resolution,
                    pixelFormat: .r32f,
                    textureUsage: [.read, .storage],
                    textureType: .texture3D
                )
                descriptor.depth = SceneDistanceField3D.resolution
                descriptor.debugLabel = "Scene distance field level \(level)"
                return Texture2D(descriptor: descriptor)
            }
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
        }
    }

    /// Writes the bricks of the update. Returns false when nothing could be encoded.
    mutating func encode(
        _ update: SceneDistanceField3D.Update,
        meshData samples: [Int16],
        revision: Int,
        view: Entity.ID,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> Bool {
        var target = volumes(view: view)
        if target.isCleared {
            publish(target, update: update, view: view)
        }
        guard !update.bricks.isEmpty || !target.isCleared, let pipeline = composePipeline(device: device),
            let pass = command.beginComputePass(ComputePassDescriptor(label: "Scene distance field"))
        else {
            return false
        }
        defer { pass.endComputePass() }
        pass.setComputePipelineState(pipeline)
        let data = meshBuffer(samples, revision: revision, device: device)
        let instances = Self.buffer(update.instances.map(GPUInstance.init), label: "Scene distance field instances", device: device)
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
            guard clears || !bricks.isEmpty else {
                continue
            }
            let shared: [ComputeResourceSet.Binding] = [
                .init(binding: 0, resource: .storageTexture(target.levels[level], mipLevel: 0)),
                .init(binding: 1, resource: .buffer(Self.buffer(bricks, label: "Scene distance field bricks", device: device))),
                .init(binding: 2, resource: .buffer(Self.buffer(brickInstances, label: "Scene distance field lists", device: device))),
                .init(binding: 3, resource: .buffer(instances)),
                .init(binding: 4, resource: .buffer(data))
            ]
            func dispatch(clear: Bool, threadgroups: SIMD3<Int>) {
                let constants = uniforms.write(Vector4(voxel, far, clear ? 1 : 0, 0), view: view, pass: level * 2 + (clear ? 1 : 0), device: device)
                guard let buffer = constants.buffer else {
                    return
                }
                pass.setResourceSet(ComputeResourceSet(bindings: shared + [.init(binding: 5, resource: .buffer(buffer))]), index: 0)
                pass.dispatch(threadgroups: threadgroups)
            }
            if clears {
                let groups = SceneDistanceField3D.resolution / 4
                dispatch(clear: true, threadgroups: SIMD3(groups, groups, groups))
            }
            if !bricks.isEmpty {
                // Eight 4x4x4 workgroups per brick.
                dispatch(clear: false, threadgroups: SIMD3(8, bricks.count, 1))
            }
        }
        target.isCleared = true
        volumes[view] = target
        publish(target, update: update, view: view)
        return true
    }

    private mutating func publish(_ volumes: Volumes, update: SceneDistanceField3D.Update, view: Entity.ID) {
        frames[view] = SceneDistanceFieldFrame3D(
            levels: volumes.levels,
            windows: update.firstVoxels.enumerated().map { level, first in
                Vector4(Float(first.x), Float(first.y), Float(first.z), SceneDistanceField3D.voxelSize(level: level))
            }
        )
    }

    private mutating func meshBuffer(_ samples: [Int16], revision: Int, device: RenderDevice) -> any Buffer {
        if let meshData, meshData.revision == revision {
            return meshData.buffer
        }
        let buffer = Self.buffer(samples, label: "Mesh distance fields", device: device)
        meshData = (revision, buffer)
        return buffer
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

    init(_ instance: SceneDistanceFieldInstance3D) {
        let matrix = instance.transform
        worldToLocal = matrix.inverse
        let field = instance.field
        resolution = SIMD4(UInt32(field.resolution.x), UInt32(field.resolution.y), UInt32(field.resolution.z), UInt32(field.dataOffset))
        minimum = Vector4(field.minimum.x, field.minimum.y, field.minimum.z, field.voxelSize)
        // The smallest axis scale keeps local distances conservative in world space.
        let scale = min(matrix.x.xyz.length, matrix.y.xyz.length, matrix.z.xyz.length)
        range = Vector4(field.range, scale, 0, 0)
    }
}
