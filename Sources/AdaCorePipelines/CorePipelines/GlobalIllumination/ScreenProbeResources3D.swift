import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Foundation
import Math

/// Internal switches of the screen probes, for tests that compare the guided trace with the unguided one. A render
/// world without it guides the rays and filters the pixels' light over time.
struct ScreenProbeTuning3D: Resource {
    /// Guide each probe's rays toward the bright directions of its history (research.md R5).
    var guidesRays = true
    /// Blend each pixel's resolved light with its history (research.md R14). Without it the image shows the probes'
    /// own light, as the tests of the probes' temporal behaviour measure it.
    var filtersPixels = true
}

/// Matches `ProbeGrid` in the `screen_probe_*_3d.wesl` passes.
struct ScreenProbeGridUniform: Sendable {
    /// x, y: tile columns and rows; z: extra probe budget; w: frame.
    var tiles: SIMD4<UInt32>
    /// x: 1 when the previous frame's probes are a history of this one; y: 1 when the evaluation marks the probes;
    /// z: 1 when the rays follow the history (research.md R5); w: 1 when the previous frame's resolved pixel light is
    /// a history of this one (research.md R14).
    var history: SIMD4<UInt32>
}

/// The GPU resources of one view's screen probes (data-model.md "Probe grid" and "Probe light").
///
/// Unchecked because of the mutable frame state (`index`, `frame`, `evaluated`): only the render graph touches it,
/// while it encodes and binds the passes of a frame. ``Render3DGlobalIlluminationStatistics`` hands the set to other
/// tasks, which may read only its constants (`grid`, `counters`); keep any new cross-task access to those.
final class ScreenProbeSet3D: @unchecked Sendable {
    let grid: ScreenProbeGrid3D
    /// Probe and tile records of this frame and the previous one, alternating.
    let probes: [any Buffer]
    let tiles: [any Buffer]
    /// Extra probes claimed, probes whose history was rejected, valid probes.
    let counters: any Buffer
    /// Sixteen zero bytes that reset the counters at the start of each frame.
    let zeros: any Buffer
    /// Traced light (bounced light in rgb, visible sky in alpha) and hit distance, 8x8 texels per probe.
    let radiance: RenderTexture
    let distance: RenderTexture
    /// The spatially filtered light and the two histories.
    let filtered: RenderTexture
    let history: [RenderTexture]
    /// L1 harmonics of red, green, blue and the visible sky, four texels per probe.
    let harmonics: RenderTexture
    /// The probe light resolved at every half-resolution pixel and filtered over time, which the shading passes read.
    var pixels: ScreenProbePixels3D?
    /// Sky visibility and indirect light evaluated at every half-resolution pixel, for the debug views only.
    var evaluated: (sky: RenderTexture, indirect: RenderTexture)?
    var index = 0
    var frame: UInt32 = 0

    init(grid: ScreenProbeGrid3D, device: RenderDevice) {
        self.grid = grid
        func buffer(_ label: String, _ length: Int) -> any Buffer {
            device.createBuffer(label: label, length: (length + 15) & ~15, options: .storageShared)
        }
        probes = (0..<2).map { buffer("Screen probes \($0)", grid.probeCapacity * ScreenProbeGrid3D.probeRecordBytes) }
        tiles = (0..<2).map { buffer("Screen probe tiles \($0)", grid.tileCount * ScreenProbeGrid3D.tileRecordBytes) }
        counters = buffer("Screen probe counters", ScreenProbeGrid3D.counterBytes)
        let zero = [UInt8](repeating: 0, count: ScreenProbeGrid3D.counterBytes)
        zeros = unsafe zero.withUnsafeBytes { raw in
            // The counter record is never empty, so the address exists; a plain buffer keeps the type total.
            guard let base = raw.baseAddress else {
                return device.createBuffer(label: "Screen probe counter reset", length: raw.count, options: .storageShared)
            }
            return unsafe device.createBuffer(label: "Screen probe counter reset", bytes: base, length: raw.count, options: .storageShared)
        }
        func texture(_ size: SizeInt, _ format: PixelFormat, _ label: String) -> RenderTexture {
            RenderTexture(size: size, scaleFactor: 1, format: format, debugLabel: label, usage: [.read, .storage])
        }
        radiance = texture(grid.lightAtlasSize, .rgba_16f, "Screen probe light")
        distance = texture(grid.lightAtlasSize, .r32f, "Screen probe hit distance")
        filtered = texture(grid.lightAtlasSize, .rgba_16f, "Filtered screen probe light")
        history = (0..<2).map { texture(grid.lightAtlasSize, .rgba_16f, "Screen probe history \($0)") }
        harmonics = texture(grid.harmonicsAtlasSize, .rgba_16f, "Screen probe harmonics")
    }

