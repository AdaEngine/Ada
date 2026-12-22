import AdaEngine
@_spi(Internal) @testable import AdaRender
import Testing

@MainActor
struct ImmersiveSpaceTests {
    @Test func captureOwnership() async throws {
        let world = World()
        let hero = world.spawn("Hero") {
            Transform()
            SpatialGrabbable(halfExtents: [0.05, 0.05, 0.05])
        }
        var events: [SpatialDragEvent] = []
        let scene = ImmersiveSpace(id: "test") {
            SpatialView { _ in }.onSpatialDrag(target: [hero]) { events.append($0) }
        }
        let session = SpatialSession(scene.makeView(), in: world)
        try await session.start()
        let left = SpatialGrip(interactor: .leftHand, pose: .identity)
        let right = SpatialGrip(interactor: .rightHand, pose: .identity)
        func step(_ grips: [SpatialGrip], released: Bool = false) {
            var input = SpatialInput(grips: grips)
            if released { input.transitions = [(left, .ended)] }
            world.insertResource(input)
            session.tick(delta: 0.016)
        }
        step([left, right])
        #expect(events.map(\.phase) == [.began])
        #expect(world.getResource(SpatialInput.self)?.grips.isEmpty == true)
        step([])
        #expect(events.map(\.phase) == [.began, .cancelled])
        step([left])
        step([], released: true)
        #expect(events.map(\.phase) == [.began, .cancelled, .began, .ended])
        step([left])
        session.stop()
        #expect(events.last?.phase == .cancelled)
    }
}

extension ImmersiveSpaceTests {
    @Test func reopenAndMeasureIdlePanels() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        var frames = 0
        var closes = 0
        for count in [1, 12] {
            let world = World()
            let view = SpatialView { _ in } attachments: {
                for index in 0..<count {
                    Attachment(id: index) {
                        Button("Card") {}.frame(width: 100, height: 100)
                    }
                    .frame(width: 0.1, height: 0.1)
                }
            }.onFrame { _, _ in frames += 1 }.onDisappear { closes += 1 }
            let session = SpatialSession(view, in: world)
            try await session.start()
            session.tick(delta: 0)
            let bytes = session.panels.reduce(0) { $0 + $1.0.size.width * $1.0.size.height * 4 }
            #expect(bytes == count * 200 * 200 * 4)
            let duration = ContinuousClock().measure {
                for _ in 0..<120 {
                    session.tick(delta: 1 / 90)
                    _ = session.panels
                    _ = session.panels
                }
            }
            print("SpatialSession CPU, 120 ticks with two panel reads each, \(count) panels, \(bytes) BGRA bytes, \(duration)")
            #expect(world.getResource(SpatialUIFrame.self)?.targets.isEmpty == true)
            session.stop()
            session.stop()
            session.tick(delta: 1)
            #expect(session.panels.isEmpty)
        }
        #expect(frames == 242)
        #expect(closes == 2)
    }

    @Test func panelBlocksGrabAndRendersOnce() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        let hero = world.spawn("Hero") {
            Transform(position: [0, 0, 1.3])
            SpatialGrabbable(halfExtents: [0.05, 0.05, 0.05])
        }
        let parent = world.spawn("Card rail")
        let sliding = world.spawn("Sliding card")
        parent.addChild(sliding)
        var clicks = 0
        var drags: [SpatialPhase] = []
        let view = SpatialView { _ in } attachments: {
            for id in 0..<12 {
                Attachment(id: id) {
                    Button("Select") { clicks += 1 }.frame(width: 100, height: 100)
                }
                .frame(width: 0.1, height: 0.1)
                .position(x: Float(id) * 0.12, y: 0, z: 1)
                .parent(id == 1 ? sliding : parent)
            }
        }.onSpatialDrag(target: [hero]) { drags.append($0.phase) }
        let session = SpatialSession(view, in: world)
        try await session.start()
        let pinch = SpatialGrip(
            interactor: .pointer(42),
            pose: .identity,
            ray: Ray(origin: .zero, direction: [0, 0, 1])
        )
        func step(_ grips: [SpatialGrip], ending: SpatialPhase? = nil) -> Int {
            var input = SpatialInput(grips: grips)
            if let ending { input.transitions = [(pinch, ending)] }
            world.insertResource(input)
            session.tick(delta: 0.016)
            return world.getResource(SpatialUIFrame.self)?.targets.count ?? -1
        }
        #expect(step([]) == 12)
        for _ in 0..<120 { #expect(step([]) == 0) }
        #expect(step([pinch]) == 1)
        _ = step([], ending: .cancelled)
        #expect(clicks == 0)
        func gesture(_ begin: SpatialGrip, _ end: SpatialGrip) {
            var input = SpatialInput()
            input.transitions = [(begin, .began), (end, .ended)]
            world.insertResource(input)
            session.tick(delta: 0.016)
        }
        let direct = SpatialGrip(interactor: .leftHand, pose: Transform3D(translation: [0, 0, 1]))
        let far = SpatialGrip(interactor: .leftHand, pose: Transform3D(translation: [0, 0, 0.5]))
        gesture(far, direct)
        gesture(direct, far)
        #expect(clicks == 0)
        _ = step([pinch])
        parent.isActive = false
        _ = step([], ending: .ended)
        #expect(session.panels.isEmpty)
        #expect(clicks == 0)
        parent.isActive = true
        _ = step([])
        #expect(session.panels.count == 12)
        _ = step([pinch])
        sliding.components[Transform.self] = Transform(position: [-0.12, 0, -0.2])
        _ = step([], ending: .ended)
        #expect(clicks == 0)
        sliding.components[Transform.self] = Transform()
        gesture(pinch, pinch)
        #expect(clicks == 1)
        let wall = world.spawn("Wall") {
            Transform(position: [0, 0, 0.8])
            Mesh3DComponent(
                mesh: Mesh.generateCube(size: [0.1, 0.1, 0.1], renderDevice: RenderEngine.shared.renderDevice),
                materials: [PBRMaterial()]
            )
        }
        gesture(pinch, pinch)
        #expect(clicks == 1)
        wall.isActive = false
        #expect(drags.isEmpty)
        hero.components[Transform.self] = Transform(position: [0, 0, 0.7])
        _ = step([pinch])
        #expect(drags == [.began])
        hero.isActive = false
        _ = step([pinch])
        _ = step([pinch])
        #expect(drags == [.began, .cancelled])
        session.stop()
        #expect(session.panels.isEmpty)
    }
}

// Compile the DocC example against the public scene API.
@MainActor
private func demoSpace() -> some ImmersiveScene {
    ImmersiveSpace(id: "demo") {
        let cube = Entity(name: "Cube")
        let home = Transform(position: [0, 1.2, 1])
        return SpatialView { content in
            content.world.addEntity(cube)
            cube.components[Transform.self] = home
            cube.components[SpatialGrabbable.self] = SpatialGrabbable(
                halfExtents: [0.05, 0.05, 0.05]
            )
            let mesh = Mesh.generateCube(
                size: [0.1, 0.1, 0.1],
                renderDevice: RenderEngine.shared.renderDevice
            )
            cube.components[Mesh3DComponent.self] = Mesh3DComponent(
                mesh: mesh, materials: [PBRMaterial()]
            )
        } attachments: {
            Attachment(id: "reset") {
                Button("Reset") { cube.components[Transform.self] = home }
            }
            .frame(width: 0.14, height: 0.06)
            .position(x: 0.16, y: 1.2, z: 1)
        }
    }
    .immersionStyle(.mixed)
}
