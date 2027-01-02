@_spi(AdaEngine) @testable import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@MainActor @Suite(.serialized)
struct EditorFoldableTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Foldable tests")))
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    @Test func geometryAndFit() throws {
        let compact = DisplayLayout.foldable(expanded: false)
        let expanded = DisplayLayout.foldable(expanded: true)
        #expect(compact.size == Size(width: 400, height: 640))
        #expect(compact.secondary == nil && compact.hinge == nil)
        #expect(expanded.secondary == Rect(x: 420, y: 0, width: 400, height: 640))
        #expect(expanded.hinge == Rect(x: 400, y: 0, width: 20, height: 640))
        #expect(expanded.fitScale(in: Size(width: 410, height: 320)) == 0.5)
        #expect(DisplayLayout.standard(size: Size(width: 820, height: 640)).isExpanded == false)
        #expect(try JSONDecoder().decode(DisplayLayout.self, from: JSONEncoder().encode(expanded)) == expanded)
    }

    @Test func retiredPreviewSettingsDoNotPreventOpeningProjects() throws {
        let legacy = Data(#"{"displayPreview":{"mode":"foldable","expanded":true},"startupScene":"Assets/Scenes/Main.ascn"}"#.utf8)
        let settings = try JSONDecoder().decode(AdaProjectEditor.self, from: legacy)
        #expect(settings.startupScene == "Assets/Scenes/Main.ascn")
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        #expect(encoded["displayPreview"] == nil)
    }

    @Test func realDemoBindingsMoveGateAndPreserveWorld() async throws {
        let root = demoRoot
        let project = try ProjectSystem.loadProject(at: root)
        let catalog = try EditorScriptableObjectCatalogLoader.load(project: project, at: root)
        let world = World(name: "Unfold demo")
        var app = AppWorlds(main: world)
        InputPlugin().setup(in: app)
        ScriptableObjectPlugin().setup(in: app)
        app.addSystem(FoldableTestTime.self)
        world.insertResource(DeltaTime(deltaTime: 0.05))
        world.insertResource(DisplayLayout.foldable(expanded: false))
        try catalog.playRuntime.install(in: &app)
        let source = try String(contentsOf: root.appendingPathComponent("Assets/Scenes/Main.ascn"), encoding: .utf8)
        let loaded = EditorSceneFileLoader.load(content: source, into: world, resourceRootURL: root.appendingPathComponent("Assets"))
        #expect(loaded.warnings.isEmpty, "\(loaded.warnings)")
        let gateID = try #require(loaded.entitiesByEditorID["gate"])
        let droneID = try #require(loaded.entitiesByEditorID["drone"])
        let gate = try #require(world.getEntities().first { $0.id == gateID })
        let panel = try #require(gate.components[CompanionPanel.self])
        for _ in 0..<80 { await world.runScheduler(.update) }
        let originalID = world.id
        let stopped = try #require(world.get(Transform.self, from: droneID)).position.y
        #expect(stopped >= -49 && stopped <= -44)
        let view = try #require(try panel.ui.resolveView(runtime: world.getResource(UIComponentRuntimeResource.self)?.runtime) as? UIContainerView<AnyView>)
        view.frame = Rect(x: 0, y: 0, width: 400, height: 640)
        view.layoutSubviews()
        world.insertResource(DisplayLayout.foldable(expanded: true))
        await world.runScheduler(.update)
        #expect(panel.ui.scriptBindingContext?.value("posture") == .string("EXPANDED / CONNECTED"))
        _ = try view.uiTapNode(matching: .accessibilityIdentifier("Unfold.Map.Gate"))
        // A UI callback queues a write, it does not mutate the scene while rendering.
        #expect(world.get(Transform.self, from: gateID)?.position.x == 0)
        for _ in 0..<80 { await world.runScheduler(.update) }
        #expect((world.get(Transform.self, from: gateID)?.position.x ?? 0) > 180)
        #expect((world.get(Transform.self, from: droneID)?.position.y ?? -220) > 100)
        for expanded in [false, true, false, true] {
            world.insertResource(DisplayLayout.foldable(expanded: expanded))
            await world.runScheduler(.update)
            #expect(panel.ui.scriptBindingContext?.value("gateOpen") == .bool(true))
            #expect(world.id == originalID)
        }
        // Enough bridge allocations to cross VM garbage-collection thresholds.
        for _ in 0..<2500 { await world.runScheduler(.update) }
        #expect(panel.ui.scriptBindingContext?.value("gateOpen") == .bool(true))
        #expect(panel.ui.scriptBindingContext?.diagnostics.isEmpty == true)
    }

    @Test func missingCompanionSourceIsReported() throws {
        var scene = EditorSceneModel.default(projectName: "Missing panel")
        let entityID = scene.addEntity(name: "Panel", parentID: nil).id
        let type = EditorBuiltInComponentType.companionPanel
        scene.addComponent(typeName: type, to: entityID)
        scene.updateField(typeName: type, field: .init(key: "path", label: "UI", kind: .string), value: "@res://Missing.ui", in: entityID)
        let world = World()
        let assets = demoRoot.appendingPathComponent("Assets")
        world.insertResource(UIComponentRuntimeResource(UIComponentRuntime(resourceRoot: assets)))
        let result = EditorSceneFileLoader.load(content: try scene.encodedYAML(), into: world, resourceRootURL: assets)
        #expect(result.warnings.contains { $0.contains(type) })
        #expect(world.getEntities().allSatisfy { $0.components[CompanionPanel.self] == nil })
    }

    @Test(arguments: [false, true])
    func adaptiveContainerKeepsOneRuntimeAcrossLayoutChanges(useSceneCameras: Bool) async throws {
        let session = AdaptiveSceneSession()
        var creations = 0
        var updates = 0
        var worldID: World.ID?
        weak var application: AppWorlds?
        let make: @MainActor (inout AppWorlds) -> Void = { app in
            creations += 1
            application = app
            worldID = app.main.id
            app.addPlugin(TransformPlugin())
            app.addPlugin(RenderWorldPlugin())
            app.addPlugin(CameraPlugin())
            app.addPlugin(Core2DPlugin())
            if useSceneCameras {
                var camera = Camera()
                camera.projection = .orthographic(OrthographicProjection(scale: 3))
                app.main.spawn("AuthoredCamera") { camera; Transform() }
            }
        }
        let update: @MainActor (World, Float) -> Void = { world, _ in
            #expect(world.id == worldID)
            #expect((world.getEntityByName("SceneView_Camera") == nil) == useSceneCameras)
            if useSceneCameras {
                let camera = world.getEntityByName("AuthoredCamera")?.components[Camera.self]
                if case let .orthographic(projection)? = camera?.projection {
                    #expect(projection.scale == 3)
                } else {
                    Issue.record("The adaptive viewport replaced its authored camera projection.")
                }
            }
            updates += 1
        }
        let surface = session.configure(layout: .foldable(expanded: false), useSceneCameras: useSceneCameras, make: make, updateContent: update)
        surface.frame = Rect(x: 0, y: 0, width: 400, height: 640)
        surface.layoutSubviews()
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(10))
            surface.update(0.016)
            surface.layoutSubviews()
        }
        #expect(creations == 1)
        #expect(updates > 0)
        let runtime = try #require(application)
        for expanded in [true, false, true, false] {
            let layout = DisplayLayout.foldable(expanded: expanded)
            #expect(session.configure(layout: layout, useSceneCameras: useSceneCameras, make: make, updateContent: update) === surface)
            surface.frame = Rect(origin: .zero, size: layout.size)
            try await Task.sleep(for: .milliseconds(10))
            surface.layoutSubviews()
            // The content callback runs before the frame finishes. Measure a
            // new request only once the previous update has released the world.
            let before = try await runtime.withWorldAccess { updates }
            surface.update(0.016)
            for _ in 0..<1000 where updates == before { await Task.yield() }
            #expect(updates == before + 1)
            #expect(creations == 1)
            try await runtime.withWorldAccess {
                #expect(runtime.main.getResource(DisplayLayout.self) == layout)
                #expect(updates == before + 1)
            }
        }
    }

    @Test func fittedSurfaceRoutesClicksAndExcludesHinge() throws {
        var primaryTaps = 0
        var secondaryTaps = 0
        let content = UIContainerView(
            rootView: HStack(spacing: 0) {
                Button(action: { primaryTaps += 1 }) {
                    Text("Primary").frame(width: 400, height: 640)
                }
                .accessibilityIdentifier("Foldable.Primary")
                Color.black.frame(width: 20, height: 640).allowsHitTesting(false)
                Button(action: { secondaryTaps += 1 }) {
                    Text("Map").frame(width: 400, height: 640)
                }
                .accessibilityIdentifier("Foldable.Map")
            }
        )
        let windowManager = EditorPreviewTestWindowManager()
        let windowFrame = Rect(x: 0, y: 0, width: 1000, height: 800)
        let viewport = UIWindow(frame: windowFrame, configuration: .init(frame: windowFrame), windowManager: windowManager)
        defer { withExtendedLifetime(windowManager) {} }
        let host = AdaptiveSurfaceHost()
        host.frame = viewport.bounds
        viewport.addSubview(host)
        let zoom: Float = 0.5
        let logicalSize = Size(width: 820, height: 640)
        host.configure(previewView: content, zoom: zoom, isInteractive: true, contentSize: logicalSize)
        viewport.layoutSubviews()
        let offset = Point((host.bounds.width - logicalSize.width * zoom) / 2, (host.bounds.height - logicalSize.height * zoom) / 2)
        func fittedCenter(_ id: String) throws -> Point {
            let frame = try content.uiNode(matching: .accessibilityIdentifier(id)).absoluteFrame
            return offset + Point(frame.midX * zoom, frame.midY * zoom)
        }
        let hinge = offset + Point(410 * zoom, 320 * zoom)
        let points = try [fittedCenter("Foldable.Primary"), hinge, fittedCenter("Foldable.Map")]
        for point in points {
            host.onMouseEvent(MouseEvent(window: viewport.id, button: .left, mousePosition: point, phase: .began, modifierKeys: [], time: 0))
            host.onMouseEvent(MouseEvent(window: viewport.id, button: .left, mousePosition: point, phase: .ended, modifierKeys: [], time: 0))
        }
        #expect(primaryTaps == 1)
        #expect(secondaryTaps == 1)
        #expect(host.previewPoint(from: Point(610, 400)) == Point(630, 320))
    }

    private var demoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Editor/Tests/AdaEditorTests/Fixtures/UnfoldTheWorld")
    }
}

@PlainSystem(dependencies: [.before(ScriptComponentUpdateSystem.self)])
struct FoldableTestTime {
    @ResMut<DeltaTime> private var time
    init(world _: World) {}
    @MainActor func update(context _: UpdateContext) {
        time = DeltaTime(deltaTime: 0.05)
    }
}

@MainActor
final class EditorPreviewTestWindowManager: UIWindowManager {
    override func resizeWindow(_: UIWindow, size _: Size) {}
    override func getScreen(for _: UIWindow) -> Screen? { nil }
}