    /// The counters of the last completed frame, downloaded on request.
    func counters() async throws -> ScreenProbeCounters? {
        let data = try await counters.readData()
        guard data.count >= 12 else {
            return nil
        }
        let words = unsafe data.withUnsafeBytes { raw in
            (0..<3).map { unsafe raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        }
        return ScreenProbeCounters(
            validProbes: Int(words[2]),
            extraProbes: min(Int(words[0]), grid.extraBudget),
            rejectedHistory: Int(words[1])
        )
    }
}

/// What the probe evaluation pass writes for a debug view.
enum ScreenProbeEvaluation3D: Equatable {
    /// The sky visibility and the indirect light at every half-resolution pixel.
    case light
    /// The indirect light, dimmed, with the probes marked on it.
    case markers
}

/// The screen probes of the views that trace dynamic global illumination, and the passes that place, trace and project
/// them (research.md R3, R4, R7).
struct ScreenProbeResources3D: Sendable {
    private(set) var views = ScreenProbeViews3D<ScreenProbeSet3D>()
    private var placePipeline: (any ComputePipelineState)?
    private var extraPipeline: (any ComputePipelineState)?
    private var tracePipeline: (any ComputePipelineState)?
    private var evaluatePipeline: (any ComputePipelineState)?
    private var filterPipeline: (any ComputePipelineState)?
    private var historyPipeline: (any ComputePipelineState)?
    private var resolvePipeline: (any ComputePipelineState)?
    private var attemptedPipelines = false
    private var uniforms = FrameUniformCache3D<ScreenProbeGridUniform>()

    /// GPU bytes of every view's probes.
    var memoryBytes: Int { views.memoryBytes }

    func probes(view: Entity.ID) -> ScreenProbeSet3D? {
        views.views[view]?.resources
    }

    mutating func remove(view: Entity.ID) {
        views.remove(view: view)
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        views.retain(active)
        uniforms.retainViews(Array(active))
    }

    /// Nil when the device cannot run compute passes.
    mutating func pipelines(device: RenderDevice) -> [any ComputePipelineState]? {
        if !attemptedPipelines {
            attemptedPipelines = true
            guard device.supportsComputePasses else {
                return nil
            }
            func pipeline(_ defines: [String], _ name: String) -> (any ComputePipelineState)? {
                let path = "Shaders/\(name).wesl"
                let module: ShaderModule = defines.isEmpty
                    ? CorePipelineShaders.loadRequiredBuiltin(name).asset
                    : ShaderModule.loadRequiredBuiltinVariant(at: path, from: .adaModule, defines: defines).asset
                guard let shader = module.getShader(for: .compute) else {
                    return nil
                }
                return device.createComputePipeline(from: ComputePipelineDescriptor(shader: shader, debugName: "\(name) \(defines.joined())"))
            }
            placePipeline = pipeline([], "screen_probe_place_3d")
            extraPipeline = pipeline(["ADA_EXTRA_PROBES"], "screen_probe_place_3d")
            tracePipeline = pipeline([], "screen_probe_trace_3d")
            evaluatePipeline = pipeline(["ADA_PROBE_EVALUATE"], "screen_probe_trace_3d")
            filterPipeline = pipeline([], "screen_probe_filter_3d")
            historyPipeline = pipeline([], "screen_probe_history_3d")
            resolvePipeline = pipeline([], "screen_probe_resolve_3d")
        }
        let all = [placePipeline, extraPipeline, tracePipeline, evaluatePipeline, filterPipeline, historyPipeline, resolvePipeline]
        let ready = all.compactMap { $0 }
        return ready.count == all.count ? ready : nil
    }

