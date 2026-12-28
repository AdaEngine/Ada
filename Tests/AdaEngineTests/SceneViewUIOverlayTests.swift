@testable import AdaEngine
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaRender
@testable import AdaUI
import Foundation
import Testing

private let overlayGPUSmokeEnabled = ProcessInfo.processInfo.environment["ADAENGINE_VIEWPORT_OVERLAY_GPU"] == "1"

/// A `UIComponent` overlay belongs to the game's own frame: it is drawn into the texture that ``SceneView`` shows and
/// captures read, and it receives the input forwarded to that scene.
@MainActor
@Suite("SceneView UI overlays", .serialized)
struct SceneViewUIOverlayTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            if !overlayGPUSmokeEnabled {
                unsafe RenderEngine.configurations.preferredBackend = .headless
            }
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneViewUIOverlayTests")))
        }
    }

    @Test("A focused viewport wraps Tab and consumes button activation", arguments: [KeyCode.enter, .space])
    func keyboardEntersOverlay(activation: KeyCode) async throws {
        let presses = Presses()
        let game = Game(overlay: makeButton(presses))
        defer { game.coordinator.shutdown() }
        try await game.start()
        try await game.frame()
        let host = UIContainerView(rootView: OffscreenViewportView(delegate: game.coordinator, activatesOnFocus: true))
        host.frame = Rect(origin: .zero, size: Size(width: 128, height: 96))
        host.layoutSubviews()
        let world = try #require(game.coordinator.appWorlds?.main)
        let traversal = Array(repeating: KeyCode.tab, count: activation == .space ? 2 : 3)
        for key in traversal + [activation] {
            host.onKeyEvent(KeyEvent(window: game.window, keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false))
            host.onKeyEvent(KeyEvent(window: game.window, keyCode: key, modifiers: [], status: .up, time: 0, isRepeated: false))
            let pending = try #require(world.getResource(Input.self)).pendingEventsPool
            #expect(!pending.contains { ($0 as? KeyEvent)?.keyCode == activation })
            try await game.frame()
        }
        #expect(presses.count == 1)
    }

    @Test("An overlay activation keeps its target when Tab follows it during a standalone frame")
    func activationBeforeFocusChange() async throws {
        let presses = Presses()
        let game = Game(overlay: makeButton(presses))
        defer { game.coordinator.shutdown() }
        try await game.start()
        try await game.frame()
        let tab = KeyEvent(window: game.window, keyCode: .tab, modifiers: [], status: .down, time: 0, isRepeated: false)
        try #require(game.coordinator.offerTab(tab))

        // The accepted update owns the ECS world. Focus can still leave the
        // button before the next frame, but the preceding press belongs to it.
        game.coordinator.tick(0.016)
        try #require(game.coordinator.standaloneTickInFlight)
        game.coordinator.receiveInputEvent(
            KeyEvent(window: game.window, keyCode: .enter, modifiers: [], status: .down, time: 1, isRepeated: false)
        )
        #expect(!game.coordinator.offerTab(tab))
        game.coordinator.receiveInputEvent(
            KeyEvent(window: game.window, keyCode: .enter, modifiers: [], status: .up, time: 2, isRepeated: false)
        )
        try await game.frame()
        #expect(presses.count == 1)
        let input = try #require(game.coordinator.appWorlds?.main.getResource(Input.self))
        #expect(!input.pendingEventsPool.contains { ($0 as? KeyEvent)?.keyCode == .enter })
    }

    @Test("A click in the viewport reaches the overlay button and is kept from the scene")
    func overlayReceivesViewportInput() async throws {
        let presses = Presses()
        let game = Game(overlay: makeButton(presses))
        defer { game.coordinator.shutdown() }
        try await game.start()

        let window = game.window
        game.click(at: Point(20, 20), window: window, phase: .began)
        try await game.frame()
        #expect(try game.isScenePickingBlocked)
        let world = try #require(game.coordinator.appWorlds?.main)
        let captured = try #require(world.getResource(Input.self))
        #expect(!captured.isActionPressed("Fire"))
        #expect(!captured.isActionJustPressed("Fire"))
        game.click(at: Point(20, 20), window: window, phase: .ended)
        try await game.frame()
        #expect(presses.count == 1)

        game.click(at: Point(100, 80), window: window, phase: .began)
        try await game.frame()
        #expect(try !game.isScenePickingBlocked)
        let gameplay = try #require(world.getResource(Input.self))
        #expect(gameplay.isActionPressed("Fire"))
        #expect(gameplay.isActionJustPressed("Fire"))
        game.click(at: Point(100, 80), window: window, phase: .ended)
        try await game.frame()
        #expect(presses.count == 1)
    }

    @Test("The overlay is drawn by the pass that composes the game frame")
    func overlayProducesRenderItems() async throws {
        let game = Game(overlay: makeButton(Presses()))
        defer { game.coordinator.shutdown() }
        try await game.start()
        try await game.frame()

        #expect(try !game.overlayRenderItems.isEmpty)
    }

    @Test("Disabled and removed entities take their overlay out of the frame")
    func overlayFollowsItsEntity() async throws {
        let component = makeButton(Presses())
        let game = Game(overlay: component)
        defer { game.coordinator.shutdown() }
        try await game.start()
        try await game.frame()
        let view = try component.resolveView(runtime: nil)
        #expect(view.window != nil)
        #expect(view.frame.size == Size(width: 128, height: 96))

        let world = try #require(game.coordinator.appWorlds?.main)
        let entity = try #require(world.getEntities().first { $0.name == "HUD" })
        entity.isActive = false
        try await game.frame()
        try await game.frame()
        #expect(view.window == nil)
        #expect(try game.overlayRenderItems.isEmpty)

        entity.isActive = true
        try await game.frame()
        #expect(view.window != nil)

        world.removeEntity(entity)
        try await game.frame()
        #expect(view.window == nil)
    }

    @Test("A broken interface source is reported once to the runtime log")
    func brokenSourceIsReported() async throws {
        RuntimeLogStore.shared.setEnabled(true)
        let cursor = RuntimeLogStore.shared.read(after: Int.max, limit: 1).nextCursor
        let game = Game(overlay: UIComponent(source: UIComponentSource(path: "@res://Missing.ui")))
        defer { game.coordinator.shutdown() }
        try await game.start()
        try await game.frame()
        try await game.frame()

        let reports = RuntimeLogStore.shared.read(after: cursor, limit: 1000).entries.filter { $0.label == "AdaUI.ViewportOverlay" }
        #expect(reports.count == 1)
    }

    @Test("The plugin leaves a world with window overlays alone and installs once")
    func pluginIsInertWhereOverlaysAreAlreadyMounted() {
        let windowed = AppWorlds(main: World(name: "Windowed"))
        windowed.insertResource(UIOverlayMounts())
        ViewportUIOverlayPlugin().setup(in: windowed)
        #expect(windowed.main.getResource(ViewportUIOverlay.self) == nil)

        let offscreen = AppWorlds(main: World(name: "Offscreen"))
        ViewportUIOverlayPlugin().setup(in: offscreen)
        let surface = offscreen.main.getResource(ViewportUIOverlay.self)?.surface
        ViewportUIOverlayPlugin().setup(in: offscreen)
        #expect(surface != nil)
        #expect(offscreen.main.getResource(ViewportUIOverlay.self)?.surface === surface)
    }

    @Test("A captured game frame contains the overlay", .enabled(if: overlayGPUSmokeEnabled), arguments: [false, true])
    func capturedFrameContainsTheOverlay(usesPerspectiveCamera: Bool) async throws {
        let game = Game(overlay: makeButton(Presses()), usesPerspectiveCamera: usesPerspectiveCamera)
        defer { game.coordinator.shutdown() }
        try await game.start()
        let source = try #require(game.coordinator.frameSource)
        for _ in 0..<40 {
            game.coordinator.tick(0.016)
            try await Task.sleep(for: .milliseconds(20))
        }
        let frame = try await source.captureFrame(after: 0)

        let inside = pixel(of: frame.image, x: 20, y: 20)
        let outside = pixel(of: frame.image, x: 100, y: 80)
        #expect(inside.red > 200 && inside.green < 60 && inside.blue < 60, "overlay pixel \(inside)")
        #expect(outside.red < 200 || outside.green > 60, "scene pixel \(outside)")
    }

    @Test("Glass samples intervening UI and preserves the layers in the resized game frame", .enabled(if: overlayGPUSmokeEnabled))
    func capturedGlassUsesCurrentOverlayLayers() async throws {
        func glassOverlay(accent: Color) -> UIComponent {
            UIComponent(view: ZStack {
                Color.black
                Color.clear.frame(width: 440, height: 280).glassEffect(.regular, in: .rect(cornerRadius: 28))
                accent.frame(width: 94, height: 80)
                Color.clear.frame(width: 360, height: 220).glassEffect(.regular, in: .rect(cornerRadius: 24))
                Color.green.frame(width: 22, height: 22).offset(x: 80)
            }.frame(maxWidth: .infinity, maxHeight: .infinity), behaviour: .overlay)
        }
        let game = Game(overlay: glassOverlay(accent: .red))
        let otherGame = Game(overlay: glassOverlay(accent: .blue))
        defer { game.coordinator.shutdown() }
        defer { otherGame.coordinator.shutdown() }
        try await game.start(size: SizeInt(width: 704, height: 512))
        try await otherGame.start(size: SizeInt(width: 600, height: 440))
        let source = try #require(game.coordinator.frameSource)
        let otherSource = try #require(otherGame.coordinator.frameSource)

        for size in [SizeInt(width: 704, height: 512), SizeInt(width: 640, height: 480)] {
            game.coordinator.updateSize(size, scaleFactor: 1)
            for _ in 0..<12 {
                try await game.frame()
                try await otherGame.frame()
                try await Task.sleep(for: .milliseconds(5))
            }
            let image = try await source.captureFrame(after: 0).image
            try #require(image.width == size.width && image.height == size.height)
            let center = pixel(of: image, x: size.width / 2, y: size.height / 2)
            let foreground = pixel(of: image, x: size.width / 2 + 80, y: size.height / 2)
            let outside = pixel(of: image, x: 8, y: 8)
            #expect(center.red > 200 && center.green > 15 && center.green < 100)
            #expect(foreground.red == 0 && foreground.green == 255 && foreground.blue == 0)
            #expect(outside.red == 0 && outside.green == 0 && outside.blue == 0)
            let otherImage = try await otherSource.captureFrame(after: 0).image
            try #require(otherImage.width == 600 && otherImage.height == 440)
            let otherCenter = pixel(of: otherImage, x: 300, y: 220)
            #expect(otherCenter.blue > 200 && otherCenter.red < 100)
        }
    }

    @Test("Edit and Play share the camera panel but only Play dispatches", arguments: [false, true])
    func worldSpaceCamera(play: Bool) async throws {
        let presses = Presses()
        var ui = UIComponent(
            view: Button(action: { presses.count += 1 }, label: { Color.red.frame(width: 200, height: 100) }),
            behaviour: .worldSpace
        )
        ui.placement.width = 0.6
        ui.placement.height = 0.3
        ui.placement.pointsPerMeter = 333.3333
        let game = Game(overlay: ui, usesPerspectiveCamera: true, panelInput: play)
        defer { game.coordinator.shutdown() }
        try await game.start()
        for _ in 0..<4 { try await game.frame() }
        let world = try #require(game.coordinator.appWorlds?.main)
        let frame = try #require(world.getResource(SpatialUIFrame.self))
        #expect(frame.draws.count == 1)
        let center = Point(x: 64, y: 48)
        game.click(at: center, window: game.window, phase: .began)
        try await game.frame()
        game.click(at: center, window: game.window, phase: .ended)
        try await game.frame()
        #expect(presses.count == (play ? 1 : 0))
        guard overlayGPUSmokeEnabled else {
            return
        }
        let source = try #require(game.coordinator.frameSource)
        for _ in 0..<12 {
            game.coordinator.tick(0.016)
            try await Task.sleep(for: .milliseconds(20))
        }
        let image = try await source.captureFrame(after: 0).image
        let inside = pixel(of: image, x: 64, y: 48)
        let outside = pixel(of: image, x: 5, y: 5)
        #expect(inside.red > 200 && inside.green < 60 && inside.blue < 60, "panel pixel \(inside)")
        #expect(outside.red < 200 || outside.green > 60, "scene pixel \(outside)")
    }

    @Test("Premultiplied panel alpha and opaque depth", .enabled(if: overlayGPUSmokeEnabled), arguments: [false, true])
    func worldSpaceCameraDepth(play: Bool) async throws {
        let color = Color(red: 1, green: 0, blue: 0, alpha: 0.5)
        var ui = UIComponent(view: color.frame(width: 200, height: 100), behaviour: .worldSpace)
        ui.placement.width = 0.6
        ui.placement.height = 0.3
        ui.placement.pointsPerMeter = 333.3333
        let game = Game(overlay: ui, usesPerspectiveCamera: true, panelInput: play)
        defer { game.coordinator.shutdown() }
        try await game.start()
        let world = try #require(game.coordinator.appWorlds?.main)
        let source = try #require(game.coordinator.frameSource)
        func sample() async throws -> Int {
            for _ in 0..<12 {
                try await game.frame()
                try await Task.sleep(for: .milliseconds(20))
            }
            let image = try await source.captureFrame(after: 0).image
            return Int(pixel(of: image, x: 64, y: 48).red)
        }
        let visible = try await sample()
        #expect(visible > 110 && visible < 220)
        let material = PBRMaterial()
        material.baseColorFactor = [0, 0, 0, 1]
        world.spawn("Wall") {
            Transform(position: [0, 0, 0.7])
            Mesh3DComponent(
                mesh: Mesh.generateCube(size: [0.3, 0.3, 0.1], renderDevice: RenderEngine.shared.renderDevice),
                materials: [material]
            )
        }
        let covered = try await sample()
        let owner = try #require(world.getEntities().first { $0.name == "Panel" })
        // The lit wall includes the environment response. Compare to the same scene without UI.
        owner.isActive = false
        let wallOnly = try await sample()
        #expect(abs(covered - wallOnly) <= 2)
        owner.isActive = true
        ui.placement.depthTest = false
        owner.components[UIComponent.self] = ui
        let foreground = try await sample()
        #expect(foreground > wallOnly + 60 && foreground < 220)
    }

    private func pixel(of image: Image, x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let offset = (y * image.width + x) * 4
        let bytes = [UInt8](image.data)
        let isBGRA = image.format == .bgra8 || image.format == .bgra8_sRGB
        return (bytes[offset + (isBGRA ? 2 : 0)], bytes[offset + 1], bytes[offset + (isBGRA ? 0 : 2)])
    }

    private func makeButton(_ presses: Presses) -> UIComponent {
        UIComponent(
            view: Button(action: { presses.count += 1 }, label: { Color(red: 1, green: 0, blue: 0, alpha: 1).frame(width: 40, height: 40) })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading),
            behaviour: .overlay
        )
    }

    private final class Presses {
        var count = 0
    }

    /// A game hosted the way ``SceneView`` hosts it, with a 128 x 96 viewport.
    private struct Game {
        let coordinator: SceneViewCoordinator
        let window: RID

        @MainActor
        init(overlay: UIComponent, usesPerspectiveCamera: Bool = false, panelInput: Bool? = nil) {
            let window = RID()
            self.window = window
            coordinator = SceneViewCoordinator(
                useSceneCameras: usesPerspectiveCamera,
                make: { app in
                    app.addPlugin(TransformPlugin())
                    app.addPlugin(InputPlugin(actions: [.init(name: "Fire", bindings: [.mouseButton(.left)])]))
                    app.addPlugin(RenderWorldPlugin())
                    app.addPlugin(EventsPlugin())
                    app.addPlugin(CameraPlugin())
                    app.addPlugin(AssetsPlugin(filePath: #filePath))
                    app.addPlugin(VisibilityPlugin())
                    app.addPlugin(TextPlugin())
                    app.addPlugin(Core2DPlugin())
                    if usesPerspectiveCamera {
                        app.addPlugin(Model3DPlugin())
                        app.addPlugin(Core3DPlugin())
                    }
                    app.addPlugin(ViewportUIOverlayPlugin())
                    app.addPlugin(UpscalePlugin())
                    if usesPerspectiveCamera {
                        app.main.spawn("Camera", bundle: Camera3D(camera: Camera()))
                    }
                    if let panelInput {
                        app.addPlugin(ScenePanelPlugin(interactive: panelInput))
                        app.main.spawn("Panel") {
                            Transform(position: [0, 0, 1])
                            overlay
                        }
                    } else {
                        app.main.spawn("HUD") { overlay }
                    }
                },
                updateContent: { _, _ in },
                frameCaptureLabel: "overlay-test",
                joinsHostSession: false
            )
        }

        @MainActor
        func start(size: SizeInt = SizeInt(width: 128, height: 96)) async throws {
            coordinator.bootstrapIfNeeded()
            for _ in 0..<2000 where coordinator.appWorlds == nil {
                await Task.yield()
            }
            _ = try #require(coordinator.appWorlds)
            coordinator.updateSize(size, scaleFactor: 1)
            try await frame()
        }

        /// Advances the game by one frame and reports its GPU completion.
        @MainActor
        func frame() async throws {
            coordinator.tick(0.016)
            let deadline = ContinuousClock.now.advanced(by: .seconds(30))
            while coordinator.standaloneTickInFlight, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(1))
            }
            try #require(!coordinator.standaloneTickInFlight)
            if !overlayGPUSmokeEnabled, let world = coordinator.appWorlds?.main {
                for entity in world.getEntities() {
                    if case let .texture(handle)? = entity.components[Camera.self]?.renderTarget {
                        handle.asset.notifyRenderCompleted()
                    }
                }
                for _ in 0..<50 {
                    await Task.yield()
                }
            }
        }

        @MainActor
        func click(at position: Point, window: RID, phase: MouseEvent.Phase) {
            coordinator.receiveInputEvent(
                MouseEvent(window: window, button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0)
            )
        }

        /// Whether the last frame kept scene picking from any pointer of the game.
        @MainActor
        var isScenePickingBlocked: Bool {
            get throws {
                let input = try #require(coordinator.appWorlds?.main.getResource(Input.self))
                return input.pointerLocations.keys.contains { input.isScenePickingBlocked(pointer: $0) }
            }
        }

        @MainActor
        var overlayRenderItems: [UITransparentRenderItem] {
            get throws {
                let renderWorld = try #require(coordinator.appWorlds?.getSubworldBuilder(by: .renderWorld))
                let items = renderWorld.getResource(RenderItems<UITransparentRenderItem>.self)?.items
                return Array(items ?? []).filter(\.isWindowOverlay)
            }
        }
    }
}
