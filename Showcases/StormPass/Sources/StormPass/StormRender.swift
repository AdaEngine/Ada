import AdaEngine

@_spi(Internal) import AdaRender

import Math

// Render graph errors must also reach the CLI, even in optimised builds.
import Synchronization

final class RenderStatus: Resource, Sendable {
    private let state = Mutex<(drawn: Bool, failure: String?)>((false, nil))
    // Publish pose and scene time together across the pipelined render boundary.
    private let liveFrame = Mutex<FilmFrame?>(nil)
    func publish(_ frame: FilmFrame) { liveFrame.withLock { $0 = frame } }
    var flight: FilmFrame? { liveFrame.withLock { $0 } }

    var failed: Bool { state.withLock { $0.failure != nil } }
    var ready: Bool { state.withLock { $0.drawn && $0.failure == nil } }
    func recordDraw() { state.withLock { $0.drawn = true } }
    func fail(_ message: String) { state.withLock { $0.failure = $0.failure ?? message } }

    func validate() throws {
        let result = state.withLock { $0 }
        if let message = result.failure { throw StormError.unavailable(message) }
        guard result.drawn else { throw StormError.unavailable("No complete landscape draw. Check shader compilation and the main 3D graph.") }
    }
}
struct StormPlugin: Plugin {
    let status: RenderStatus
    func setup(in app: borrowing AppWorlds) {
        guard let renderWorld = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        renderWorld.insertResource(status)
        renderWorld.insertResource(StormBuffers())
        do {
            try renderWorld.getRefResource(RenderGraph.self).wrappedValue.updateSubgraph(by: .main3D) { graph in
                graph.addNode(StormNode(status: status))
                graph.addNodeEdge(from: Particles3DRenderNode.self, to: StormNode.self)
                graph.addNodeEdge(from: StormNode.self, to: AutoExposure3DRenderNode.self)
                graph.addNodeEdge(from: StormNode.self, to: ScreenSpaceReflectionRenderNode.self)
            }
        } catch {
            status.fail("Storm Pass requires the main 3D graph. \(error)")
        }
    }
}
private struct StormNode: RenderNode {
    let status: RenderStatus
    static let name: RenderNodeLabel = "StormPass.Landscape"
    @Query<Entity, RenderViewTarget, ExtractedCameraSource> private var views
    @Res<ExtractedEnvironment3D> private var environments
    @ResMut<StormBuffers> private var buffers
    @Res<Render3DPerformanceMetrics?> private var metrics

    init(status: RenderStatus) { self.status = status }

    func update(from world: World) {
        views.update(from: world)
        _environments.update(from: world)
        _buffers.update(from: world)
        _metrics.update(from: world)
    }

    func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard !status.failed, let view = context.viewEntity else {
            return []
        }
        views.forEach { entity, target, source in
            guard entity == view, let color = target.sceneColor3DTexture,
                let time = environments.environments[source.entityId]?.atmosphere.clouds.time
            else { return }
            do {
                if try buffers.render(color, time: time, flight: status.flight, context: renderContext, metrics: metrics) {
                    status.recordDraw()
                }
            } catch {
                status.fail("Unable to draw Storm Pass. Check the Scans resource bundle and SAGA support. " + String(describing: error))
            }
        }
        return []
    }
}
enum StormError: Error {
    case unavailable(String)
    case invalidArguments(String)
}
private struct DrawGroup: Sendable {
    let vertices: BufferData<LandscapeVertex>
    let indices: BufferData<UInt32>

    init(_ geometry: Geometry, _ name: String, device: RenderDevice) {
        var points = BufferData(label: name, elements: geometry.vertices)
        var triangles = BufferData(label: name, elements: geometry.indices)
        points.write(to: device)
        triangles.write(to: device)
        vertices = points
        indices = triangles
    }
}
struct SecondarySize {
    static func dimension(_ pixels: Int, divisor: Int) -> Int {
        max(1, (pixels + divisor - 1) / divisor)
    }
}
private struct SecondaryView: Sendable {
    let pipeline: RenderPipeline
    let divisor: Int
    let label: String
    var image: RenderTexture?
    var depth: RenderTexture?