    /// What the device reported if a probe pass could not be created.
    mutating func pipelineFailure(device: RenderDevice) -> String? {
        _ = pipelines(device: device)
        return GlobalIlluminationConditions3D.creationFailure(
            of: [placePipeline, extraPipeline, tracePipeline, evaluatePipeline, filterPipeline, historyPipeline, resolvePipeline]
        )
    }

    /// What the probe passes read: the bindings of the field and the surface cache in `global_illumination_trace_3d`
    /// for the trace, the half-resolution prepass and the view uniform.
    struct Inputs {
        var field: [ComputeResourceSet.Binding]
        var depth: Texture2D
        var normal: Texture2D
        var view: any Buffer
    }

    /// Places, traces, filters and projects the view's probes; evaluates them at every pixel when a debug view shows
    /// them. `continuous` is false after a camera cut, when the previous frame's probes are no history (research.md
    /// R13). Nil when the passes are not ready or the view has no pixels.
    @discardableResult
    mutating func encode(
        view: Entity.ID,
        renderSize: SizeInt,
        inputs: Inputs,
        continuous: Bool,
        tuning: ScreenProbeTuning3D,
        evaluate: ScreenProbeEvaluation3D?,
        command: any CommandBuffer,
        device: RenderDevice
    ) -> ScreenProbeSet3D? {
        guard let pipelines = pipelines(device: device), pipelines.allSatisfy(\.isReady),
            let prepared = views.prepare(view: view, renderSize: renderSize, make: { ScreenProbeSet3D(grid: $0, device: device) })
        else {
            return nil
        }
        let set = prepared.resources
        let grid = prepared.grid
        set.index = 1 - set.index
        set.frame &+= 1
        // New resources hold no history; the first frame after them, or after a cut, starts again.
        let hasHistory = !prepared.isNew && continuous && set.frame > 1
        let half = inputs.depth.size
        let pixelsAreNew = set.pixels?.size != half
        if pixelsAreNew {
            set.pixels = ScreenProbePixels3D(size: half)
        }
        let pixelHistory = hasHistory && !pixelsAreNew && tuning.filtersPixels
        let constants = uniforms.write(
            ScreenProbeGridUniform(
                tiles: SIMD4(UInt32(grid.tiles.width), UInt32(grid.tiles.height), UInt32(grid.extraBudget), set.frame),
                history: SIMD4(hasHistory ? 1 : 0, evaluate == .markers ? 1 : 0, tuning.guidesRays ? 1 : 0, pixelHistory ? 1 : 0)
            ),
            view: view,
            device: device
        )
        guard let gridBuffer = constants.buffer else {
            return nil
        }
        let blit = command.beginBlitPass(BlitPassDescriptor(label: "Screen probe counters"))
        blit.copyBufferToBuffer(source: set.zeros, sourceOffset: 0, destination: set.counters, destinationOffset: 0, size: ScreenProbeGrid3D.counterBytes)
        blit.endBlitPass()

        let records: [ComputeResourceSet.Binding] = [
            .init(binding: 40, resource: .buffer(gridBuffer)),
            .init(binding: 41, resource: .buffer(set.probes[set.index])),
            .init(binding: 42, resource: .buffer(set.tiles[set.index])),
            .init(binding: 43, resource: .buffer(set.counters))
        ]
        let placeBindings = [
            ComputeResourceSet.Binding(binding: 0, resource: .sampledTexture(inputs.depth, mipLevel: nil)),
            .init(binding: 7, resource: .buffer(inputs.view)),
            .init(binding: 21, resource: .sampledTexture(inputs.normal, mipLevel: nil))
        ] + records
        let tileGroups = SIMD3(grid.tiles.width, grid.tiles.height, 1)
        for (label, pipeline) in [("Screen probe placement", pipelines[0]), ("Extra screen probes", pipelines[1])] {
            guard let pass = command.beginComputePass(ComputePassDescriptor(label: label)) else {
                return nil
            }
            pass.setComputePipelineState(pipeline)
            pass.setResourceSet(ComputeResourceSet(bindings: placeBindings), index: 0)
            pass.dispatch(threadgroups: tileGroups)
            pass.endComputePass()
        }
        guard let trace = command.beginComputePass(ComputePassDescriptor(label: "Screen probe trace")) else {
            return nil
        }
        // The trace follows the previous frame's history (research.md R5), as the temporal pass blends it.
        let previous = 1 - set.index
        trace.setComputePipelineState(pipelines[2])
        trace.setResourceSet(
            ComputeResourceSet(bindings: inputs.field + [
                .init(binding: 40, resource: .buffer(gridBuffer)),
                .init(binding: 41, resource: .buffer(set.probes[set.index])),
                .init(binding: 43, resource: .buffer(set.counters)),
                .init(binding: 44, resource: .storageTexture(set.radiance, mipLevel: 0)),
                .init(binding: 45, resource: .storageTexture(set.distance, mipLevel: 0)),
                .init(binding: 52, resource: .buffer(set.probes[previous])),
                .init(binding: 53, resource: .buffer(set.tiles[previous])),
                .init(binding: 54, resource: .sampledTexture(set.history[previous], mipLevel: nil))
            ]),
            index: 0
        )
        let probeGroups = SIMD3(256, (grid.probeCapacity + 255) / 256, 1)
        trace.dispatch(threadgroups: probeGroups)
        trace.endComputePass()

        // Spatial, then temporal, then the projection to harmonics (research.md R6), each a pass of its own.
        guard let filter = command.beginComputePass(ComputePassDescriptor(label: "Screen probe filter")) else {
            return nil
        }
        filter.setComputePipelineState(pipelines[4])
        filter.setResourceSet(
            ComputeResourceSet(bindings: records + [
                .init(binding: 49, resource: .sampledTexture(set.radiance, mipLevel: nil)),
                .init(binding: 50, resource: .sampledTexture(set.distance, mipLevel: nil)),
                .init(binding: 51, resource: .storageTexture(set.filtered, mipLevel: 0))
            ]),
            index: 0
        )
        filter.dispatch(threadgroups: probeGroups)
        filter.endComputePass()
        guard let history = command.beginComputePass(ComputePassDescriptor(label: "Screen probe history")) else {
            return nil
        }
        history.setComputePipelineState(pipelines[5])
        history.setResourceSet(
            ComputeResourceSet(bindings: records + [
                .init(binding: 7, resource: .buffer(inputs.view)),
                .init(binding: 46, resource: .storageTexture(set.harmonics, mipLevel: 0)),
                .init(binding: 49, resource: .sampledTexture(set.radiance, mipLevel: nil)),
                .init(binding: 51, resource: .sampledTexture(set.filtered, mipLevel: nil)),
                .init(binding: 52, resource: .buffer(set.probes[previous])),
                .init(binding: 53, resource: .buffer(set.tiles[previous])),
                .init(binding: 54, resource: .sampledTexture(set.history[previous], mipLevel: nil)),
                .init(binding: 55, resource: .storageTexture(set.history[set.index], mipLevel: 0))
            ]),
            index: 0
        )
        history.dispatch(threadgroups: probeGroups)
        history.endComputePass()
        guard let pixels = set.pixels, encodePixels(pixels, set: set, grid: gridBuffer, inputs: inputs, pipelines: pipelines, command: command) else {
            return nil
        }

        if evaluate != nil {
            if set.evaluated?.sky.size != half {
                func texture(_ label: String) -> RenderTexture {
                    RenderTexture(size: half, scaleFactor: 1, format: .rgba_16f, debugLabel: label, usage: [.read, .storage])
                }
                set.evaluated = (texture("Evaluated sky visibility"), texture("Evaluated indirect light"))
            }
            if let evaluated = set.evaluated, let pass = command.beginComputePass(ComputePassDescriptor(label: "Screen probe evaluation")) {
                pass.setComputePipelineState(pipelines[3])
                pass.setResourceSet(
                    ComputeResourceSet(bindings: [
                        .init(binding: 0, resource: .sampledTexture(inputs.depth, mipLevel: nil)),
                        .init(binding: 7, resource: .buffer(inputs.view)),
                        .init(binding: 21, resource: .sampledTexture(inputs.normal, mipLevel: nil)),
                        .init(binding: 40, resource: .buffer(gridBuffer)),
                        .init(binding: 65, resource: .buffer(set.probes[set.index])),
                        .init(binding: 66, resource: .buffer(set.tiles[set.index])),
                        .init(binding: 67, resource: .sampledTexture(set.harmonics, mipLevel: nil)),
                        .init(binding: 73, resource: .sampledTexture(pixels.light[set.index], mipLevel: nil)),
                        .init(binding: 47, resource: .storageTexture(evaluated.sky, mipLevel: 0)),
                        .init(binding: 48, resource: .storageTexture(evaluated.indirect, mipLevel: 0))
                    ]),
                    index: 0
                )
                pass.dispatch(threadgroups: SIMD3((half.width + 7) / 8, (half.height + 7) / 8, 1))
                pass.endComputePass()
            }
        } else {
            set.evaluated = nil
        }
        return set
    }

