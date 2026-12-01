@_spi(AdaEngine) import AdaEngine
import Math
import Testing

@testable import AdaEditor

@MainActor
struct EditorRotationGizmoStrokeTests {
    @Test("The rendered rotation stroke narrows continuously near an edge-on view")
    func edgeOnTransition() throws {
        func strokeWidth(at angle: Float) throws -> Float {
            let gizmo = try #require(EditorTransformGizmo(
                tool: .rotate,
                transform: Transform(rotation: Quat(axis: .up, angle: angle), position: Vector3(0, 0, 0.5)),
                parent: .identity,
                viewProjection: .identity,
                size: Size(width: 640, height: 480),
                is2D: false
            ))
            var context = UIGraphicsContext()
            gizmo.draw(in: &context, highlighted: .x, only: .x, strokeAppearance: .sceneViewport)
            let fills = context.getDrawCommands().compactMap { command -> Path? in
                if case let .drawPath(path, _, .fill) = command {
                    return path
                }
                return nil
            }
            try #require(fills.count == 2)
            for path in fills {
                checkSimpleCrossSections(path)
            }
            let stroke = fills[1]
            var left = Float.infinity
            var right = -Float.infinity
            stroke.forEach { element in
                switch element {
                case let .move(to: point), let .line(to: point):
                    left = min(left, point.x)
                    right = max(right, point.x)
                default:
                    break
                }
            }
            return right - left
        }

        let merged = try strokeWidth(at: 0.081)
        let opening = try strokeWidth(at: 0.0845)
        _ = try strokeWidth(at: 0.094)
        _ = try strokeWidth(at: 0.14)
        let faceOn = try strokeWidth(at: .pi / 2)
        #expect(abs(merged - 4) < 0.05)
        #expect(abs(opening - merged) < 1)
        #expect(faceOn > 120)
    }

    private func checkSimpleCrossSections(_ path: Path) {
        func side(_ point: Vector2, of start: Vector2, _ end: Vector2) -> Float {
            let span = end - start
            let offset = point - start
            return span.x * offset.y - span.y * offset.x
        }
        var vertices: [Vector2] = []
        path.forEach { element in
            switch element {
            case let .move(to: point):
                vertices = [point]
            case let .line(to: point):
                vertices.append(point)
            case .closeSubpath where vertices.count == 4:
                let a = vertices[0], b = vertices[1], c = vertices[2], d = vertices[3]
                let first = side(b, of: d, a) * side(c, of: d, a)
                let second = side(d, of: b, c) * side(a, of: b, c)
                #expect(first >= 0 || second >= 0, "Cross-sections must not cross inside a filled quad")
            default:
                break
            }
        }
    }
}