    mutating func resize(for size: SizeInt) {
        let target = SizeInt(
            width: SecondarySize.dimension(size.width, divisor: divisor),
            height: SecondarySize.dimension(size.height, divisor: divisor)
        )
        guard image?.size != target else {
            return
        }
        image = RenderTexture(size: target, scaleFactor: 1, format: .rgba_16f, debugLabel: label)
        depth = RenderTexture(size: target, scaleFactor: 1, format: .depth_32f_stencil8, debugLabel: label + " depth")
    }

    func draw(
        _ context: RenderContext,
        geometry: [DrawGroup],
        constants: BufferData<FilmFrame>,
        noise: Texture2D,
        terrainField: Texture2D? = nil,
        metrics: Render3DPerformanceMetrics?
    ) throws {
        guard let image, let depth else { throw StormError.unavailable(label) }
        let command = context.commandQueue.makeCommandBuffer()
        command.label = label
        let pass = command.beginRenderPass(
            .init(
                label: label,
                colorAttachments: [.init(texture: image, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .clear)],
                depthStencilAttachment: .init(
                    texture: depth,
                    depthOperation: .init(loadAction: .clear, storeAction: .dontCare),
                    stencilOperation: .init(loadAction: .clear, storeAction: .dontCare)
                )
            )
        )
        pass.setViewport(Rect(x: 0, y: 0, width: Float(image.size.width), height: Float(image.size.height)))
        pass.setRenderPipelineState(pipeline)
        pass.setVertexBuffer(constants, offset: 0, slot: 3)
        pass.setFragmentBuffer(constants, offset: 0, slot: 3)
        if let terrainField {
            pass.setResourceSet(.init(bindings: [
                .init(binding: 1, shaderStages: .fragment, resource: .texture(noise)),
                .init(binding: 2, shaderStages: .fragment, resource: .sampler(noise.sampler)),
                .init(binding: 18, shaderStages: .fragment, resource: .texture(terrainField))
            ]), index: 0)
        } else {
            pass.setResourceSet(
                .init(bindings: [
                    .init(binding: 1, shaderStages: .fragment, resource: .texture(noise)),
                    .init(binding: 2, shaderStages: .fragment, resource: .sampler(noise.sampler)),
                ]),
                index: 0
            )
        }
        for group in geometry {
            pass.setVertexBuffer(group.vertices, offset: 0, slot: 0)
            pass.setIndexBuffer(group.indices, indexFormat: .uInt32)
            pass.drawIndexed(indexCount: group.indices.count, indexBufferOffset: 0, instanceCount: 1)
        }
        pass.endRenderPass()
        if let metrics {
            command.addCompletedTimingHandler { [label] in metrics.record(pass: label, seconds: $0) }
        }
        command.commit()
    }
}
private struct StormBuffers: Resource {
    private var reflection: SecondaryView?
    private var fog: SecondaryView?
    private var banks: [DrawGroup] = []
    private var slopes: [DrawGroup] = []
    private var cloudGeometry: [DrawGroup] = []
    private var terrainField: Texture2D?
    private var nordic: Nordic?
    private var cover: HighlandSurface?
    private var coverKey: SIMD2<Int>?
    private var tiles: [SIMD2<Int>: DrawGroup] = [:]
    private var meadow: [DrawGroup] = []

    private mutating func updateMeadow(eye: Quad, device: RenderDevice) {
        guard let cover else {
            return
        }
        let size = HighlandSurface.tileSize
        let key = SIMD2<Int>(Int(floor(eye.x / size)), Int(floor(eye.z / size)))
        if key == coverKey {
            return
        }
        var nearby: [SIMD2<Int>: DrawGroup] = [:]
        meadow.removeAll(keepingCapacity: true)
        for z in -2...2 {
            for x in -2...2 {
                let cell = key &+ SIMD2<Int>(x, z)
                if let group = tiles[cell] {
                    nearby[cell] = group
                    meadow.append(group)
                } else {
                    var geometry = cover.tile(cell)
                    nordic?.scatter(cell, on: cover, into: &geometry)
                    guard !geometry.indices.isEmpty else { continue }
                    let patch = DrawGroup(geometry, "Turf", device: device)
                    nearby[cell] = patch
                    meadow.append(patch)
                }
            }
        }
        tiles = nearby
        coverKey = key
    }
    private var scans: [Texture2D] = []
    private var noise: Texture2D?
    private var bake: (any ComputePipelineState)?
    private var rain: RenderPipeline?
    private var surface: RenderPipeline?
    private var depth: RenderTexture?
    private enum Layer { case rover, moss, stones, ridge, flock, valley, vessel, drops }
    private var groups: [(Layer, DrawGroup)] = []
    private var constants: [BufferData<FilmFrame>] = []
    private var frame = 0

