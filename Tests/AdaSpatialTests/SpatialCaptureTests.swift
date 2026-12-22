import AdaECS
import AdaSpatial
import AdaTransform
import Math
import Testing

struct SpatialCaptureTests {
    @Test func staggeredReleaseDoesNotReacquire() {
        let left = SpatialGrip(interactor: .leftHand, pose: .identity)
        let right = SpatialGrip(interactor: .rightHand, pose: .identity)
        var filter = SpatialHandFilter()
        var input = SpatialInput(grips: [left])
        #expect(filter.remaining([left, right], alongside: input).map(\.interactor) == [.rightHand])
        input = SpatialInput()
        input.transitions = [(left, .ended)]
        #expect(filter.remaining([left], alongside: input).isEmpty)
        #expect(filter.remaining([left], alongside: SpatialInput()).isEmpty)
        #expect(filter.remaining([], alongside: SpatialInput()).isEmpty)
        #expect(filter.remaining([left], alongside: SpatialInput()).count == 1)
    }

    @Test("Tabletop figures at two centimetres per unit remain selectable")
    func miniature() async {
        let world = World()
        let hero = world.spawn("Hero") {
            Transform(scale: [0.02, 0.02, 0.02])
            SpatialGrabbable(halfExtents: [0.5, 1, 0.5])
        }
        let pinch = SpatialGrip(interactor: .leftHand, pose: .identity)
        world.insertResource(SpatialInput(grips: [pinch]))
        world.insertResource(SpatialSelection())
        world.addSystem(SpatialInteractionSystem.self, on: .update)
        await world.runScheduler(.update)
        #expect(world.getResource(SpatialSelection.self)?.entityID == hero.id)
    }
}
