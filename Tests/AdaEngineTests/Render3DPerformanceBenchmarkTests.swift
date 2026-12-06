#if os(macOS) || os(Windows) || os(Linux)
@_spi(Internal) @testable import AdaApp
import AdaAssets
import AdaECS
@_spi(Internal) @testable import AdaRender
import AdaScene
import AdaTransform
import AdaUtils
import Foundation
import Math
import Testing

@testable import AdaCorePipelines

/// Measures what each 3D effect costs on a heavy scene. It records timings and asserts nothing about speed, so it
/// never fails on a slow machine; it fails only when a configuration renders nothing.
///
/// Run: `ADAENGINE_PERF=1 swift test -c release --filter Render3DGPUTests/Benchmarks`, optionally with
/// `ADAENGINE_PERF_OUTPUT=<file>` to also write the report as Markdown and `ADAENGINE_PERF_SIZE=1920x1080`
/// to change the target size, `ADAENGINE_PERF_FILTER=bare,ssr` to run only matching configurations, and
/// `ADAENGINE_PERF_ROUNDS` / `ADAENGINE_PERF_FRAMES` to trade time for stability. Passes are serialized so each pass duration is isolated from other GPU work; the
/// summed pass time is therefore a lower bound on the frame time, not the frame time itself.
extension Render3DGPUTests {
    @Suite("3D performance benchmarks")
    @MainActor
    struct Benchmarks {
        nonisolated static let enabled = ProcessInfo.processInfo.environment["ADAENGINE_PERF"] == "1" && GoldenFrame.activeBackend != nil

        struct Configuration {
            var name: String
            var detail: String
            var apply: (inout Environment3D) -> Void
            var temporalScale: Float?
            var extraLights = true
            /// Additional unshadowed point lights spread over the grid, on top of the default lights.
            var manyLights = 0
        }

        /// Spheres per side of the grid (400 spheres by default). `ADAENGINE_PERF_GRID=70` stresses the CPU with 4,900.
        private static var grid: Int { Int(ProcessInfo.processInfo.environment["ADAENGINE_PERF_GRID"] ?? "") ?? 20 }

        private static var size: SizeInt {
            let parts = (ProcessInfo.processInfo.environment["ADAENGINE_PERF_SIZE"] ?? "1920x1080").split(separator: "x").compactMap { Int($0) }
            return parts.count == 2 ? SizeInt(width: parts[0], height: parts[1]) : SizeInt(width: 1920, height: 1080)
        }