    mutating func render(_ color: RenderTexture, time: Float, flight: FilmFrame?, context: RenderContext, metrics: Render3DPerformanceMetrics?) throws -> Bool {
        if surface == nil {
            try prepare(context.device, format: color.pixelFormat)
        }
        guard let terrainField, let noise, let bake, let surface, let rain else { throw StormError.unavailable("Missing landscape pipeline") }
        reflection?.resize(for: color.size)
        fog?.resize(for: color.size)
        guard let reflection, let fog, let reflected = reflection.image, let mist = fog.image else {
            throw StormError.unavailable("Missing reflection or mist target")
        }
        if let message = rain.creationFailure ?? bake.creationFailure ?? surface.creationFailure ?? reflection.pipeline.creationFailure ?? fog.pipeline.creationFailure {
            throw StormError.unavailable(message)
        }
        guard rain.isReady && bake.isReady && surface.isReady && reflection.pipeline.isReady && fog.pipeline.isReady else {
            return false
        }
        if frame == 0 {
            let command = context.commandQueue.makeCommandBuffer()
            command.label = "Weather field"
            guard let compute = command.beginComputePass(.init(label: "Bake weather and gravel")) else {
                throw StormError.unavailable("Compute unavailable")
            }
            compute.setComputePipelineState(bake)
            compute.setResourceSet(.init(bindings: [.init(binding: 5, resource: .storageTexture(noise, mipLevel: 0))]), index: 0)
            compute.dispatch(threadgroups: [128, 128, 1])
            compute.endComputePass()
            command.commit()
        }
        if depth?.size != color.size {
            depth = RenderTexture(size: color.size, scaleFactor: 1, format: .depth_32f_stencil8, debugLabel: "Storm Pass depth")
        }
        guard let depth else { throw StormError.unavailable("No depth target") }
        let slot = frame % constants.count
        frame += 1
        var state = flight ?? FilmFrame(time: time)
        let time = state.eye.w
        state.aspect = Float(color.size.width) / Float(color.size.height)
        constants[slot].elements[0] = state
        constants[slot].write(to: context.device)
        try reflection.draw(context, geometry: flight == nil && time < 15 ? slopes : banks, constants: constants[slot], noise: noise, metrics: metrics)
        try fog.draw(context, geometry: cloudGeometry, constants: constants[slot], noise: noise, terrainField: terrainField, metrics: metrics)
        let showCover = flight != nil || (time >= 6 && time < 42)
        if showCover { updateMeadow(eye: state.eye, device: context.device) }
        let command = context.commandQueue.makeCommandBuffer()
        command.label = "Storm Pass"
        let pass = command.beginRenderPass(
            .init(
                label: "Storm Pass valley",
                colorAttachments: [.init(texture: color, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .clear)],
                depthStencilAttachment: .init(
                    texture: depth,
                    depthOperation: .init(loadAction: .clear, storeAction: .store),
                    stencilOperation: .init(loadAction: .clear, storeAction: .dontCare)
                )
            )
        )
        pass.setViewport(Rect(x: 0, y: 0, width: Float(color.size.width), height: Float(color.size.height)))
        pass.setRenderPipelineState(surface)
        pass.setVertexBuffer(constants[slot], offset: 0, slot: 3)
        pass.setFragmentBuffer(constants[slot], offset: 0, slot: 3)
        pass.setResourceSet(
            .init(bindings: [
                .init(binding: 1, shaderStages: .fragment, resource: .texture(noise)),
                .init(binding: 2, shaderStages: .fragment, resource: .sampler(noise.sampler)),
                .init(binding: 6, shaderStages: .fragment, resource: .sampler(scans[1].sampler)),
                .init(binding: 7, shaderStages: .fragment, resource: .texture(scans[0])),
                .init(binding: 8, shaderStages: .fragment, resource: .texture(scans[1])),
                .init(binding: 9, shaderStages: .fragment, resource: .texture(scans[2])),
                .init(binding: 10, shaderStages: .fragment, resource: .texture(scans[3])),
                .init(binding: 11, shaderStages: .fragment, resource: .texture(scans[4])),
                .init(binding: 12, shaderStages: .fragment, resource: .texture(scans[5])),
                .init(binding: 13, shaderStages: .fragment, resource: .texture(scans[6])),
                .init(binding: 14, shaderStages: .fragment, resource: .texture(scans[7])),
                .init(binding: 15, shaderStages: .fragment, resource: .texture(scans[8])),
                .init(binding: 16, shaderStages: .fragment, resource: .texture(reflected)),
                .init(binding: 17, shaderStages: .fragment, resource: .texture(mist)),
                .init(binding: 19, shaderStages: .fragment, resource: .texture(scans[nordic == nil ? 5 : 9])),
                .init(binding: 20, shaderStages: .fragment, resource: .texture(scans[nordic == nil ? 6 : 10])),
            ]),
            index: 0
        )
        if showCover {
            for tile in meadow {
                pass.setVertexBuffer(tile.vertices, offset: 0, slot: 0)
                pass.setIndexBuffer(tile.indices, indexFormat: .uInt32)
                pass.drawIndexed(indexCount: tile.indices.count, indexBufferOffset: 0, instanceCount: 1)
            }
        }
        for (layer, group) in groups {
            // The camera is past the shelf before it can see individual bank stones.
            if layer == .moss {
                if flight == nil && (time < 15 || time >= 20) { continue }
                if !MossBank.visible(from: state.eye) { continue }
            }
            if layer == .stones && flight == nil && time < 15 { continue }
            if layer == .ridge && flight == nil && (time < 6 || time >= 15) { continue }
            if layer == .flock && time >= 10 { continue }
            if layer == .vessel && state.contact.w == 0 { continue }
            if layer == .drops {
                if state.contact.x == 0 { continue }
                pass.setRenderPipelineState(rain)
                pass.setVertexBuffer(constants[slot], offset: 0, slot: 3)
            }
            pass.setVertexBuffer(group.vertices, offset: 0, slot: 0)
            pass.setIndexBuffer(group.indices, indexFormat: .uInt32)
            pass.drawIndexed(indexCount: group.indices.count, indexBufferOffset: 0, instanceCount: 1)
        }
        pass.endRenderPass()
        if let metrics {
            command.addCompletedTimingHandler { metrics.record(pass: "valley", seconds: $0) }
        }
        command.commit()
        return true
    }

