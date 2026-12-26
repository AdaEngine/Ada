@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
struct ShapeRenderingTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test("Transparent paths stay in layout and paint the current geometry when made visible")
    func invisiblePathsKeepLayout() throws {
        func node(_ mode: ShapeRenderMode) -> ShapeViewNode<RoundedRectangleShape> {
            ShapeViewNode(shape: RoundedRectangleShape(cornerRadius: 4), renderMode: mode, content: EmptyView())
        }
        let shape = node(.fill(.clear))
        let hidden = UIGraphicsContext()
        for width in 143...174 {
            shape.place(in: .zero, anchor: .topLeading, proposal: .init(width: Float(width), height: 23))
            shape.draw(with: hidden)
        }
        #expect(hidden.getDrawCommands().isEmpty)
        #expect(shape.frame.size == Size(width: 174, height: 23))
        shape.update(from: node(.stroke(.clear, StrokeStyle())))
        shape.draw(with: hidden)
        #expect(hidden.getDrawCommands().isEmpty)
        shape.update(from: node(.fill(.green)))
        let visible = UIGraphicsContext()
        shape.draw(with: visible)
        guard case let .drawPath(path, _, .fill(color)) = try #require(visible.getDrawCommands().first) else {
            Issue.record("Expected a visible path after changing the fill")
            return
        }
        #expect(color == .green)
        let expected = RoundedRectangleShape(cornerRadius: 4).path(in: Rect(origin: .zero, size: shape.frame.size))
        var actualElements: [Path.Element] = []
        var expectedElements: [Path.Element] = []
        path.forEach { actualElements.append($0) }
        expected.forEach { expectedElements.append($0) }
        #expect(actualElements == expectedElements)
    }

    @Test
    func cachedSubtreeSkipsContentsWhilePreservingPaintOrderAndClips() throws {
        let bounds = Rect(x: 0, y: 0, width: 40, height: 20)
        let leaf = UILayer(frame: bounds) { context, _ in
            for _ in 0..<2_000 { context.drawRect(bounds, color: .white) }
        }
        let parent = UILayer(frame: bounds) { context, _ in
            context.pushClipRect(bounds)
            leaf.drawLayer(in: context)
            leaf.drawLayer(in: context)
            context.popClipRect()
        }
        var context = UIGraphicsContext()
        context.drawRect(bounds, color: .red)
        parent.drawLayer(in: context)
        context.drawRect(bounds, color: .green)
        let recording = context.commandQueue.snapshot()
        context.drawRect(bounds, color: .blue)

        var events: [String] = []
        recording.replay { command in
            switch command {
            case let .beginLayer(id, _, cacheable):
                events.append(id == leaf.id ? "row" : "parent")
                return !cacheable
            case let .endLayer(id):
                events.append(id == leaf.id ? "/row" : "/parent")
            case .drawQuad(_, _, let color):
                events.append(color == .red ? "red" : "green")
            case .pushClipRect: events.append("push")
            case .popClipRect: events.append("pop")
            case .commit: events.append("commit")
            default: break
            }
            return true
        }
        #expect(events == ["red", "parent", "push", "row", "/row", "row", "/row", "pop", "commit", "/parent", "green"])
        let captured = recording.flattened()
        #expect(captured.count == 4_013)
        #expect(context.getDrawCommands().count == captured.count + 1)
        let quads = captured.filter { command in
            if case .drawQuad = command {
                return true
            }
            return false
        }
        #expect(quads.count == 4_002)
    }

    @Test
    func graphicsContext_fillPath_recordsFillCommand() {
        var path = Path()
        path.addRect(Rect(x: 0, y: 0, width: 40, height: 20))

        let context = makeContext { context in
            context.fill(path, with: .red)
        }

        guard let command = context.getDrawCommands().first else {
            Issue.record("Expected draw command for filled path.")
            return
        }

        guard case let .drawPath(_, transform, mode) = command else {
            Issue.record("Expected first command to be drawPath.")
            return
        }

        guard case let .fill(color) = mode else {
            Issue.record("Expected path drawing mode to be fill.")
            return
        }

        #expect(transform == .identity)
        #expect(color == .red)
    }

    @Test
    func graphicsContext_strokePath_recordsStrokeCommand() {
        var path = Path()
        path.addRect(Rect(x: 0, y: 0, width: 30, height: 30))
        let style = StrokeStyle(lineWidth: 3)

        let context = makeContext { context in
            context.stroke(path, with: .blue, style: style)
        }

        guard let command = context.getDrawCommands().first else {
            Issue.record("Expected draw command for stroked path.")
            return
        }

        guard case let .drawPath(_, transform, mode) = command else {
            Issue.record("Expected first command to be drawPath.")
            return
        }

        guard case let .stroke(color, recordedStyle) = mode else {
            Issue.record("Expected path drawing mode to be stroke.")
            return
        }

        #expect(transform == .identity)
        #expect(color == .blue)
        #expect(recordedStyle == style)
    }

    @Test
    func graphicsContext_fillPath_preservesCurrentTransform() {
        var path = Path()
        path.addRect(Rect(x: 0, y: 0, width: 20, height: 10))

        let context = makeContext { context in
            context.translateBy(x: 24, y: -18)
            context.fill(path, with: .red)
        }

        guard let command = context.getDrawCommands().first else {
            Issue.record("Expected draw command for transformed filled path.")
            return
        }

        guard case let .drawPath(_, transform, .fill(color)) = command else {
            Issue.record("Expected transformed drawPath fill command.")
            return
        }

        #expect(transform == Transform3D(translation: [24, -18, 0]))
        #expect(color == .red)
    }

    @Test
    func graphicsContext_clipPath_recordsPushAndPopCommands() {
        var path = Path()
        path.addRect(Rect(x: 0, y: 0, width: 20, height: 20))

        let context = makeContext { context in
            context.clip(to: path) { clipped in
                clipped.drawRect(Rect(x: 0, y: 0, width: 40, height: 40), color: .red)
            }
        }

        let commands = context.getDrawCommands()
        guard commands.count == 3 else {
            Issue.record("Expected push clip path, draw command, and pop clip path.")
            return
        }

        guard case let .pushClipPath(recordedPath, transform) = commands[0] else {
            Issue.record("Expected first command to push a clip path.")
            return
        }

        #expect(!recordedPath.isEmpty)
        #expect(transform == .identity)

        guard case .drawQuad = commands[1] else {
            Issue.record("Expected clipped body to draw between push and pop.")
            return
        }

        guard case .popClipPath = commands[2] else {
            Issue.record("Expected final command to pop the clip path.")
            return
        }
    }

    @Test
    func tessellator_fillRectProducesTriangleGeometry() {
        var path = Path()
        path.addRect(Rect(x: 0, y: 0, width: 100, height: 60))

        let result = UITessellator().tessellatePathFill(
            path,
            color: .green,
            transform: .identity
        )

        #expect(result.vertices.count == 4)
        #expect(result.indices.count == 6)
        #expect(result.vertices.allSatisfy { $0.color == .green })
        #expect(result.vertices.map(\.position.y).min() == -60)
        #expect(result.vertices.map(\.position.y).max() == 0)
    }

    @Test("Small clockwise fills survive large translations and preserve subpath offsets")
    func translatedFillWinding() {
        var path = Path()
        for base: Float in [0, 16_384] {
            path.move(to: [base, base])
            path.addLine(to: [base, base + 1])
            path.addLine(to: [base + 1, base + 1])
            path.addLine(to: [base + 1, base])
            path.addLine(to: [base, base])
            path.closeSubpath()
        }
        let filled = UITessellator().tessellatePathFill(path, color: .white, transform: .identity)
        #expect(filled.vertices.count == 8)
        #expect(filled.indices == [3, 0, 1, 1, 2, 3, 7, 4, 5, 5, 6, 7])
    }

    @Test("A rounded panel keeps the same triangles and a concave notch remains open")
    func roundedAndConcaveFills() throws {
        let tessellator = UITessellator()
        let panel = RoundedRectangleShape(cornerRadius: 4).path(in: Rect(x: 50, y: 50, width: 80, height: 24))
        let filled = tessellator.tessellatePathFill(panel, color: .blue, transform: .identity)
        let count = UInt32(filled.vertices.count)
        try #require(count == 68)
        var expected: [UInt32] = []
        for index in 0..<(count - 3) {
            expected.append(contentsOf: [count - 1, index, index + 1])
        }
        expected.append(contentsOf: [count - 3, count - 2, count - 1])
        #expect(filled.indices == expected)

        var notch = Path()
        notch.move(to: [0, 0])
        for point: Vector2 in [[6, 0], [6, 6], [4, 6], [4, 2], [2, 2], [2, 6], [0, 6]] {
            notch.addLine(to: point)
        }
        notch.closeSubpath()
        let result = tessellator.tessellatePathFill(notch, color: .blue, transform: .identity)
        #expect(result.indices.count == 18)
        var area: Float = 0
        for offset in stride(from: 0, to: result.indices.count, by: 3) {
            let a = result.vertices[Int(result.indices[offset])].position
            let b = result.vertices[Int(result.indices[offset + 1])].position
            let c = result.vertices[Int(result.indices[offset + 2])].position
            area += abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) * 0.5
        }
        #expect(area == 28)
    }

    @Test
    func tessellator_clipsQuadGeometryAgainstMaskPolygon() {
        let clipPolygon = [
            Vector2(0, 0),
            Vector2(50, 0),
            Vector2(50, -100),
            Vector2(0, -100)
        ]

        let result = UITessellator().tessellateClippedQuad(
            transform: Rect(x: 0, y: 0, width: 100, height: 100).toTransform3D,
            texture: nil,
            color: .red,
            textureIndex: 0,
            clipPolygons: [clipPolygon]
        )

        #expect(!result.vertices.isEmpty)
        #expect(!result.indices.isEmpty)
        #expect(result.vertices.map(\.position.x).min() == 0)
        #expect(result.vertices.map(\.position.x).max() == 50)
        #expect(result.vertices.map(\.position.y).min() == -100)
        #expect(result.vertices.map(\.position.y).max() == 0)
    }

    @Test
    func tessellator_preservesQuadFullyInsideMaskPolygon() {
        let clipPolygon = [
            Vector2(-10, 10),
            Vector2(110, 10),
            Vector2(110, -110),
            Vector2(-10, -110)
        ]

        let result = UITessellator().tessellateClippedQuad(
            transform: Rect(x: 0, y: 0, width: 100, height: 100).toTransform3D,
            texture: nil,
            color: .red,
            textureIndex: 0,
            clipPolygons: [clipPolygon]
        )

        #expect(result.vertices.count == 4)
        #expect(result.indices.count == 6)
    }

    @Test
    func tessellator_doesNotFastAcceptNonRectangularClipBounds() {
        let clipPolygon = [
            Vector2(50, 0),
            Vector2(100, -50),
            Vector2(50, -100),
            Vector2(0, -50)
        ]

        let result = UITessellator().tessellateClippedQuad(
            transform: Rect(x: 10, y: 10, width: 80, height: 80).toTransform3D,
            texture: nil,
            color: .red,
            textureIndex: 0,
            clipPolygons: [clipPolygon]
        )

        #expect(result.vertices.count == 8)
        #expect(result.indices.count == 18)
    }

    @Test
    func tessellator_rejectsQuadFullyOutsideMaskPolygon() {
        let clipPolygon = [
            Vector2(200, 0),
            Vector2(300, 0),
            Vector2(300, -100),
            Vector2(200, -100)
        ]

        let result = UITessellator().tessellateClippedQuad(
            transform: Rect(x: 0, y: 0, width: 100, height: 100).toTransform3D,
            texture: nil,
            color: .red,
            textureIndex: 0,
            clipPolygons: [clipPolygon]
        )

        #expect(result.vertices.isEmpty)
        #expect(result.indices.isEmpty)
    }

    @Test
    func tessellator_strokeCirclePreservesColorAndLineWidth() {
        let path = CircleShape().path(in: Rect(x: 0, y: 0, width: 40, height: 40))

        let result = UITessellator().tessellatePathStroke(
            path,
            lineWidth: 3,
            color: .mint,
            transform: .identity
        )

        #expect(!result.vertices.isEmpty)
        #expect(!result.indices.isEmpty)
        #expect(result.vertices.allSatisfy { $0.color == .mint && $0.lineWidth == 3 })
        #expect(result.vertices.map(\.position.y).min() ?? 1 < 0)
    }

    @Test
    func filledRectangleViewProducesFillPathCommand() {
        let command = pathCommand(for: RectangleShape().fill(Color.red))

        guard case let (_, _, .fill(color))? = command else {
            Issue.record("Expected rendered shape to use fill mode.")
            return
        }

        #expect(color == .red)
    }

    @Test
    func strokedCircleViewProducesStrokePathCommand() {
        let command = pathCommand(for: CircleShape().stroke(Color.blue, lineWidth: 3))

        guard case let (_, _, .stroke(color, style))? = command else {
            Issue.record("Expected rendered shape to use stroke mode.")
            return
        }

        #expect(color == .blue)
        #expect(style.lineWidth == 3)
    }

    @Test
    func backgroundFilledShape_usesLocalPathGeometryAndViewTransform() {
        let tester = ViewTester {
            Text("Shape")
                .background {
                    RectangleShape()
                        .fill(Color.red)
                        .accessibilityIdentifier("bg-shape")
                }
        }
        .performLayout()

        let context = UIGraphicsContext()
        tester.containerView.viewTree.rootNode.draw(with: context)

        guard let (path, transform, mode) = firstPathCommand(in: context) else {
            Issue.record("Expected background shape drawPath command.")
            return
        }

        guard case let .fill(color) = mode, color == .red else {
            Issue.record("Expected background shape fill mode.")
            return
        }

        var firstPoint: Vector2?
        path.forEach { element in
            guard firstPoint == nil else {
                return
            }
            if case let .move(to: point) = element {
                firstPoint = point
            }
        }

        #expect(firstPoint == Vector2.zero)
        #expect(transform != .identity)
    }

    @Test
    func maskShapeModifier_wrapsContentDrawingInClipPath() {
        let tester = ViewTester {
            Color.red
                .frame(width: 80, height: 80)
                .mask(RoundedRectangleShape(cornerRadius: 12))
        }
        .setSize(Size(width: 120, height: 120))
        .performLayout()

        let context = UIGraphicsContext()
        tester.containerView.draw(
            in: Rect(origin: .zero, size: tester.containerView.frame.size),
            with: context
        )

        let commands = context.getDrawCommands()
        guard let pushIndex = commands.firstIndex(where: {
            if case .pushClipPath = $0 {
                return true
            }
            return false
        }) else {
            Issue.record("Expected mask modifier to push a clip path.")
            return
        }

        guard let drawIndex = commands.firstIndex(where: {
            if case .drawQuad = $0 {
                return true
            }
            return false
        }) else {
            Issue.record("Expected masked content to draw a quad.")
            return
        }

        guard let popIndex = commands.firstIndex(where: {
            if case .popClipPath = $0 {
                return true
            }
            return false
        }) else {
            Issue.record("Expected mask modifier to pop the clip path.")
            return
        }

        #expect(pushIndex < drawIndex)
        #expect(drawIndex < popIndex)
    }

    @Test
    func rectangleMask_usesRectangularClipFastPath() {
        let tester = ViewTester {
            Color.red
                .frame(width: 80, height: 80)
                .mask(RectangleShape())
        }
        .setSize(Size(width: 120, height: 120))
        .performLayout()

        let context = UIGraphicsContext()
        tester.containerView.draw(
            in: Rect(origin: .zero, size: tester.containerView.frame.size),
            with: context
        )

        let commands = context.getDrawCommands()
        #expect(commands.contains { command in
            if case .pushClipRect = command {
                return true
            }
            return false
        })
        #expect(!commands.contains { command in
            if case .pushClipPath = command {
                return true
            }
            return false
        })
    }

    @Test
    func transformedClipRect_appliesTranslationAndFallsBackForRotation() throws {
        var translatedContext = UIGraphicsContext()
        translatedContext.translateBy(x: 30, y: -40)

        let didPushTranslatedClip = translatedContext.pushTransformedClipRect(Rect(x: 0, y: 0, width: 80, height: 60))
        #expect(didPushTranslatedClip)
        let translatedCommand = try #require(translatedContext.getDrawCommands().first)
        guard case let .pushClipRect(rect) = translatedCommand else {
            Issue.record("Expected a rectangular clip command.")
            return
        }
        #expect(rect == Rect(x: 30, y: 40, width: 80, height: 60))

        var rotatedContext = UIGraphicsContext()
        rotatedContext.rotate(by: .degrees(45))
        let didPushRotatedClip = rotatedContext.pushTransformedClipRect(Rect(x: 0, y: 0, width: 80, height: 60))
        #expect(!didPushRotatedClip)
        #expect(rotatedContext.getDrawCommands().isEmpty)
    }

    private func makeContext(
        _ configure: (inout UIGraphicsContext) -> Void
    ) -> UIGraphicsContext {
        var context = UIGraphicsContext()
        configure(&context)
        return context
    }

    private func pathCommand<Content: View>(
        for rootView: Content
    ) -> (Path, Transform3D, UIGraphicsContext.PathDrawingMode)? {
        let tester = ViewTester(rootView: rootView)
            .setSize(Size(width: 120, height: 120))
            .performLayout()

        let context = UIGraphicsContext()
        tester.containerView.draw(
            in: Rect(origin: .zero, size: tester.containerView.frame.size),
            with: context
        )

        return firstPathCommand(in: context)
    }

    private func firstPathCommand(
        in context: UIGraphicsContext
    ) -> (Path, Transform3D, UIGraphicsContext.PathDrawingMode)? {
        for command in context.getDrawCommands() {
            if case let .drawPath(path, transform, mode) = command {
                return (path, transform, mode)
            }
        }

        return nil
    }
}
