import AdaRender
@testable import AdaSprite
import AdaUtils
import Math
import Testing

@Suite struct SpriteRunTests {
    @Test func stableParallelAppend() {
        let coords: [Vector2] = [[0.1, 0.3], [0.8, 0.3], [0.8, 0.9], [0.1, 0.9]]
        let points = (0..<35_003).map { index in
            SpriteRun.Quad(x: Float(index), y: -3, width: 12, height: 8, tint: index.isMultiple(of: 2) ? .red : .white)
        }
        let first = SpriteInstanceData(
            destination: Rect(x: -6, y: -4, width: 12, height: 8),
            source: Rect(x: 0, y: 0, width: 1, height: 1),
            textureCoordinates: coords,
            transform: Transform3D(translation: [0, -3, 7]),
            color: .red
        )
        var serial = [first]
        var parallel = [first]
        SpriteRun.write([], layer: 7, uv: coords, into: &parallel)
        #expect(parallel.count == 1)
        SpriteRun.write(points, layer: 7, uv: coords, into: &serial, workers: 1)
        SpriteRun.write(points, layer: 7, uv: coords, into: &parallel, workers: 4)
        #expect(parallel.count == points.count + 1)
        #expect(parallel[0].origin == first.origin)
        #expect(parallel[1].origin == first.origin)
        #expect(parallel[1].bottomUV == first.bottomUV)
        #expect(parallel[1].topUV == first.topUV)
        #expect(parallel[1].axisX == first.axisX)
        #expect(parallel[1].axisY == first.axisY)
        let identical = parallel.indices.allSatisfy {
            let lhs = parallel[$0]
            let rhs = serial[$0]
            return lhs.origin == rhs.origin && lhs.color == rhs.color && lhs.axisX == rhs.axisX && lhs.axisY == rhs.axisY
                && lhs.bottomUV == rhs.bottomUV && lhs.topUV == rhs.topUV
        }
        #expect(identical)
        #expect(parallel.last?.origin.x == Float(points.count - 1) - 6)
    }
}