        /// A grid of spheres with eight materials, a ground, a sun with cascaded shadows and a ring of local lights.
        private static func makeScene(size: SizeInt, temporalScale: Float?, localLights: Bool, manyLights: Int = 0) async throws -> Render3DGPUTests.DebugViews.Scene {
            unsafe RenderEngine.configurations.preferredBackend = .saga
            try RenderEngine.setupRenderEngine()
            try #require(unsafe RenderEngine.shared.type == .saga)
            let device = unsafe RenderEngine.shared.renderDevice
            let app = AppWorlds(main: World())
            app.insertResource(OffscreenRenderWorld())
                .insertResource(PrimaryWindowId(windowId: RID()))
                .addPlugin(MainSchedulerPlugin())
                .addPlugin(TransformPlugin())
                .addPlugin(RenderWorldPlugin())
                .addPlugin(CameraPlugin())
                .addPlugin(AssetsPlugin(filePath: #filePath))
                .addPlugin(VisibilityPlugin())
                .addPlugin(ScenePlugin())
                .addPlugin(Core3DPlugin())
            if temporalScale != nil {
                app.addPlugin(UpscalePlugin())
            }
            try await app.build()

            let target = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
            var environment = Environment3D()
            environment.shadowCascadeCount = 3
            var camera = Camera(renderTarget: target)
            camera.backgroundColor = Color(red: 0.55, green: 0.7, blue: 0.9)
            if let temporalScale {
                camera.temporalUpscaling = TemporalUpscalingSettings(renderScale: temporalScale, method: .portable)
            }
            let cameraEntity = app.main.spawn(
                "Camera",
                bundle: Camera3D(camera: camera, transform: Transform(rotation: Quat(axis: .right, angle: 0.32), position: [0, 7 * Float(grid) / 20, -15 * Float(grid) / 20]), environment: environment)
            )
            let sunEntity = app.main.spawn("Sun") {
                DirectionalLightComponent(radiance: [1, 0.95, 0.85], intensity: 3, castShadows: true)
                Transform(rotation: Quat.euler([-0.9, 0.6, 0]))
            }
            let sphere = Mesh.generateSphere(radius: 0.5, renderDevice: device)
            let materials: [PBRMaterial] = (0..<8).map { index in
                let material = PBRMaterial()
                material.baseColorFactor = [0.35 + 0.08 * Float(index), 0.45, 0.8 - 0.07 * Float(index), 1]
                material.roughnessFactor = 0.15 + 0.1 * Float(index)
                material.metallicFactor = index % 2 == 0 ? 0 : 0.9
                return material
            }
            for row in 0..<grid {
                for column in 0..<grid {
                    app.main.spawn("Sphere \(row)-\(column)") {
                        Mesh3DComponent(mesh: sphere, materials: [materials[(row + column) % materials.count]])
                        Transform(position: [Float(column) * 1.25 - Float(grid) * 0.6, 0.5, Float(row) * 1.25 - 5])
                    }
                }
            }
            let ground = PBRMaterial()
            ground.baseColorFactor = [0.35, 0.4, 0.35, 1]
            ground.roughnessFactor = 0.9
            ground.metallicFactor = 0
            app.main.spawn("Ground") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [2 * Float(grid), 0.1, 2 * Float(grid)], renderDevice: device), materials: [ground])
                Transform(position: [0, -0.05, Float(grid) * 0.4])
            }
            for index in 0..<manyLights {
                let column = Float(index % 6), row = Float(index / 6)
                app.main.spawn("Fill \(index)") {
                    PointLightComponent(radiance: [0.6, 0.8, 1], intensity: 3, castShadows: false, range: 5)
                    Transform(position: [column * 4 - 10, 1.5, row * 4 - 2])
                }
            }
            if localLights {
                for index in 0..<6 {
                    let angle = Float(index) / 6 * 2 * .pi
                    app.main.spawn("Point \(index)") {
                        PointLightComponent(radiance: [1, 0.7, 0.5], intensity: 4, castShadows: index < 2, range: 9)
                        Transform(position: [Math.cos(angle) * 6, 2, 6 + Math.sin(angle) * 5])
                    }
                }
                for index in 0..<2 {
                    app.main.spawn("Spot \(index)") {
                        SpotLightComponent(intensity: 18, castShadows: index == 0, range: 16)
                        Transform(rotation: Quat(axis: .right, angle: .pi / 2.4), position: [Float(index) * 8 - 4, 6, 4])
                    }
                }
            }
            return Render3DGPUTests.DebugViews.Scene(app: app, device: device, target: target, camera: cameraEntity, sun: sunEntity)
        }

        /// Created on first use, after the renderer exists.
        private static let lut = AssetHandle(Texture2D(image: Image(width: 256, height: 16, color: .white)))