    private mutating func prepare(_ device: RenderDevice, format: PixelFormat) throws {
        let vertex = Shader(source: stormShader, entryPoint: "landscape", stage: .vertex)
        let fragment = Shader(source: stormShader, entryPoint: "shade", stage: .fragment)
        let compute = Shader(source: stormShader, entryPoint: "bakeNoise", stage: .compute)
        let effects = stormShader + "\n" + weatherShader
        let mirror = Shader(source: effects, entryPoint: "mirrorVertex", stage: .vertex)
        let banksShader = Shader(source: effects, entryPoint: "reflectBanks", stage: .fragment)
        let mist = Shader(source: effects, entryPoint: "valleyFog", stage: .fragment)
        let drops = Shader(source: effects, entryPoint: "rainVertex", stage: .vertex)
        let streaks = Shader(source: effects, entryPoint: "rainFragment", stage: .fragment)
        for shader in [vertex, fragment, compute, mirror, banksShader, mist, drops, streaks] { try shader.compile() }
        var layout = VertexDescriptor()
        for (i, name) in ["point", "normal", "material"].enumerated() {
            layout.attributes[i] = .attribute(.vector4, name: name, bufferIndex: 0, offset: i * 16)
        }
        layout.layouts[0] = .init(stride: MemoryLayout<LandscapeVertex>.stride, stepFunction: .perVertex)
        bake = device.createComputePipeline(from: .init(shader: compute, debugName: "Weather field"))
        func makePipeline(_ vertex: Shader, _ fragment: Shader, _ format: PixelFormat, _ name: String, transparent: Bool = false) -> RenderPipeline {
            device.createRenderPipeline(
                from: .init(
                    vertex: vertex,
                    fragment: fragment,
                    debugName: name,
                    backfaceCulling: false,
                    vertexDescriptor: layout,
                    depthStencilDescriptor: .init(isDepthTestEnabled: true, isDepthWriteEnabled: !transparent, depthCompareOperator: .lessOrEqual),
                    depthPixelFormat: .depth_32f_stencil8,
                    colorAttachments: [.init(format: format, isBlendingEnabled: transparent)]
                )
            )
        }
        let pipeline = makePipeline(vertex, fragment, format, "Storm Pass")
        rain = makePipeline(drops, streaks, format, "Windblown rain", transparent: true)
        let river = makePipeline(mirror, banksShader, .rgba_16f, "River reflection")
        let air = makePipeline(vertex, mist, .rgba_16f, "Ground mist")
        reflection = SecondaryView(pipeline: river, divisor: 2, label: "reflection")
        fog = SecondaryView(pipeline: air, divisor: 3, label: "mist")
        noise = Texture2D(
            descriptor: TextureDescriptor(
                width: 1024,
                height: 1024,
                pixelFormat: .rgba_16f,
                textureUsage: [.read, .storage],
                textureType: .texture2D,
                debugLabel: "Storm field",
                samplerDescription: .init(minFilter: .linear, magFilter: .linear, mipFilter: .notMipmapped, addressModeU: .repeat, addressModeV: .repeat)
            )
        )
        let slots = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
        constants = (0..<slots).map { _ in BufferData(label: "Shot", elements: [FilmFrame(time: 0)]) }
        nordic = try Nordic.load()
        scans = try Scans.materials(nordic: nordic != nil)
        var rover = Geometry.vehicle()
        let instruments = try Scans.meshes("instruments", count: 1)[0]
        rover.place(instruments, at: .zero, scale: [1, 1, 1], angle: 0, material: [0.29, 0.32, 0.32, -1], kind: 3)
        let roverGroup = DrawGroup(rover, "Survey rover", device: device)
        let moss = try MossBank.build(nordic: nordic)
        let mossGroup = DrawGroup(moss, "Mossy bank", device: device)
        let stonesMesh = try Valley.stones(detailedBank: true)
        let ridgeMesh = try Valley.grassyRidge()
        let stonesGroup = DrawGroup(stonesMesh, "Basalt and sedges", device: device)
        let ridge = DrawGroup(ridgeMesh, "Grass and stones on the ridge", device: device)
        let birds = DrawGroup(Contact.flock(), "Coastal birds", device: device)
        var terrain = Valley.terrain(rocks: stonesMesh.footprints + ridgeMesh.footprints + moss.footprints)
        let ground = HighlandSurface(terrain)
        cover = ground
        terrainField = ground.atmosphere()
        try Valley.cliffs(&terrain)
        terrain.quad([-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1], kind: -1, data: .zero)
        let valleyGroup = DrawGroup(terrain, "Valley and sky", device: device)
        let vesselGroup = DrawGroup(Contact.vessel(), "Contact", device: device)
        let dropsGroup = DrawGroup(Contact.shower(), "Rain", device: device)
        groups = [
            (.rover, roverGroup), (.moss, mossGroup), (.stones, stonesGroup), (.ridge, ridge), (.flock, birds),
            (.valley, valleyGroup), (.vessel, vesselGroup), (.drops, dropsGroup)
        ]
        let relief = DrawGroup(Valley.terrain(reduced: true), "Reduced slopes", device: device)
        let stones = try DrawGroup(Valley.stones(reflecting: true), "Reflected rocks", device: device)
        var sky = Geometry()
        sky.quad([-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1], kind: -1, data: .zero)
        cloudGeometry = [relief, DrawGroup(sky, "Clouds above ridgelines", device: device)]
        slopes = [relief]
        banks = [roverGroup, stones, relief]
        surface = pipeline
    }
}
