@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

@MainActor
@Suite("Playtest picking")
struct EditorPlayPickingTests {
    @Test("The displayed image selects the topmost overlapping sprite and ignores letterboxing")
    func picksVisibleSpriteAndRejectsLetterbox() {
        let world = World()
        _ = world.spawn("Lower") {
            Transform(position: Vector3(0, 0, 0.2))
            GlobalTransform(matrix: Transform3D(translation: Vector3(0, 0, 0.2)))
            Sprite()
        }
        let top = world.spawn("Top") {
            Transform(position: Vector3(0, 0, 0.8))
            GlobalTransform(matrix: Transform3D(translation: Vector3(0, 0, 0.8)))
            Sprite()
        }
        let size = Size(width: 100, height: 100)
        let camera = SpritePickingCamera(
            entityID: 0,
            viewport: Rect(x: 0, y: 25, width: 100, height: 50),
            projection: .identity,
            worldTransform: .identity
        )
        let picking = EditorPlayPicking()
        picking.capture(world: world, cameras: [camera], imageSize: size, mode: .twoD)

        #expect(picking.pick(at: Point(x: 50, y: 50), in: size, mode: .twoD) == .scene(top.id))
        #expect(picking.pick(at: Point(x: 5, y: 32), in: size, mode: .twoD) == .scene(nil))
        #expect(picking.pick(at: Point(x: 50, y: 10), in: size, mode: .twoD) == .outside)
    }

    @Test("Overlapping cameras select the object from the camera drawn last")
    func picksFromRenderedCameraOrder() {
        let world = World()
        let first = world.spawn("First sprite") {
            Transform(position: Vector3(0, 0, 0.3))
            GlobalTransform(matrix: Transform3D(translation: Vector3(0, 0, 0.3)))
            Sprite()
        }
        let second = world.spawn("Second sprite") {
            Transform(position: Vector3(3, 0, 0.3))
            GlobalTransform(matrix: Transform3D(translation: Vector3(3, 0, 0.3)))
            Sprite()
        }
        let size = Size(width: 100, height: 100)
        let viewport = Rect(origin: .zero, size: size)
        let firstCamera = SpritePickingCamera(entityID: first.id, viewport: viewport, projection: .identity, worldTransform: .identity)
        let secondCamera = SpritePickingCamera(
            entityID: second.id, viewport: viewport, projection: .identity, worldTransform: Transform3D(translation: Vector3(3, 0, 0))
        )
        let picking = EditorPlayPicking()
        let point = Point(x: 50, y: 50)

        picking.capture(world: world, cameras: [firstCamera, secondCamera], imageSize: size, mode: .twoD, renderedCameraIDs: [first.id, second.id])
        #expect(picking.pick(at: point, in: size, mode: .twoD) == .scene(second.id))
        picking.capture(world: world, cameras: [firstCamera, secondCamera], imageSize: size, mode: .twoD, renderedCameraIDs: [second.id, first.id])
        #expect(picking.pick(at: point, in: size, mode: .twoD) == .scene(first.id))
    }

    @Test("The displayed 3D image selects the nearest intersected surface and rejects geometry beyond the far plane")
    func picksNearest3DSurface() {
        let world = World()
        let far = addTerrain(to: world, height: 0.1)
        let near = addTerrain(to: world, height: 0.6)
        _ = addTerrain(to: world, height: -0.2)
        let size = Size(width: 100, height: 100)
        let camera = SpritePickingCamera(
            entityID: 0,
            viewport: Rect(origin: .zero, size: size),
            projection: .identity,
            worldTransform: Transform3D([1, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 1, 0, 1])
        )
        let picking = EditorPlayPicking()
        let center = Point(x: 50, y: 50)
        picking.capture(world: world, cameras: [camera], imageSize: size, mode: .threeD)

        #expect(picking.pick(at: center, in: size, mode: .threeD) == .scene(near.id))
        #expect(picking.pick(at: Point(x: 95, y: 95), in: size, mode: .threeD) == .scene(nil))

        world.removeEntity(near)
        #expect(picking.pick(at: center, in: size, mode: .threeD) == .scene(near.id))
        picking.capture(world: world, cameras: [camera], imageSize: size, mode: .threeD)
        #expect(picking.pick(at: center, in: size, mode: .threeD) == .scene(far.id))

        world.removeEntity(far)
        picking.capture(world: world, cameras: [camera], imageSize: size, mode: .threeD)
        #expect(picking.pick(at: center, in: size, mode: .threeD) == .scene(nil))
    }

    private func addTerrain(to world: World, height: Float) -> Entity {
        let position = Vector3(0, height, 0)
        return world.spawn("Terrain \(height)") {
            Transform(position: position)
            GlobalTransform(matrix: Transform3D(translation: position))
            Terrain3D(resolution: 2, size: 1)
        }
    }
}
