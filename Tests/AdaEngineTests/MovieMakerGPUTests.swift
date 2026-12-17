import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Testing

extension Render3DGPUTests {
    @Suite("Movie Maker GPU capture")
    @MainActor
    struct MovieMakerGPU {
        @Test(.enabled(if: GoldenFrame.isEnabled))
        func rejectsCameraWithoutItsRenderPipeline() async throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("AdaMovieMissingPipeline-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let maker = MovieMaker()
            let configuration = MovieRecordingConfiguration(outputURL: root.appendingPathComponent("take.png"), width: 32, height: 24, frameCount: 1)

            await #expect(throws: MovieMakerError.self) {
                try await maker.record(configuration: configuration, make: { app in
                    app.addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(CameraPlugin()).addPlugin(Core2DPlugin())
                    app.spawn("Unconfigured 3D Camera", bundle: Camera3D(camera: Camera()))
                })
            }
            #expect(maker.recordedFrameCount == 0)
        }

        @Test(.enabled(if: GoldenFrame.isEnabled))
        func recordsCameraPixelsAndCameraCut() async throws {
            let previousBackend = unsafe RenderEngine.configurations.preferredBackend
            defer { unsafe RenderEngine.configurations.preferredBackend = previousBackend }
            let backend = try #require(GoldenFrame.activeBackend)
            let requestedBackend: RenderBackendType = switch backend {
            case .metal: .metal
            case .saga: .saga
            }
            unsafe RenderEngine.configurations.preferredBackend = requestedBackend
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("AdaMovieGPU-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            var first: Entity?
            var second: Entity?
            let maker = MovieMaker()
            let config = MovieRecordingConfiguration(outputURL: root.appendingPathComponent("gpu.png"), width: 37, height: 19, frameCount: 2, includesAudio: false)
            try await maker.record(configuration: config, make: { app in
                app.addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(CameraPlugin()).addPlugin(Core2DPlugin()).addPlugin(Light2DPlugin())
                var red = Camera()
                red.backgroundColor = .red
                first = app.spawn("Red", bundle: Camera2D(camera: red))
                var blue = Camera()
                blue.backgroundColor = .blue
                blue.isActive = false
                second = app.spawn("Blue", bundle: Camera2D(camera: blue))
                var overlay = Camera()
                overlay.renderOrder = 1
                overlay.clearFlags = [.depthBuffer, .loadExistingColor]
                app.spawn("Overlay", bundle: Camera2D(camera: overlay))
                app.spawn("Lighting") { LightModulate2D(color: Color(0.99, 0.99, 0.99, 1)) }
            }, update: { _, frame in
                if frame.index == 1 {
                    first?.components[Camera.self]?.isActive = false
                    second?.components[Camera.self]?.isActive = true
                }
            })
            try #require(unsafe RenderEngine.shared.type == requestedBackend)
            let red = try Image(contentsOf: root.appendingPathComponent("gpu00000000.png"))
            let blue = try Image(contentsOf: root.appendingPathComponent("gpu00000001.png"))
            #expect(red.width == 37 && red.height == 19)
            #expect(red.getPixel(x: 18, y: 9).red > 0.9)
            #expect(red.getPixel(x: 18, y: 9).blue < 0.02)
            #expect(blue.getPixel(x: 18, y: 9).blue > 0.9)
            #expect(blue.getPixel(x: 18, y: 9).red < 0.02)
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("gpu.wav").path))
        }
    }
}
