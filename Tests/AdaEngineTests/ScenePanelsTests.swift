@testable import AdaEngine
@_spi(Internal) @testable import AdaInput
@_spi(Internal) @testable import AdaRender
import Foundation
import Testing

@MainActor
struct ScenePanelsTests {
    @Test func scriptedOwners() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = root.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let code = """
        struct Panels: View {
            let title: String = "Knight"
            var body: some View {
                SpatialView {
                    Attachment(id: "hero") {
                        Button(title) { choose() }
                    }
                    .frame(width: 0.2, height: 0.1)
                    .position(x: 0, y: 0, z: 1)
                    Attachment(id: "sibling") {
                        Button("Other") { choose() }
                    }
                    .frame(width: 0.2, height: 0.1)
                    .position(x: 0, y: 0.4, z: 1)
                }
            }
        }
        """
        try code.write(to: sources.appendingPathComponent("Hero.ada"), atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: root)
        runtime.enableAdaScript(sourceRoot: root)
        world.insertResource(UIComponentRuntimeResource(runtime))
        var contexts: [UIBindingContext] = []
        var chosen: [Int] = []
        let source = UIComponentSource(kind: .script, path: "Sources/Hero.ada", identifier: "Panels")
        for index in 0...1 {
            let component = UIComponent(source: source, behaviour: .worldSpace)
            contexts.append(try #require(component.scriptBindingContext))
            component.scriptBindingContext?.on("choose") { _ in chosen.append(index) }
            world.spawn("Owner") {
                Transform(position: [Float(index), 0, 0])
                component
            }
        }
        let session = SpatialSession(SpatialView { _ in }, in: world)
        try await session.start()
        defer { session.stop() }
        session.tick(delta: 0.016)
        #expect(session.panels.count == 4)
        contexts[0].set("title", to: .string("Archer"))
        await Task.yield()
        session.tick(delta: 0.016)
        #expect(world.getResource(SpatialUIFrame.self)?.targets.count == 1)
        session.tick(delta: 0.016)
        #expect(world.getResource(SpatialUIFrame.self)?.targets.isEmpty == true)
        for point in [Vector3(0, 0.4, 0), Vector3(1, 0, 0)] {
            let ray = Ray(origin: point, direction: [0, 0, 1])
            let grip = SpatialGrip(interactor: .leftHand, pose: .identity, ray: ray)
            world.insertResource(SpatialInput(grips: [grip]))
            session.tick(delta: 0.016)
            var release = SpatialInput()
            release.transitions = [(grip, .ended)]
            world.insertResource(release)
            session.tick(delta: 0.016)
        }
        #expect(chosen == [0, 1])
    }

    @Test func authoredPanels() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        let root = world.spawn("Table") { Transform(position: [0, 0, 1]) }
        var clicks = 0
        let card = world.spawn("Card") { Transform() }
        root.addChild(card)
        var ui = UIComponent(view: Button("Choose") { clicks += 1 }.frame(width: 200, height: 100), behaviour: .worldSpace)
        card.components[UIComponent.self] = ui
        let session = SpatialSession(SpatialView { _ in }, in: world)
        try await session.start()
        defer { session.stop() }
        var camera = Camera()
        camera.logicalViewport.rect = Rect(x: 0, y: 0, width: 400, height: 400)
        camera.viewport = camera.logicalViewport
        var input: Input?
        let id = RID()
        let center = Point(x: 200, y: 200)
        func mouse(_ phase: MouseEvent.Phase, at location: Point) -> MouseEvent {
            MouseEvent(window: id, button: .left, mousePosition: location, phase: phase, modifierKeys: [], time: 0)
        }
        func step(_ events: [any InputEvent] = []) {
            input = Input(gameControllerEngine: nil)
            input?.eventsPool = events
            session.tick(delta: 0.016, camera: (camera, .identity), pointerInput: &input)
        }
        step()
        let first = try #require(session.panels.first)
        #expect(first.1.origin.z == 1)
        let ray = Ray(origin: .zero, direction: [0, 0, 1])
        #expect(session.owner(at: ray) == card.id)
        #expect(clicks == 0)
        step([mouse(.began, at: center), mouse(.ended, at: center)])
        #expect(clicks == 1)
        step([
            TouchEvent(window: id, location: center, phase: .began, time: 1),
            TouchEvent(window: id, location: center, phase: .ended, time: 2)
        ])
        #expect(clicks == 2)
        step([mouse(.began, at: center), mouse(.ended, at: .zero)])
        step([mouse(.began, at: center)])
        input = Input(gameControllerEngine: nil)
        input?.setGameplayInputEnabled(false)
        session.tick(delta: 0.016, camera: (camera, .identity), pointerInput: &input)
        step([mouse(.ended, at: center)])
        #expect(clicks == 2)
        step([mouse(.began, at: center)])
        root.isActive = false
        step()
        #expect(session.panels.isEmpty)
        #expect(world.getResource(SpatialUIFrame.self)?.active.isEmpty == true)
        root.isActive = true
        step([mouse(.ended, at: center)])
        #expect(clicks == 2)
        let grip = SpatialGrip(interactor: .leftHand, pose: .identity, ray: ray)
        world.insertResource(SpatialInput(grips: [grip]))
        session.tick(delta: 0.016)
        var release = SpatialInput()
        release.transitions = [(grip, .ended)]
        world.insertResource(release)
        session.tick(delta: 0.016)
        #expect(clicks == 3)
        let restored = try #require(session.panels.first)
        ui.placement.interactive = false
        ui.placement.depthTest = false
        ui.placement.billboard = .camera
        card.components[UIComponent.self] = ui
        step([mouse(.began, at: center), mouse(.ended, at: center)])
        #expect(session.owner(at: ray) == card.id)
        #expect(clicks == 3)
        root.components[Transform.self] = Transform(position: [0.5, 0, 1])
        step()
        let moved = try #require(session.panels.first)
        #expect(restored.0 === moved.0)
        #expect(!moved.2)
        #expect(moved.1.origin.x == 0.5)
        #expect(abs(moved.1[2].x) > 0.1)
        for _ in 0..<120 { step() }
        #expect(world.getResource(SpatialUIFrame.self)?.targets.isEmpty == true)
        card.removeFromWorld()
        world.flush()
        step()
        #expect(session.panels.isEmpty)
    }
}
