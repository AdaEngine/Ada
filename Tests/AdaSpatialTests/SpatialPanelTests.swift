import AdaSpatial
import Math
import Testing

struct SpatialPanelTests {
    @Test func transformedHit() throws {
        let matrix = Transform3D(translation: [1, 0, 2], rotation: Quat(axis: [0, 1, 0], angle: 0.4), scale: [0.2, 0.1, 1])
        let target = (matrix * Vector4(0.25, 0.25, 0, 1)).xyz
        var pinch = SpatialGrip(interactor: .leftHand, pose: Transform3D(translation: target))
        let hit = try #require(SpatialHit.panel(pinch, matrix: matrix))
        #expect(abs(hit.uv.x - 0.75) < 0.001)
        #expect(abs(hit.uv.y - 0.25) < 0.001)
        pinch.ray = Ray(origin: .zero, direction: target.normalized)
        let ray = try #require(SpatialHit.panel(pinch, matrix: matrix))
        #expect(abs(ray.uv.x - hit.uv.x) + abs(ray.uv.y - hit.uv.y) < 0.001)
        pinch.ray = Ray(origin: target * 2, direction: -target.normalized)
        #expect(SpatialHit.panel(pinch, matrix: matrix) == nil)
        pinch.ray = nil
        pinch.pose.origin = [5, 0, 0]
        #expect(SpatialHit.panel(pinch, matrix: matrix) == nil)
    }
}
