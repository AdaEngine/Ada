#if os(macOS) || os(Windows) || os(Linux)
import AdaCorePipelines
@testable import AdaRender
@testable import AdaUI
import AdaUtils
import Foundation
import Math
import Testing

/// Run separately from headless UI tests to initialize the native renderer.
@Suite(.serialized)
@MainActor
struct GlassGPURenderingTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GLASS_GPU_SMOKE"] == "1"
        || ProcessInfo.processInfo.environment["ADAENGINE_GLASS_METAL_SMOKE"] == "1"))
    func croppedSnapshotsPreservePixelsAndMeasureTheGlassPipeline() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        #expect(unsafe RenderEngine.shared.type == .saga)
        let device = unsafe RenderEngine.shared.renderDevice
        let size = SizeInt(width: 1920, height: 1080)
        var background = Image(width: size.width, height: size.height, color: .white, format: .bgra8)
        var shiftedBackground = background
        for y in 0..<size.height {
            for x in 0..<size.width {
                let point = Point(Float(x), Float(y))
                background.setPixel(in: point, color: Color(
                    red: Float(x % 120) / 119,
                    green: Float(y % 100) / 99,
                    blue: ((x / 40 + y / 40) % 2 == 0) ? 0.2 : 0.8,
                    alpha: 0
                ))
                shiftedBackground.setPixel(in: point, color: Color(
                    red: Float((x + 9) % 120) / 119,
                    green: Float((y + 9) % 100) / 99,
                    blue: (((x + 9) / 40 + (y + 9) / 40) % 2 == 0) ? 0.2 : 0.8,
                    alpha: 0
                ))
            }
        }
        let sources = [Texture2D(image: background), Texture2D(image: shiftedBackground)]
        let viewport = Rect(x: 0, y: 0, width: Float(size.width), height: Float(size.height))
        let descriptor = GlassPipeline().configurate(with: RenderPipelineEmptyConfiguration())
        let pipeline = device.createRenderPipeline(from: descriptor)
        let projection = Transform3D.createUIProjection(width: viewport.width, height: viewport.height, scaleFactor: 1)
        let uniform = GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection)
        let queue = device.createCommandQueue()
        var indices = BufferData<UInt32>(label: "glass-test-indices", elements: [0, 1, 2, 2, 3, 0])
        indices.write(to: device)

        let snapshot = RenderTexture(
            size: size,
            scaleFactor: 1,
            format: .bgra8,
            samplerDescription: SamplerDescriptor(minFilter: .linear, magFilter: .linear, mipFilter: .notMipmapped)
        )
        let target = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
        let marker = RenderTexture(size: SizeInt(width: 1, height: 1), scaleFactor: 1, format: .bgra8)
        let environment = ProcessInfo.processInfo.environment
        var prefilter = GlassHorizontalPrefilter()

        func drawData(configuration: Glass, centers: [Vector3], scale: Float, bounds: Vector2 = [900, 340]) -> [BufferData<GlassVertexData>] {
            centers.map { center in
                let transform = Transform3D(translation: center, rotation: Quat(axis: [0, 0, 1], angle: 0.12), scale: [bounds.x, bounds.y, 1])
                let vertices = UITessellator().tessellateGlassQuad(
                    transform: transform, halfSize: bounds / (2 * scale), configuration: configuration, scaleFactor: scale
                )
                var buffer = BufferData<GlassVertexData>(label: "glass-test-vertices", elements: vertices)
                buffer.write(to: device)
                return buffer
            }
        }

        func captureRegion(_ buffer: BufferData<GlassVertexData>) -> Rect {
            GlassBackgroundCapture.region(vertices: buffer.elements, viewport: viewport, scaleFactor: 1, textureSize: size)
        }

        func render(
            _ buffers: [BufferData<GlassVertexData>],
            crop: Bool,
            pipeline: any RenderPipeline,
            frame: Int,
            readPixels: Bool,
            usePrefilter: Bool = false
        ) async throws -> (Image?, Double?, Int) {
            let command = queue.makeCommandBuffer()
            var filterPasses = 0
            let clear = OperationDescriptor(loadAction: .clear, storeAction: .store)
            let load = OperationDescriptor(loadAction: .load, storeAction: .store)
            func copy(_ source: Texture, into destination: RenderTexture, rect: Rect) {
                let origin = Origin3D(x: Int(rect.minX), y: Int(rect.minY))
                let blit = command.beginBlitPass(.init())
                blit.copyTextureToTexture(
                    source: source,
                    sourceOrigin: origin,
                    sourceSize: Size3D(width: Int(rect.width), height: Int(rect.height)),
                    sourceMipLevel: 0,
                    sourceSlice: 0,
                    destination: destination,
                    destinationOrigin: origin,
                    destinationMipLevel: 0,
                    destinationSlice: 0
                )
                blit.endBlitPass()
            }
            copy(sources[frame % sources.count], into: target, rect: viewport)
            // SAGA timestamps bracket eligible render commands. The first marker places all glass blits inside that interval.
            func mark() {
                command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                    .init(texture: marker, operation: clear, clearColor: .black)
                ])).endRenderPass()
            }
            mark()
            if readPixels && !buffers.isEmpty {
                // Poison uncopied pixels so insufficient capture padding fails the comparison.
                command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                    .init(texture: snapshot, operation: clear, clearColor: Color(red: 1, green: 0, blue: 1, alpha: 1))
                ])).endRenderPass()
            }
            for buffer in buffers {
                let region = captureRegion(buffer)
                copy(target, into: snapshot, rect: crop ? region : viewport)
                let filtered: GlassHorizontalPrefilter.Binding?
                if usePrefilter {
                    filtered = prefilter.encode(
                        background: snapshot,
                        vertices: buffer.elements,
                        capture: region,
                        viewport: viewport,
                        scaleFactor: 1,
                        device: device,
                        commands: command
                    )
                } else {
                    filtered = nil
                }
                let pass = command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                    .init(texture: target, operation: load, clearColor: .black)
                ]))
                pass.setViewport(viewport)
                pass.setVertexBuffer(uniform, slot: GlobalBufferIndex.viewUniform)
                pass.setVertexBuffer(buffer, offset: 0, slot: 0)
                pass.setIndexBuffer(indices, indexFormat: .uInt32)
                pass.setRenderPipelineState(filtered?.pipeline ?? pipeline)
                var bindings: [RenderResourceSet.Binding] = [
                    .init(binding: 0, shaderStages: .fragment, resource: .texture(snapshot)),
                    .init(binding: 1, shaderStages: .fragment, resource: .sampler(snapshot.sampler))
                ]
                if let filtered {
                    bindings.append(.init(binding: 3, shaderStages: .fragment, resource: .texture(filtered.texture)))
                    filterPasses += 1
                }
                pass.setResourceSet(RenderResourceSet(bindings: bindings), index: 0)
                pass.drawIndexed(indexCount: 6, indexBufferOffset: 0, instanceCount: 1)
                pass.endRenderPass()
            }
            mark()
            let gpuSeconds: Double? = await withCheckedContinuation { continuation in
                if readPixels {
                    command.addCompletedHandler { continuation.resume(returning: nil) }
                } else {
                    command.addCompletedTimingHandler { continuation.resume(returning: $0) }
                }
                command.commit()
            }
            if readPixels {
                let image = try #require(try await device.readImage(from: target))
                return (image, gpuSeconds.map { $0 * 1000 }, filterPasses)
            }
            return (nil, gpuSeconds.map { $0 * 1000 }, filterPasses)
        }

        let referencePipeline: (any RenderPipeline)?
        if let reference = environment["ADAENGINE_GLASS_REFERENCE_SHADER"] {
            let source = try String(contentsOf: URL(fileURLWithPath: reference), encoding: .utf8)
            let module = try ShaderModule.createWESL(source: source)
            var oldDescriptor = descriptor
            oldDescriptor.vertex = try #require(module.getShader(for: .vertex))
            let fragment = try #require(module.getShader(for: .fragment))
            oldDescriptor.fragment = fragment
            referencePipeline = device.createRenderPipeline(from: oldDescriptor)
        } else {
            referencePipeline = nil
        }

        let standard: Vector3 = [960, -540, 0]
        #if os(Windows)
        if device.isWindowsVulkan {
            let warmup = drawData(configuration: .regular, centers: [standard], scale: 1)
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            var ready = false
            while !ready, ContinuousClock.now < deadline {
                let frame = try await render(warmup, crop: true, pipeline: pipeline, frame: 0, readPixels: true, usePrefilter: true)
                ready = frame.2 == 1
            }
            try #require(ready, "Eligible glass should use the horizontal filter after Vulkan prepares it.")
        }
        #endif
        let configurations: [(style: Glass, centers: [Vector3], scale: Float, usesPrefilter: Bool)] = [
            (.regular, [standard], 1, true),
            (.clear, [[260, -200, 0]], 1, false),
            (.interaction, [[480, -850, 0]], 2, false),
            (.regular.dispersionStrength(0.4).glassThickness(40), [standard, [1170, -710, 0]], 2, false),
            (.regular.dispersionStrength(0.4).glassThickness(40), [standard, [1170, -710, 0]], 1, true),
            (.regular.blurRadius(1.5).opacity(0.6), [standard], 2, false),
            (.regular.blurRadius(0), [standard], 1, false)
        ]
        for frame in sources.indices {
            let untouched = try #require(try await render([], crop: true, pipeline: pipeline, frame: frame, readPixels: true).0)
            #expect(untouched.data == (frame == 0 ? background : shiftedBackground).data)
        }
        for (index, configuration) in configurations.enumerated() {
            let buffers = drawData(configuration: configuration.style, centers: configuration.centers, scale: configuration.scale)
            for frame in sources.indices {
                let full = try #require(try await render(buffers, crop: false, pipeline: pipeline, frame: frame, readPixels: true).0)
                let cropped = try #require(try await render(buffers, crop: true, pipeline: pipeline, frame: frame, readPixels: true).0)
                #expect(full.data == cropped.data, "Cropped capture must retain every texel the glass shader reads.")
                let center = configuration.centers[0]
                let underlying = frame == 0 ? background : shiftedBackground
                #expect(cropped.getPixel(x: Int(center.x), y: Int(-center.y)) != underlying.getPixel(x: Int(center.x), y: Int(-center.y)))
                let filteredFrame = try await render(buffers, crop: true, pipeline: pipeline, frame: frame, readPixels: true, usePrefilter: true)
                let filtered = try #require(filteredFrame.0)
                compare(cropped, filtered)
                #if os(Windows)
                if frame == 1, device.isWindowsVulkan {
                    let expectedPasses = configuration.usesPrefilter ? buffers.count : 0
                    #expect(filteredFrame.2 == expectedPasses)
                }
                #endif
                if let referencePipeline {
                    let original = try #require(try await render(buffers, crop: true, pipeline: referencePipeline, frame: frame, readPixels: true).0)
                    compare(original, filtered)
                    if index == 0, frame == 1, let directory = environment["ADAENGINE_GLASS_CAPTURE_DIRECTORY"] {
                        let destination = URL(fileURLWithPath: directory)
                        try original.writePNG(to: destination.appendingPathComponent("glass-reference.png"))
                        try filtered.writePNG(to: destination.appendingPathComponent("glass-rendered.png"))
                    }
                }
            }
        }

        guard environment["ADAENGINE_GLASS_GPU_BENCHMARK"] == "1" else {
            return
        }
        let reference = try #require(referencePipeline, "Set ADAENGINE_GLASS_REFERENCE_SHADER to benchmark against a baseline.")
        let workloads = [
            ("large", drawData(configuration: .regular, centers: [standard], scale: 1, bounds: [1440, 760])),
            ("controls", drawData(configuration: .regular, centers: [[910, -260, 0], standard, [1050, -655, 0], [960, -840, 0]], scale: 1)),
            ("plain", [])
        ]
        var timings: [String: [[Double]]] = [:]
        for (name, buffers) in workloads {
            let variants = [reference, pipeline]
            var samples = [[Double](), [Double]()]
            for frame in 0..<40 {
                for variant in (frame.isMultiple(of: 2) ? [0, 1] : [1, 0]) {
                    let result = try await render(
                        buffers,
                        crop: true,
                        pipeline: variants[variant],
                        frame: frame,
                        readPixels: false,
                        usePrefilter: variant == 1
                    )
                    if frame >= 4 {
                        #if os(Windows)
                        if variant == 1 && device.isWindowsVulkan {
                            #expect(result.2 == buffers.count)
                        }
                        #endif
                        let measured = try #require(result.1)
                        #expect(measured > 0)
                        samples[variant].append(measured)
                    }
                }
            }
            let statistics = samples.map { times in
                let sorted = times.sorted()
                let middle = sorted.count / 2
                let median = (sorted[middle - 1] + sorted[middle]) * 0.5
                let p95 = sorted[(sorted.count * 95 + 99) / 100 - 1]
                return (median: median, p95: p95)
            }
            let areas = buffers.map(captureRegion)
            let pixels = areas.reduce(0) { $0 + Int($1.width * $1.height) }
            let before = statistics[0]
            let after = statistics[1]
            timings[name] = samples
            print("Glass GPU ms \(name): median \(before.median) → \(after.median), p95 \(before.p95) → \(after.p95), copies \(buffers.count), pixels \(pixels)")
        }
        if let directory = environment["ADAENGINE_GLASS_CAPTURE_DIRECTORY"] {
            let destination = URL(fileURLWithPath: directory).appendingPathComponent("glass-gpu-timing.json")
            try JSONEncoder().encode(timings).write(to: destination, options: .atomic)
        }
    }

    private func compare(_ reference: Image, _ actual: Image) {
        #expect(reference.data.count == actual.data.count)
        var maxColorDifference = 0
        var differentAlphaCount = 0
        var differencesOutsideGlass = 0
        for (index, (original, current)) in zip(reference.data, actual.data).enumerated() {
            guard original != current else {
                continue
            }
            if index % 4 == 3 {
                differentAlphaCount += 1
            } else {
                maxColorDifference = max(maxColorDifference, abs(Int(original) - Int(current)))
            }
            // Transparent source pixels leave the reference alpha channel available as a coverage mask.
            if reference.data[index - index % 4 + 3] == 0 {
                differencesOutsideGlass += 1
            }
        }
        #expect(maxColorDifference <= 2)
        #expect(differentAlphaCount == 0)
        #expect(differencesOutsideGlass == 0)
    }
}
#endif