    /// Resolves the probes at every half-resolution pixel and blends the result with the previous frame's (research.md
    /// R14). False when the pass could not begin.
    private func encodePixels(
        _ pixels: ScreenProbePixels3D,
        set: ScreenProbeSet3D,
        grid: any Buffer,
        inputs: Inputs,
        pipelines: [any ComputePipelineState],
        command: any CommandBuffer
    ) -> Bool {
        guard let pass = command.beginComputePass(ComputePassDescriptor(label: "Screen probe resolve")) else {
            return false
        }
        let previous = 1 - set.index
        pass.setComputePipelineState(pipelines[6])
        pass.setResourceSet(
            ComputeResourceSet(bindings: [
                .init(binding: 0, resource: .sampledTexture(inputs.depth, mipLevel: nil)),
                .init(binding: 7, resource: .buffer(inputs.view)),
                .init(binding: 21, resource: .sampledTexture(inputs.normal, mipLevel: nil)),
                .init(binding: 40, resource: .buffer(grid)),
                .init(binding: 65, resource: .buffer(set.probes[set.index])),
                .init(binding: 66, resource: .buffer(set.tiles[set.index])),
                .init(binding: 67, resource: .sampledTexture(set.harmonics, mipLevel: nil)),
                .init(binding: 69, resource: .sampledTexture(pixels.light[previous], mipLevel: nil)),
                .init(binding: 70, resource: .storageTexture(pixels.light[set.index], mipLevel: 0)),
                .init(binding: 71, resource: .sampledTexture(pixels.depth[previous], mipLevel: nil)),
                .init(binding: 72, resource: .storageTexture(pixels.depth[set.index], mipLevel: 0))
            ]),
            index: 0
        )
        pass.dispatch(threadgroups: SIMD3((pixels.size.width + 7) / 8, (pixels.size.height + 7) / 8, 1))
        pass.endComputePass()
        return true
    }

    /// The counters of the view's last completed frame, downloaded on request.
    func counters(view: Entity.ID) async throws -> ScreenProbeCounters? {
        try await probes(view: view)?.counters()
    }
}
