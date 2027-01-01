#if SAGA_NATIVE || (os(macOS) && SAGA_METAL_NATIVE_PASS)
import AdaECS
@_spi(AdaEngine) @_spi(Internal) @testable import AdaRender
#if os(macOS)
import Metal
#endif
import SAGACompiler
import SAGATypes
import Testing

func sagaNativeTestDeviceAvailable() -> Bool {
    #if os(macOS)
    MTLCreateSystemDefaultDevice() != nil
    #else
    SAGAContext.isVulkanAvailable
    #endif
}

@Suite("SAGA indexed indirect rendering", .serialized)
struct SAGAIndexedIndirectTests {
    @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
    func indexedDrawsKeepTheirInstanceOffsetsAndSnapshotReboundUniforms() async throws {
        #if os(macOS)
        let context = try SAGAMetalRenderBackend().context
        #else
        let context = try SAGAContext.vulkan(debugErrors: true)
        #endif
        let device = SAGARenderDevice(context: context)
        let shader = """
            @group(0) @binding(0) var<uniform> tint: vec4f;
            @vertex fn vs(@builtin(vertex_index) vertex: u32, @builtin(instance_index) strip: u32) -> @builtin(position) vec4f {
                let corners = array(vec2f(0, -1), vec2f(1, -1), vec2f(0, 1), vec2f(1, 1));
                let corner = corners[vertex];
                return vec4f((f32(strip) + corner.x) * 0.5 - 1.0, corner.y, 0, 1);
            }
            @fragment fn fs() -> @location(0) vec4f { return tint; }
            """
        let vertex = Shader(source: shader, entryPoint: "vs", stage: .vertex)
        let fragment = Shader(source: shader, entryPoint: "fs", stage: .fragment)
        vertex.compiledShader = try device.compileShader(from: vertex)
        fragment.compiledShader = try device.compileShader(from: fragment)
        let pipeline = device.createRenderPipeline(from: .init(
            vertex: vertex,
            fragment: fragment,
            debugName: "Shared indexed draw bindings",
            backfaceCulling: false,
            depthPixelFormat: .none,
            colorAttachments: [.init(format: .rgba8)]
        ))
        let indices: [UInt32] = [0, 1, 2, 2, 1, 3]
        let uploaded = unsafe indices.withUnsafeBytes { bytes -> (any IndexBuffer)? in
            guard let pointer = unsafe bytes.baseAddress else {
                return nil
            }
            return unsafe device.createIndexBuffer(label: "Strip", format: .uInt32, bytes: pointer, length: bytes.count)
        }
        let index = try #require(uploaded)
        let target = Texture2D(
            gpuTexture: device.createTexture(from: .init(
                width: 16, height: 4, pixelFormat: .rgba8, textureUsage: [.renderTarget, .read], textureType: .texture2D
            )),
            sampler: device.createSampler(from: .init()),
            size: [16, 4]
        )
        let commands = device.createCommandQueue().makeCommandBuffer()
        let pass = commands.beginRenderPass(.init(colorAttachments: [
            .init(texture: target, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        pass.setRenderPipelineState(pipeline)
        pass.setIndexBuffer(index, offset: 0)
        func bind(_ color: SIMD4<Float>) {
            let uniform = device.createUniformBuffer(length: MemoryLayout<SIMD4<Float>>.stride, binding: 0)
            uniform.setData(color)
            pass.setFragmentBuffer(uniform, offset: 0, slot: 0)
        }
        bind([1, 0, 0, 1])
        for strip in [2, 0, 1, 3] {
            if strip == 3 { bind([0, 0, 1, 1]) }
            pass.drawIndexed(indexCount: indices.count, indexBufferOffset: 0, instanceCount: 1, firstInstance: strip)
        }
        pass.endRenderPass()
        commands.commit()
        let image = try #require(try await device.readImage(from: target))
        for x in [2, 6, 10] { #expect(image.getPixel(x: x, y: 2) == .red) }
        #expect(image.getPixel(x: 14, y: 2) == .blue)
        #expect(context.errorLog.all.isEmpty)
    }

    @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
    func drawsUseGPUWrittenArgumentsFromTheSameCommandBuffer() async throws {
        #if os(macOS)
        let context = try SAGAMetalRenderBackend().context
        #else
        let context = try SAGAContext.vulkan(debugErrors: true)
        #endif
        let device = SAGARenderDevice(context: context)
        let shader = """
            @vertex fn vs(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
                let vertices = array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3));
                return vec4f(vertices[index], 0, 1);
            }
            @fragment fn fs() -> @location(0) vec4f { return vec4f(1, 0, 0, 1); }
            """
        let vertex = Shader(source: shader, entryPoint: "vs", stage: .vertex)
        let fragment = Shader(source: shader, entryPoint: "fs", stage: .fragment)
        vertex.compiledShader = try device.compileShader(from: vertex)
        fragment.compiledShader = try device.compileShader(from: fragment)
        let pipeline = device.createRenderPipeline(from: .init(
            vertex: vertex,
            fragment: fragment,
            debugName: "GPU-written indirect arguments",
            backfaceCulling: false,
            depthPixelFormat: .none,
            colorAttachments: [.init(format: .rgba8)]
        ))
        let indices: [UInt32] = [0, 1, 2]
        let index = try unsafe indices.withUnsafeBytes { bytes in
            let pointer = try #require(unsafe bytes.baseAddress)
            return unsafe device.createIndexBuffer(label: "Indirect triangle indices", format: .uInt32, bytes: pointer, length: bytes.count)
        }
        let visible = Texture2D(
            gpuTexture: device.createTexture(from: .init(width: 8, height: 8, pixelFormat: .rgba8, textureUsage: [.renderTarget, .read], textureType: .texture2D)),
            sampler: device.createSampler(from: .init()),
            size: [8, 8]
        )
        let empty = RenderTexture(
            gpuTexture: device.createTexture(from: .init(width: 8, height: 8, pixelFormat: .rgba8, textureUsage: [.renderTarget, .read], textureType: .texture2D)),
            sampler: device.createSampler(from: .init()),
            format: .rgba8,
            scaleFactor: 1
        )
        let stride = MemoryLayout<IndexedIndirectArguments>.stride
        let arguments = try #require(device.createBuffer(label: "Indirect words", length: 2 * stride, options: .storageShared) as? SAGABuffer)
        let computeSource = """
            @group(0) @binding(0) var<storage, read_write> output: array<u32>;
            @compute @workgroup_size(1) fn writeArgs() {
                output[0] = 3u;
                output[1] = 0u;
                output[5] = 3u;
                output[6] = 1u;
            }
            """
        let artifact = try IndependentShaderCompiler().compileCompute(.wgsl(computeSource), to: context.shaderOutput)
        let compute = ResourceSlot<ComputePipeline>()
        context.queue.enqueue { gpu in
            compute.fulfill(try await gpu.createComputePipeline(artifact))
        }
        let recorder = PlaytestRenderMetrics.Recorder()
        let queue = SAGACommandQueue(context: context)
        queue.playtestRecorder = recorder
        let commands = try #require(queue.makeCommandBuffer() as? SAGACommandBuffer)
        commands.append {
            .dispatchCompute(pipeline: try compute.get(), bindings: [.init(binding: 0): try arguments.slot.get()], workgroups: .init(x: 1))
        }
        for (target, offset) in [(visible, stride), (empty, 0)] {
            let pass = commands.beginRenderPass(.init(colorAttachments: [
                .init(texture: target, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
            ]))
            pass.setRenderPipelineState(pipeline)
            pass.setIndexBuffer(index, offset: 0)
            let acceptedMisalignedOffset = pass.drawIndexedIndirect(arguments: arguments, offset: 1)
            #expect(!acceptedMisalignedOffset)
            let acceptedOutOfRangeOffset = pass.drawIndexedIndirect(arguments: arguments, offset: stride + 4)
            #expect(!acceptedOutOfRangeOffset)
            let acceptedValidOffset = pass.drawIndexedIndirect(arguments: arguments, offset: offset)
            #expect(acceptedValidOffset)
            pass.endRenderPass()
        }
        #expect(recorder.snapshot.drawCommands == 0)
        commands.commit()
        #expect(recorder.snapshot.drawCommands == 2)
        #expect(recorder.snapshot.submittedTriangles == nil)
        #expect(recorder.snapshot.submittedVertexReferences == nil)
        let drawn = try #require(try await device.readImage(from: visible))
        let untouched = try #require(try await device.readImage(from: empty))
        #expect(drawn.getPixel(x: 4, y: 4) == .red)
        #expect(untouched.getPixel(x: 4, y: 4) == .black)

        let metrics = PlaytestRenderMetrics()
        metrics.isEnabled = true
        let frame = try #require(metrics.beginFrame(for: empty))
        let world = World(name: "GameRenderWorld")
        world.insertResource(frame)
        var graph = RenderGraph(label: "Game")
        graph.addNode(DirectPlaytestDraws(pipeline: pipeline, index: index, output: empty, clearTarget: visible))
        try await RenderGraphExecutor().execute(graph, renderDevice: device, in: world)

        let counts = try #require(metrics.snapshot(for: empty))
        #expect(counts.drawCommands == 2)
        #expect(counts.submittedTriangles == 2)
        #expect(counts.submittedVertexReferences == 6)
        #expect(!counts.hasPartialGeometry)
        #expect(recorder.snapshot.hasPartialGeometry)
        let drawnDirect = try #require(try await device.readImage(from: empty))
        #expect(drawnDirect.getPixel(x: 4, y: 4) == .red)
        #expect(context.errorLog.all.isEmpty)
    }
}

private struct DirectPlaytestDraws: RenderNode {
    let pipeline: AdaRender.RenderPipeline
    let index: IndexBuffer
    let output: Texture2D
    let clearTarget: Texture2D

    func execute(context _: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        let direct = renderContext.commandQueue.makeCommandBuffer()
        let directPass = direct.beginRenderPass(.init(colorAttachments: [
            .init(texture: output, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        directPass.setRenderPipelineState(pipeline)
        directPass.setIndexBuffer(index, offset: 0)
        directPass.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
        directPass.drawIndexed(indexCount: 3, indexBufferOffset: 0, instanceCount: 1)
        directPass.endRenderPass()
        let clearOnly = direct.beginRenderPass(.init(colorAttachments: [
            .init(texture: clearTarget, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        clearOnly.endRenderPass()
        direct.commit()
        return []
    }
}
#endif
