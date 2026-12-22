import AdaECS
@_spi(Internal) @testable import AdaRender
@testable import AdaUI
import Math
import Testing

@MainActor
struct SpatialSurfaceTests {
    @Test func retainedButton() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        let owner = world.spawn("Card")
        var count = 0
        let card = Attachment(id: "one") {
            Button("Choose") { count += 1 }.frame(width: 100, height: 100)
        }.frame(width: 0.1, height: 0.1)
        let surface = SpatialSurface(card, entity: owner, world: world)
        let point = Point(x: 50, y: 50)
        #expect(surface.redraw(after: 0) != nil)
        #expect(surface.contains(point))
        surface.send(.began, at: point)
        surface.send(.cancelled, at: point)
        #expect(count == 0)
        surface.send(.began, at: point)
        surface.send(.ended, at: point)
        #expect(count == 1)
        _ = surface.redraw(after: 1)
        for _ in 0..<120 { #expect(surface.redraw(after: 0.01) == nil) }
    }
}
