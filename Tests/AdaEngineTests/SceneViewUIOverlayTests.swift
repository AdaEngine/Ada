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
        init(overlay: UIComponent, usesPerspectiveCamera: Bool = false) {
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
                    app.main.spawn("HUD") { overlay }
                },
                updateContent: { _, _ in },
                frameCaptureLabel: "overlay-test",
                joinsHostSession: false
            )
        }

        @MainActor
        func start() async throws {
            coordinator.bootstrapIfNeeded()
            for _ in 0..<2000 where coordinator.appWorlds == nil {
                await Task.yield()
            }
            _ = try #require(coordinator.appWorlds)
            coordinator.updateSize(SizeInt(width: 128, height: 96), scaleFactor: 1)
            try await frame()
        }

        /// Advances the game by one frame and reports its GPU completion.
        @MainActor
        func frame() async throws {
            coordinator.tick(0.016)
            for _ in 0..<20_000 where coordinator.standaloneTickInFlight {
                await Task.yield()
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
