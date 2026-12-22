#if os(macOS) || os(Windows) || os(Linux)
    @testable import AdaCorePipelines
    import AdaECS
    @_spi(Internal) import AdaRender
    import AdaUtils
    import Foundation
    import Math
    #if os(macOS) && canImport(MetalFX)
    import Metal
    import MetalFX
    #endif
    import Testing

    private let compareSagaWithMetal = ProcessInfo.processInfo.environment["ADAENGINE_COMPARE_SAGA_METAL"] == "1"

    extension Render3DGPUTests {
        /// Renders the real 3D pipeline (`flat3d.wesl` and the other WESL shaders) through SAGA's native runtime.
        /// Run with `ADAENGINE_GOLDEN_SAGA=1 ADAENGINE_SAGA_NATIVE=1 swift test --filter Render3DGPUTests/SagaNative`.
        @Suite("SAGA native")
        @MainActor
        struct SagaNative {
            #if os(macOS) && canImport(MetalFX)
            @Test(.enabled(if: GoldenFrame.activeBackend == .saga))
            func metalFXSpatialWritesAnUpscaledFrame() async throws {
                let native = try #require(MTLCreateSystemDefaultDevice())
                guard MTLFXSpatialScalerDescriptor.supportsDevice(native) else {
                    return
                }
                let scene = try await DebugViews.makeScene()
                let device = scene.device
                let source = RenderTexture(size: [48, 48], scaleFactor: 1, format: .bgra8)
                let output = RenderTexture(size: [64, 64], scaleFactor: 1, format: .bgra8)
                let command = device.createCommandQueue().makeCommandBuffer()
                let pass = command.beginRenderPass(.init(colorAttachments: [
                    .init(texture: source, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .red)
                ]))
                pass.endRenderPass()
                #expect(device.supportsSpatialUpscaling)
                #expect(!command.encodeSpatialUpscale(source: source, destination: source))
                try #require(command.encodeSpatialUpscale(source: source, destination: output))
                command.commit()
                let image = try #require(try await device.readImage(from: output))
                #expect(output.size == [64, 64])
                let pixel = image.getPixel(x: 32, y: 32)
                #expect(pixel.red > 0.9 && pixel.green < 0.05 && pixel.blue < 0.05)
            }

            private final class RejectedTemporalFrame: TemporalUpscaler, Sendable {
                func encode(
                    commandBuffer _: CommandBuffer,
                    color _: Texture,
                    depth _: Texture,
                    motion _: Texture,
                    reactive _: Texture,
                    output _: Texture,
                    jitter _: Vector2,
                    reset _: Bool
                ) -> Bool { false }
            }

            private final class RejectedRayPipeline: RenderPipeline, Sendable {
                let descriptor: RenderPipelineDescriptor
                let isReady = false
                let creationFailure: String? = "Injected Metal ray-query pipeline creation failure"

                init(descriptor: RenderPipelineDescriptor) {
                    self.descriptor = descriptor
                }
            }

            @Test(.enabled(if: GoldenFrame.activeBackend == .saga))
            func rejectedMetalFXFrameUsesPortableReconstruction() async throws {
                let native = try #require(MTLCreateSystemDefaultDevice())
                guard MTLFXTemporalScalerDescriptor.supportsDevice(native) else {
                    return
                }
                let scene = try await DebugViews.makeScene(temporalRenderScale: 0.75)
                var camera = try #require(scene.camera.components[Camera.self])
                camera.temporalUpscaling = .init(renderScale: 0.75)
                scene.camera.components[Camera.self] = camera
                _ = try await scene.render(.none)
                let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld))
                var views = try #require(world.getResource(Temporal3DViews.self))
                try #require(views.entries[scene.camera.id]?.method == .metalFX)
                views.entries[scene.camera.id]?.scaler = RejectedTemporalFrame()
                world.insertResource(views)
                let image = try await scene.render(.none, frames: 2)
                let status = try #require(world.getResource(TemporalReconstructionStatuses.self)?[scene.camera.id])
                #expect(status.active == .portable)
                #expect(status.fallbackReason == "MetalFX Temporal rejected the frame textures")
                #expect(image.getPixel(x: 320, y: 440) != image.getPixel(x: 320, y: 20))
            }

            @Test(.enabled(if: GoldenFrame.activeBackend == .saga))
            func metalPathTracingFallsBackAfterHardwareFailure() async throws {
                let scene = try await DebugViews.makeScene(pathTracingPresentation: true)
                guard scene.device.supportsRayQueries else {
                    return
                }
                try scene.configure {
                    $0.imageBasedLighting = nil
                    $0.pathTracing = .init(isEnabled: true, samplesPerPixel: 2, maximumBounces: 2, resolutionScale: 0.5)
                    $0.pathTracing.intersection = .software
                }
                let software = try await scene.render(.none, frames: 16)
                try scene.configure { $0.pathTracing.intersection = .automatic }
                _ = try await scene.render(.none, frames: 4)
                let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld))
                var views = try #require(world.getResource(PathTracing3DViews.self))
                let pipeline = try #require(views.hardwarePipeline)
                let rejected = RejectedRayPipeline(descriptor: pipeline.descriptor)
                views.hardwarePipeline = rejected
                views.entries[scene.camera.id] = nil
                world.insertResource(views)
                let fallback = try await scene.render(.none, frames: 16)
                let statistics = try #require(world.getResource(Render3DPathTracingStatistics.self))
                let status = try #require(statistics.snapshots[String(scene.camera.id)])
                #expect(status.implementation == "portable-shader-bvh")
                #expect(status.intersectionFallback == rejected.creationFailure)
                let comparison = GoldenFrame.compare(fallback, software, tolerance: .saga)
                #expect(comparison.passes(.saga))
            }
            #endif

            #if SAGA_NATIVE || SAGA_METAL_NATIVE_PASS
            @Test(.enabled(if: GoldenFrame.activeBackend == .saga && sagaNativeTestDeviceAvailable()))
            func gpuVisibilityCompactsAndDrawsTheProductionScene() async throws {
                let scene = try await DebugViews.makeScene()
                try scene.configure { $0.gpuOcclusionEnabled = false }
                let ordinary = try await scene.render(.none)
                try scene.configure { $0.gpuOcclusionEnabled = true }
                let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
                var compacted = ordinary
                // Read back each preparation frame so the next frame sees completed SAGA resource work.
                for _ in 0..<4 {
                    compacted = try await scene.render(.none, frames: 1)
                    if world.getResource(GPUVisibility3DState.self)?.output(for: scene.camera.id) != nil { break }
                }
                let output = try #require(
                    world.getResource(GPUVisibility3DState.self)?.output(for: scene.camera.id),
                    "GPU visibility must produce indirect draws after the preparation frames."
                )
                #expect(output.drawCount > 0)
                let comparison = GoldenFrame.compare(compacted, ordinary, tolerance: GoldenFrame.activeTolerance)
                #expect(comparison.passes(GoldenFrame.activeTolerance))
            }
            #endif

            private static var legacyReference: URL {
                GoldenFrame.outputDirectory.appendingPathComponent("legacy-metal-spheres.png")
            }

            @Test(.enabled(if: GoldenFrame.activeBackend == .saga))
            func theLitSphereRowRendersWithTheWESLShaders() async throws {
                let scene = try await DebugViews.makeScene()
                let image = try await scene.render(.none, frames: 4)
                try image.writePNG(to: GoldenFrame.outputDirectory.appendingPathComponent("saga-native-spheres.png"))
                if compareSagaWithMetal {
                    let reference = try Image(contentsOf: Self.legacyReference)
                    let comparison = GoldenFrame.compare(image, reference, tolerance: .metal)
                    #expect(comparison.passes(.metal),
                            "SAGA differs from the recorded Metal frame: \(comparison.differingPixels) pixels, max step \(comparison.largestStep)")
                }

                let background = Color(red: 0.55, green: 0.7, blue: 0.9)
                func isBackground(_ color: Color) -> Bool {
                    abs(color.red - background.red) < 0.06 && abs(color.green - background.green) < 0.06 && abs(color.blue - background.blue) < 0.06
                }
                // The camera looks along +Z at four spheres whose centers cross the middle row.
                var shaded = 0
                var lit = 0
                var luminance: Float = 0
                let row = image.height / 2
                for x in 0..<image.width {
                    let pixel = image.getPixel(x: x, y: row)
                    if !isBackground(pixel) {
                        shaded += 1
                        luminance = max(luminance, (pixel.red + pixel.green + pixel.blue) / 3)
                        if pixel.red > pixel.blue { lit += 1 }
                    }
                }
                #expect(shaded > image.width / 4, "The spheres must cover a good share of the middle row: \(shaded)")
                #expect(lit > 0, "Their warm base color must show: \(lit)")
                #expect(luminance > 0.05, "The spheres must be lit: \(luminance)")
            }

            /// A Shader Graph material goes through the WGSL generator and the `flat3d.wesl` template at runtime.
            @Test(.enabled(if: GoldenFrame.activeBackend == .saga))
            func aShaderGraphMaterialRendersThroughTheWESLTemplate() async throws {
                let scene = try await DebugViews.makeScene()
                let ground = try #require(scene.groundMaterial)
                let graph = ShaderGraph(target: .pbrSurface, output: "output", nodes: [
                    .init(id: "tint", operation: .parameter, type: .color, value: [0.9, 0.08, 0.08, 1], reference: "tint"),
                    .init(id: "output", operation: .output, inputs: ["baseColor": .init("tint")]),
                ])
                let instance = try ShaderGraphMaterial(source: .init(graph: graph))
                ground.graphMaterial = instance
                let image = try await scene.render(.none, frames: 4)
                try image.writePNG(to: GoldenFrame.outputDirectory.appendingPathComponent("saga-native-graph.png"))
                #expect(instance.compilationError == nil, "\(instance.compilationError ?? "")")
                #expect(instance.hasPreparedPipeline)
                // The floor fills the bottom of the frame: its graph color is red, the unlit original is gray-green.
                let pixel = image.getPixel(x: image.width / 2, y: image.height - 20)
                #expect(pixel.red > pixel.green * 2 && pixel.red > pixel.blue, "Graph color must reach the floor: \(pixel)")
            }
        }
    }
#endif
