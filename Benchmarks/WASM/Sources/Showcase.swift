import AdaEngine
#if os(WASI)
import JavaScriptKit
#endif

@main
struct WASMShowcase: App {
    var body: some AppScene {
        DefaultAppWindow()
            .windowTitle("AdaEngine · Frame lab")
            .addPlugins(ShowcasePlugin())
    }
}

private struct ShowcasePlugin: Plugin {
    @MainActor
    func setup(in app: AppWorlds) {
        let session = DemoSession()
        if !session.foundry {
            var view = Camera()
            view.backgroundColor = Color(0.003, 0.006, 0.018, 1)
            session.camera = app.main.spawn("Current", bundle: Camera2D(camera: view))
            app.getSubworldBuilder(by: .renderWorld)?.addSystem(ExtractFireflies.self, on: .extract)
        }
        if let cap = session.cap {
            app.insertResource(ApplicationFramePacing(maximumFramesPerSecond: cap))
        }
        app.insertResource(DemoFrame())
        app.insertResource(session)
        app.addSystem(AnimateShowcase.self, on: .update)
    }
}

struct DemoFrame: Resource {
    var time: Float = 0
    var wave: Float = 10
    var cursor = Vector2.zero
    var size = Vector2(1280, 720)
    var stress = false
}

@MainActor
private final class DemoSession: Resource {
    var camera: Entity?
    var foundry = false
    var cap: Int?
    let ring = Foundry()
    #if os(WASI)
    let controls = JSObject.global.__adaDemo.object
    #endif

    init() {
        #if os(WASI)
        foundry = controls?.scene.string == "foundry"
        if let limit = controls?.cap.number, limit == 30 || limit == 60 { cap = Int(limit) }
        #endif
    }

    func read() -> DemoFrame {
        var frame = DemoFrame()
        if let size = camera?.components[Camera.self]?.logicalViewport.rect.size, size.width > 0, size.height > 0 {
            frame.size = size.asVector2
        }
        #if os(WASI)
        if let controls {
            let time = controls.clock?().number ?? 0
            frame.time = Float(time)
            frame.stress = controls.stress.boolean == true
            if controls.auto.boolean == true {
                frame.cursor = [0.55 * Math.sin(frame.time * 0.64), 0.42 * Math.sin(frame.time * 0.89)]
                frame.wave = frame.time.truncatingRemainder(dividingBy: 4)
            } else {
                frame.cursor = [Float(controls.x.number ?? 0), Float(controls.y.number ?? 0)]
                frame.wave = Float(time - (controls.pulse.number ?? -10))
            }
        }
        #endif
        return frame
    }
}

private struct AnimateShowcase: System {
    @Res<DemoSession> private var session
    @ResMut<DemoFrame> private var frame

    var queries: SystemQueries { SystemQueries(queries: [_session, _frame, ExclusiveWorldAccess()]) }
    init(world _: World) {}

    @MainActor
    func update(context: UpdateContext) {
        frame = session.read()
        if session.foundry {
            session.ring.update(world: context.world, frame: frame)
        }
    }
}

#if os(WASI)
@MainActor
func recordWorkload(count: Int, time: Float) {
    _ = JSObject.global.__adaDemo.record(count, Double(time))
}
#endif
