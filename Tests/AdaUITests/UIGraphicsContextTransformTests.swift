@testable import AdaUI
import Math
import Testing

@MainActor
@Suite("Graphics context local transforms")
struct UIGraphicsContextTransformTests {
    @Test("Local rectangle commands preserve the entire parent transform")
    func parentBasisAndProjection() throws {
        let parent = Transform3D(
            [0.25, 2, 0.125, 0.25],
            [-3, 0.5, 0.75, -0.5],
            [0, -2, 2, 1],
            [122, -37, 3, 1]
        )
        let rect = Rect(x: -3.25, y: 1.75, width: 43.5, height: 13.25)
        var context = UIGraphicsContext()
        context.setTransform(parent)
        context.translateBy(x: 0, y: 0)
        context.translateBy(x: 8.5, y: -3)
        context.scaleBy(x: -0.75, y: 2)
        let expected = parent * Transform3D(translation: [8.5, -3, 0]) * Transform3D(scale: [-0.75, 2, 1])
        #expect(context.transform == expected)
        let local = Transform3D(translation: [rect.midX, -rect.midY, 0], rotation: .identity, scale: [rect.width, rect.height, 1])
        #expect(rect.toTransform3D == local)
        context.drawRect(rect, color: .white)
        guard case let .drawQuad(actual, _, _) = try #require(context.getDrawCommands().first) else {
            Issue.record("Expected a rectangle")
            return
        }
        #expect(actual == expected * local)
        let clipped = context.pushTransformedClipRect(rect)
        #expect(!clipped)
    }

    @Test("Reject a non-finite rectangle before submitting a clip")
    func nonFiniteClip() {
        var context = UIGraphicsContext()
        let clipped = context.pushTransformedClipRect(Rect(x: 0, y: 1, width: .infinity, height: 8))
        #expect(!clipped)
        #expect(context.getDrawCommands().isEmpty)
    }

    @Test("Mirrored clipping is normalized before the device scale is applied")
    func mirroredClip() throws {
        var context = UIGraphicsContext()
        context.translateBy(x: 100, y: -75)
        context.scaleBy(x: -2, y: -3)
        let rect = Rect(x: 5, y: 2, width: 15, height: 8)
        let clipped = context.pushTransformedClipRect(rect)
        #expect(clipped)
        guard case let .pushClipRect(clip) = try #require(context.getDrawCommands().first) else {
            Issue.record("Expected a scissor rectangle")
            return
        }
        #expect(clip == Rect(x: 60, y: 45, width: 30, height: 24))
    }

    @Test
    func childTranslationUsesParentScale() {
        var context = UIGraphicsContext()
        context.setTransform(
            Transform3D(translation: [100, -50, 0])
                * Transform3D(scale: [2, 3, 1])
        )
        context.translateBy(x: 10, y: -5)

        #expect(abs(context.transform.origin.x - 120) < 0.001)
        #expect(abs(context.transform.origin.y + 65) < 0.001)
    }

    @Test(arguments: [Float(0.75), 1, 1.08, 1.2])
    func insetIconStaysCenteredWhenButtonScales(scale: Float) {
        var context = UIGraphicsContext()
        context.setTransform(
            Transform3D(translation: [100, -50, 0])
                * Transform3D(translation: [24, -24, 0])
                * Transform3D(scale: [scale, scale, 1])
                * Transform3D(translation: [-24, 24, 0])
        )
        context.translateBy(x: 12, y: -12)
        let iconCenter = context.transform * Vector4(12, -12, 0, 1)

        #expect(abs(iconCenter.x - 124) < 0.001)
        #expect(abs(iconCenter.y + 74) < 0.001)
    }

    @Test
    func localScalePreservesContextOrigin() {
        var context = UIGraphicsContext()
        context.translateBy(x: 100, y: -50)
        context.scaleBy(x: 2, y: 3)

        #expect(abs(context.transform.origin.x - 100) < 0.001)
        #expect(abs(context.transform.origin.y + 50) < 0.001)
    }

    @Test
    func localRotationPreservesContextOrigin() {
        var context = UIGraphicsContext()
        context.translateBy(x: 100, y: -50)
        context.rotate(by: .degrees(90))
        let point = context.transform * Vector4(10, 0, 0, 1)

        #expect(abs(point.x - 100) < 0.001)
        #expect(abs(point.y + 40) < 0.001)
    }

    @Test
    func concatenationUsesLocalCoordinates() {
        var context = UIGraphicsContext()
        context.translateBy(x: 100, y: -50)
        context.concatenate(Transform3D(scale: [2, 3, 1]))
        let point = context.transform * Vector4(10, -5, 0, 1)

        #expect(abs(point.x - 120) < 0.001)
        #expect(abs(point.y + 65) < 0.001)
    }
}