        private static func configurations() -> [Configuration] {
            func bare(_ environment: inout Environment3D) {
                environment.ambientOcclusion.isEnabled = false
                environment.screenSpaceReflection.isEnabled = false
                environment.antiAliasing = .none
            }
            return [
                Configuration(name: "bare", detail: "geometry, shadows and composite only", apply: bare),
                Configuration(name: "shadow cache off", detail: "bare, local shadow faces redrawn every frame") {
                    bare(&$0)
                    $0.localShadows.reusesStaticFaces = false
                },
                Configuration(name: "lights off", detail: "bare, no local lights", apply: bare, extraLights: false),
                Configuration(name: "+ ssao", detail: "bare + SSAO") { bare(&$0); $0.ambientOcclusion.isEnabled = true },
                Configuration(name: "+ ssr", detail: "bare + SSR") { bare(&$0); $0.screenSpaceReflection.isEnabled = true },
                Configuration(name: "+ ssr 16 steps", detail: "bare + SSR limited to 16 ray steps") {
                    bare(&$0)
                    $0.screenSpaceReflection.isEnabled = true
                    $0.screenSpaceReflection.maxSteps = 16
                },
                Configuration(name: "+ ssr 1 step", detail: "bare + SSR with a single ray step (cost without tracing)") {
                    bare(&$0)
                    $0.screenSpaceReflection.isEnabled = true
                    $0.screenSpaceReflection.maxSteps = 1
                },
                Configuration(name: "+ fxaa", detail: "bare + FXAA") { bare(&$0); $0.antiAliasing = .fxaa },
                Configuration(name: "+ bloom", detail: "bare + bloom") { bare(&$0); $0.postProcess.bloom.isEnabled = true },
                Configuration(name: "+ auto exposure", detail: "bare + auto exposure") { bare(&$0); $0.postProcess.autoExposure.isEnabled = true },
                Configuration(name: "+ depth of field", detail: "bare + DoF (radius 10)") {
                    bare(&$0)
                    $0.postProcess.depthOfField = DepthOfField3D(isEnabled: true, focusDistance: 14, aperture: 1.5, maximumBlurRadius: 10)
                },
                Configuration(name: "32 lights", detail: "bare + 24 unshadowed point lights (32 local lights in all)", apply: bare, manyLights: 24),
                Configuration(name: "+ fog", detail: "bare + distance and height fog") {
                    bare(&$0)
                    $0.fog = Fog3D(isEnabled: true, density: 0.02, heightFalloff: 0.1)
                },
                Configuration(name: "+ light shafts 16", detail: "fog + sun light shafts, 16 steps") {
                    bare(&$0)
                    $0.fog = Fog3D(isEnabled: true, density: 0.02, volumetric: VolumetricFog3D(isEnabled: true, steps: 16, maxDistance: 40))
                },
                Configuration(name: "+ light shafts 48", detail: "fog + sun light shafts, 48 steps") {
                    bare(&$0)
                    $0.fog = Fog3D(isEnabled: true, density: 0.02, volumetric: VolumetricFog3D(isEnabled: true, steps: 48, maxDistance: 40))
                },
                Configuration(name: "+ atmosphere low", detail: "bare + physical sky, low tier") { bare(&$0); $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .low) },
                Configuration(name: "+ atmosphere medium", detail: "bare + physical sky, medium tier") { bare(&$0); $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .medium) },
                Configuration(name: "+ atmosphere high", detail: "bare + physical sky, high tier") { bare(&$0); $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .high) },
                Configuration(name: "+ clouds low", detail: "atmosphere + shaded 2D cloud layer") {
                    bare(&$0)
                    $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .medium, clouds: VolumetricClouds3D(isEnabled: true, time: 30, quality: .low))
                },
                Configuration(name: "+ clouds medium", detail: "atmosphere + raymarched clouds, quarter resolution") {
                    bare(&$0)
                    $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .medium, clouds: VolumetricClouds3D(isEnabled: true, time: 30, quality: .medium))
                },
                Configuration(name: "+ clouds high", detail: "atmosphere + raymarched clouds, half resolution") {
                    bare(&$0)
                    $0.atmosphere = Atmosphere3D(isEnabled: true, quality: .medium, clouds: VolumetricClouds3D(isEnabled: true, time: 30, quality: .high))
                },
                Configuration(name: "+ grading", detail: "bare + vignette, saturation, contrast") {
                    bare(&$0)
                    $0.postProcess.vignette.intensity = 0.4
                    $0.postProcess.colorGrading.saturation = 1.1
                    $0.postProcess.colorGrading.contrast = 1.1
                },
                Configuration(name: "+ lut", detail: "bare + LUT") { bare(&$0); $0.postProcess.colorGrading.lut = Self.lut },
                Configuration(name: "everything", detail: "all effects on") {
                    $0.ambientOcclusion.isEnabled = true
                    $0.screenSpaceReflection.isEnabled = true
                    $0.antiAliasing = .fxaa
                    $0.postProcess.bloom.isEnabled = true
                    $0.postProcess.autoExposure.isEnabled = true
                    $0.postProcess.depthOfField = DepthOfField3D(isEnabled: true, focusDistance: 14, aperture: 1.5, maximumBlurRadius: 10)
                    $0.postProcess.vignette.intensity = 0.4
                    $0.postProcess.colorGrading.lut = Self.lut
                },
                Configuration(name: "temporal 0.75", detail: "bare with portable temporal upscaling at 75% render scale", apply: bare, temporalScale: 0.75),
            ]
        }

        struct Result {
            var configuration: Configuration
            var samples: [Render3DPerformanceMetrics.Sample]
            var frameMilliseconds: Double
            var totalAverage: Double
            /// Milliseconds per frame with nothing serialized: the rate the engine really sustains.
            var freeRunningMilliseconds: Double
        }

        private static func measure(_ configuration: Configuration, size: SizeInt, warmup: Int, frames: Int) async throws -> Result {
            let scene = try await makeScene(size: size, temporalScale: configuration.temporalScale, localLights: configuration.extraLights, manyLights: configuration.manyLights)
            try scene.configure(configuration.apply)
            let metrics = Render3DPerformanceMetrics(warmupSamples: 0, synchronizesPasses: true)
            let renderWorld = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            renderWorld.insertResource(metrics)
            for _ in 0..<warmup {
                try await scene.app.update()
            }
            // Warmup frames may have recorded timings; measure from a fresh recorder.
            let measured = Render3DPerformanceMetrics(warmupSamples: 0, synchronizesPasses: true)
            renderWorld.insertResource(measured)
            let start = ContinuousClock.now
            for _ in 0..<frames {
                try await scene.app.update()
            }
            let elapsed = start.duration(to: .now)
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            // Free running: no per-pass waits, so CPU work and GPU work overlap as they do in a real frame loop.
            renderWorld.insertResource(Render3DPerformanceMetrics(warmupSamples: 0, synchronizesPasses: false))
            let freeStart = ContinuousClock.now
            for _ in 0..<frames {
                try await scene.app.update()
            }
            let image = try await scene.render(.none, frames: 0)
            let freeElapsed = freeStart.duration(to: .now)
            let freeSeconds = Double(freeElapsed.components.seconds) + Double(freeElapsed.components.attoseconds) / 1e18
            try #require(image.width == size.width, "The benchmark scene must render.")
            if configuration.temporalScale != nil {
                let statistics = try #require(renderWorld.getResource(Render3DTemporalStatistics.self))
                try #require(statistics.snapshots.values.contains { $0.encodedFrames > 0 && $0.inputWidth < $0.outputWidth })
            }
            return Result(
                configuration: configuration,
                samples: measured.samples,
                frameMilliseconds: seconds / Double(frames) * 1000,
                totalAverage: measured.totalAverageMilliseconds,
                freeRunningMilliseconds: freeSeconds / Double(frames) * 1000
            )
        }

        private static func markdown(_ results: [Result], size: SizeInt, frames: Int, rounds: Int) -> String {
            let grid = Self.grid
            var passes = Set<String>()
            for result in results { for sample in result.samples { passes.insert(sample.pass) } }
            let columns = passes.sorted()
            func cell(_ value: Double?) -> String { value.map { String(format: "%.2f", $0) } ?? "-" }
            var lines = [
                "Scene: \(grid * grid) PBR spheres (8 materials), ground, sun with 3 cascades, 6 point and 2 spot lights, \(size.width)x\(size.height), \(frames) measured frames, best of \(rounds) rounds.",
                "SAGA reports frame wall time for CPU and GPU work. The free-running measurement includes final readback. Per-pass GPU timestamps are unavailable.",
                "",
                "| configuration | " + columns.joined(separator: " | ") + " | sum | wall | free |",
                "| --- | " + columns.map { _ in "---:" }.joined(separator: " | ") + " | ---: | ---: | ---: |",
            ]
            for result in results {
                let byName = Dictionary(uniqueKeysWithValues: result.samples.map { ($0.pass, $0.averageMilliseconds) })
                lines.append("| \(result.configuration.name) | " + columns.map { cell(byName[$0]) }.joined(separator: " | ") + " | \(cell(result.samples.isEmpty ? nil : result.totalAverage)) | \(cell(result.frameMilliseconds)) | \(cell(result.freeRunningMilliseconds)) |")
            }
            return lines.joined(separator: "\n")
        }

        /// GPU clocks ramp and settle between runs, so a single pass over the configurations is noisy. Each
        /// configuration is measured in several rounds and every figure keeps its best (lowest) round.
        private static func combine(_ rounds: [Result]) -> Result {
            var best: [String: Render3DPerformanceMetrics.Sample] = [:]
            for result in rounds {
                for sample in result.samples where sample.averageMilliseconds < (best[sample.pass]?.averageMilliseconds ?? .infinity) {
                    best[sample.pass] = sample
                }
            }
            let samples = best.values.sorted { $0.pass < $1.pass }
            return Result(
                configuration: rounds[0].configuration,
                samples: samples,
                frameMilliseconds: rounds.map(\.frameMilliseconds).min() ?? 0,
                totalAverage: samples.reduce(0) { $0 + $1.averageMilliseconds },
                freeRunningMilliseconds: rounds.map(\.freeRunningMilliseconds).min() ?? 0
            )
        }

        @Test(.enabled(if: Benchmarks.enabled))
        func effectCostsOnAHeavyScene() async throws {
            let size = Self.size
            let frames = Int(ProcessInfo.processInfo.environment["ADAENGINE_PERF_FRAMES"] ?? "") ?? 90
            let rounds = Int(ProcessInfo.processInfo.environment["ADAENGINE_PERF_ROUNDS"] ?? "") ?? 3
            // ADAENGINE_PERF_FILTER="bare,ssr" keeps only configurations whose name contains one of the words.
            let words = (ProcessInfo.processInfo.environment["ADAENGINE_PERF_FILTER"] ?? "").split(separator: ",").map(String.init)
            let configurations = Self.configurations().filter { configuration in
                words.isEmpty || words.contains { configuration.name.contains($0) }
            }
            try #require(!configurations.isEmpty, "No requested benchmark configuration is supported by this backend.")
            var collected = [[Result]](repeating: [], count: configurations.count)
            for _ in 0..<rounds {
                for (index, configuration) in configurations.enumerated() {
                    collected[index].append(try await Self.measure(configuration, size: size, warmup: 60, frames: frames))
                }
            }
            let results = collected.map(Self.combine)
            let report = Self.markdown(results, size: size, frames: frames, rounds: rounds)
            print("PERF REPORT\n" + report)
            if let path = ProcessInfo.processInfo.environment["ADAENGINE_PERF_OUTPUT"] {
                try report.write(toFile: path, atomically: true, encoding: .utf8)
            }
            #expect(results.allSatisfy { $0.frameMilliseconds > 0 && $0.freeRunningMilliseconds > 0 })
        }

        private struct Motion {
            var frameMilliseconds: [Double] = []
            var gpuMilliseconds: [Double] = []
            var illuminationMilliseconds: [Double] = []
            var memoryBytes = 0
            var representedMeshes = 0
        }

        private static func median(_ values: [Double]) -> Double {
            values.isEmpty ? 0 : values.sorted()[values.count / 2]
        }

        /// The heavy scene with a camera that travels and objects that move every frame.
        private static func measureMotion(_ method: GlobalIlluminationMethod3D, size: SizeInt, frames: Int) async throws -> Motion {
            let scene = try await makeScene(size: size, temporalScale: nil, localLights: true)
            try scene.configure { $0.globalIllumination = method }
            let box = Mesh.generateCube(size: .one, renderDevice: scene.device)
            let movers = (0..<16).map { index in
                scene.app.main.spawn("Mover \(index)") {
                    Mesh3DComponent(mesh: box, materials: [PBRMaterial()])
                    Transform(position: [Float(index) - 8, 1.5, 2])
                }
            }
            let start = try #require(scene.camera.components[Transform.self])
            let renderWorld = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            var step = 0
            func advance() async throws {
                step += 1
                var camera = start
                camera.position.x += 6 * Math.sin(Float(step) * 0.016)
                scene.camera.components[Transform.self] = camera
                for (index, mover) in movers.enumerated() {
                    let height = 1.5 + Math.sin(Float(step) * 0.05 + Float(index))
                    mover.components[Transform.self] = Transform(position: [Float(index) - 8, height, 2])
                }
                try await scene.app.update()
            }
            var result = Motion()
            for _ in 0..<180 {
                try await advance()
            }
            for _ in 0..<frames {
                let begin = ContinuousClock.now
                try await advance()
                let elapsed = begin.duration(to: .now)
                result.frameMilliseconds.append(Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15)
            }
            for _ in 0..<frames {
                let metrics = Render3DPerformanceMetrics(warmupSamples: 0, synchronizesPasses: true)
                renderWorld.insertResource(metrics)
                try await advance()
                result.gpuMilliseconds.append(metrics.totalAverageMilliseconds)
                if let sample = metrics.samples.first(where: { $0.pass == "globalIllumination" }) {
                    result.illuminationMilliseconds.append(sample.averageMilliseconds)
                }
            }
            let statistics = renderWorld.getResource(Render3DGlobalIlluminationStatistics.self)
            if let snapshot = statistics?.snapshots["\(scene.camera.id)"] {
                result.memoryBytes = snapshot.memoryBytes
                result.representedMeshes = snapshot.representedMeshes
            }
            return result
        }

        /// SC-003 and SC-004 of specification 009. Timings are recorded; only the memory budget is asserted.
        @Test(.enabled(if: Self.enabled))
        func dynamicGlobalIlluminationBudgets() async throws {
            let size = Self.size
            let frames = Int(ProcessInfo.processInfo.environment["ADAENGINE_PERF_FRAMES"] ?? "") ?? 180
            let off = try await Self.measureMotion(.off, size: size, frames: frames)
            let on = try await Self.measureMotion(.dynamic, size: size, frames: frames)
            func milliseconds(_ value: Double) -> String { String(format: "%.3f", value) }
            func row(_ name: String, _ motion: Motion) -> String {
                "| \(name) | \(milliseconds(Self.median(motion.gpuMilliseconds))) | \(milliseconds(Self.median(motion.illuminationMilliseconds))) | "
                    + "\(milliseconds(Self.median(motion.frameMilliseconds))) | \(milliseconds(motion.frameMilliseconds.max() ?? 0)) |"
            }
            let report = [
                "Moving camera and 16 moving boxes among \(Self.grid * Self.grid) spheres, \(size.width)x\(size.height), \(frames) frames.",
                "Memory \(on.memoryBytes) bytes, \(on.representedMeshes) represented meshes.",
                "| method | median GPU ms | median globalIllumination ms | median frame ms | longest frame ms |",
                "| --- | ---: | ---: | ---: | ---: |",
                row("off", off),
                row("dynamic", on)
            ].joined(separator: "\n")
            print("GI PERF REPORT\n" + report)
            if let path = ProcessInfo.processInfo.environment["ADAENGINE_PERF_OUTPUT"] {
                try report.write(toFile: path, atomically: true, encoding: .utf8)
            }
            #expect(on.illuminationMilliseconds.count == frames)
            #expect(on.representedMeshes > 0)
            #expect(on.memoryBytes > 0 && on.memoryBytes <= 128 * 1024 * 1024)
        }
    }
}
#endif
