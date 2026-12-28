import AdaCorePipelines
@testable import AdaRender
@testable import AdaUI
import Math
import Testing

@MainActor
struct GlassBackgroundCaptureTests {
    @Test
    func horizontalPrefilterKeepsTheOriginalSamplingDomain() throws {
        let size = SizeInt(width: 1920, height: 1080)

        func region(center: Vector3, bounds: Vector2, style: Glass, scale: Float = 1, height: Float = 1080) -> Rect? {
            let viewport = Rect(x: 0, y: 0, width: 1920, height: height)
            let vertices = UITessellator().tessellateGlassQuad(
                transform: Transform3D(translation: center, rotation: .identity, scale: [bounds.x, bounds.y, 1]),
                halfSize: bounds * 0.5,
                configuration: style,
                scaleFactor: scale
            )
            let capture = GlassBackgroundCapture.region(vertices: vertices, viewport: viewport, scaleFactor: 1, textureSize: size)
            return GlassHorizontalPrefilter.region(vertices: vertices, capture: capture, viewport: viewport, textureSize: size, scaleFactor: 1)
        }

        let supported = try #require(region(center: [960, -540, 0], bounds: [900, 340], style: .regular))
        #expect(supported.minX < 1920)
        #expect(supported.maxX > 1920)
        #expect(region(center: [200, -540, 0], bounds: [900, 340], style: .regular) == nil)
        #expect(region(center: [960, -540, 0], bounds: [100, 30], style: .regular) == nil)
        #expect(region(center: [960, -540, 0], bounds: [900, 340], style: .clear) == nil)
        #expect(region(center: [960, -540, 0], bounds: [900, 340], style: .regular, scale: 2) == nil)
        #expect(region(center: [960, -540, 0], bounds: [900, 340], style: .regular.blurRadius(7), scale: 2) != nil)
        #expect(region(center: [960, -540, 0], bounds: [900, 340], style: .regular, height: 600) == nil)
    }

    @Test
    func alternatingGlassWindowsReuseTheirCaptureTextures() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let background = GlassBackgroundTexture()
        let editor = background.captureTarget(size: [64, 48], scaleFactor: 1)
        let game = background.captureTarget(size: [96, 54], scaleFactor: 1)
        #expect(editor !== game)
        #expect(background.captureTarget(size: [64, 48], scaleFactor: 1) === editor)
        #expect(background.texture === editor)
        #expect(background.captureTarget(size: [96, 54], scaleFactor: 1) === game)
        #expect(background.captureTarget(size: [96, 54], scaleFactor: 2) !== game)
    }

    @Test
    func captureIncludesBlurAndRefractionWithoutCopyingTheWholeTarget() {
        let vertices = UITessellator().tessellateGlassQuad(
            transform: Transform3D(translation: [200, -200, 0], rotation: Quat(axis: [0, 0, 1], angle: 0), scale: [200, 80, 1]),
            halfSize: [100, 40],
            configuration: .regular,
            scaleFactor: 3
        )
        let rect = GlassBackgroundCapture.region(
            vertices: vertices,
            viewport: Rect(x: 0, y: 0, width: 1200, height: 2400),
            scaleFactor: 3,
            textureSize: [1200, 2400]
        )
        #expect(rect.minX < 300 - 42)
        #expect(rect.maxX > 900 + 42)
        #expect(rect.minY < 480 - 42)
        #expect(rect.maxY > 720 + 42)
        #expect(rect.width * rect.height < 1200 * 2400 / 4)
    }

    @Test
    func captureClampsRotatedAndEdgeGlassToTheTexture() {
        let vertices = UITessellator().tessellateGlassQuad(
            transform: Transform3D(translation: [5, -5, 0], rotation: Quat(axis: [0, 0, 1], angle: .pi / 4), scale: [120, 60, 1]),
            halfSize: [60, 30],
            configuration: .regular.dispersionStrength(1),
            scaleFactor: 2
        )
        let rect = GlassBackgroundCapture.region(
            vertices: vertices,
            viewport: Rect(x: 0, y: 0, width: 400, height: 800),
            scaleFactor: 2,
            textureSize: [400, 800]
        )
        #expect(rect.minX == 0)
        #expect(rect.minY == 0)
        #expect(rect.maxX <= 400)
        #expect(rect.maxY <= 800)
        #expect(rect.maxX > 100)
    }

    @Test
    func invalidGeometryFallsBackToACompleteSnapshot() {
        let vertices = UITessellator().tessellateGlassQuad(
            transform: .identity, halfSize: [10, 10], configuration: .regular.blurRadius(.infinity), scaleFactor: 1
        )
        #expect(GlassBackgroundCapture.region(
            vertices: vertices,
            viewport: Rect(x: 0, y: 0, width: 400, height: 800),
            scaleFactor: 1,
            textureSize: [400, 800]
        ) == Rect(x: 0, y: 0, width: 400, height: 800))
    }
}
