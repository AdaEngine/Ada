import AdaEngine
@_spi(Internal) import AdaPlatform
@_spi(Internal) import AdaRender
@_spi(Internal) import AdaUI
import Foundation
import Math

struct Options: Sendable {
    let mode: String
    let shot: Shot
    let size: SizeInt
    var windowScale: Float = 1
    var time: Double = 0
    var url: URL?

    init(_ args: [String]) throws {
        var rest = args[...]
        mode = rest.popFirst() ?? "--play"
        let usage = StormError.invalidArguments(
            "Use --fly [WxH], --play|--present|--benchmark|--profile [aerial|chase|full] [WxH], --take shot WxH file.bgra or --still seconds file.bgra [WxH]."
        )
        guard ["--fly", "--play", "--present", "--benchmark", "--still", "--take", "--profile"].contains(mode) else { throw usage }
        if mode == "--still" {
            guard let token = rest.popFirst(), let seconds = Double(token), (0..<60).contains(seconds), let name = rest.popFirst() else {
                throw usage
            }
            time = seconds
            url = URL(fileURLWithPath: name)
            shot = .full
        } else if mode != "--fly", let token = rest.first, let selected = Shot(rawValue: token) {
            shot = selected
            rest.removeFirst()
        } else {
            shot = .full
        }
        let dimensions = (rest.popFirst() ?? (mode == "--play" ? "1280x720" : "1920x1080")).split(separator: "x", omittingEmptySubsequences: false)
        guard dimensions.count == 2, let w = Int(dimensions[0]), let h = Int(dimensions[1]), (64...4096).contains(w), (64...4096).contains(h) else {
            throw usage
        }
        size = SizeInt(width: w, height: h)
        if mode == "--take" {
            guard let name = rest.popFirst() else { throw usage }
            url = URL(fileURLWithPath: name)
        }
        if mode == "--present", let token = rest.popFirst() {
            guard let scale = Float(token), (1...4).contains(scale) else { throw usage }
            windowScale = scale
        }
        if let url, url.pathExtension != "bgra" { throw usage }
        guard rest.isEmpty else { throw usage }
    }
}

package enum StormPass {
    @MainActor
    package static func run() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        unsafe RenderEngine.configurations.upscaling = .disabled
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--studio-models" {
            guard args.count == 2, !args[1].isEmpty else {
                throw StormError.invalidArguments("Use --studio-models <output directory>.")
            }
            try StudioScene.writeModels(to: URL(fileURLWithPath: args[1], isDirectory: true))
            return
        }
        if args.first == "--write-movie", let configuration = try MovieRecordingConfiguration.commandLine() {
            let film = Film(shot: .full)
            _ = try await MovieMaker().record(configuration: configuration) { app in
                film.configure(app)
            } update: { world, frame in
                if film.status.failed { try film.status.validate() }
                film.prepare(world)
                film.move(Float(Shot.full.time(Double(frame.time))))
            }
            try film.status.validate()
            return
        }
        let options = try Options(args)
        if options.mode == "--fly" || options.mode == "--play" || options.mode == "--present" {
            unsafe RenderEngine.presentationMode = .uncapped
            let status = RenderStatus()
            let meter = options.mode == "--present" ? PresentationMeter(options, status: status) : nil
            try await AppRuntime.run(StormWindow(options: options, status: status, meter: meter))
            try status.validate()
            if let meter, !meter.finished { throw StormError.unavailable("Presentation ended before all three runs completed.") }
        } else {
            let target = try await NativeTarget(options)
            try await target.run(options)
        }
    }
}

private struct StormWindow: App {
    let options: Options
    let status: RenderStatus
    let meter: PresentationMeter?

    var body: some AppScene {
        DefaultAppWindow()
            .window(
                with: UIWindow.Configuration(
                    title: options.mode == "--fly" ? "Storm Pass  |  Fly    RMB + WASD    Q/E    Shift    1/2/3/4/5    Space    R" : "Storm Pass",
                    frame: Rect(
                        x: 48, y: 48, width: Float(options.size.width) / options.windowScale, height: Float(options.size.height) / options.windowScale
                    ),
                    chrome: options.mode == "--present" ? .borderless : .standard
                )
            )
            .addPlugins(PreviewPlugin(options: options, status: status, meter: meter))
    }
}

private struct PreviewPlugin: Plugin {
    let options: Options
    let status: RenderStatus
    let meter: PresentationMeter?
    func setup(in app: AppWorlds) {
        StormPlugin(status: status).setup(in: app)
        app.getSubworldBuilder(by: .renderWorld)?.insertResource(RenderPipelining(isEnabled: true))
        if let meter, let render = app.getSubworldBuilder(by: .renderWorld) {
            render.insertResource(meter)
            render.addSystem(PresentationSystem.self, on: .postUpdate)
        }
        let film = Film(shot: options.shot, status: status, presentation: options.mode == "--present" ? options : nil)
        if options.mode == "--fly" { film.flight = Flight() }
        app.insertResource(film)
        app.addSystem(PreviewSystem.self, on: .update)
    }
}

private struct PreviewSystem: System {
    @Res<Film> private var film
    @ResMut<Input> private var input
    var queries: SystemQueries { SystemQueries(queries: [_film, _input, ExclusiveWorldAccess()]) }
    init(world _: World) {}
    @MainActor func update(context: UpdateContext) async {
        if film.status.failed {
            do {
                try film.status.validate()
            } catch {
                FileHandle.standardError.write(Data("Storm Pass: \(error)\n".utf8))
                exit(1)
            }
        }
        film.prepare(context.world)
        if film.flight != nil {
            let manager = Application.shared.windowManager
            let active = manager.activeWindow?.isActive == true
            let capture = active && input.isMouseButtonPressed(.right)
            if capture && input.getMouseMode() == .visible {
                input.setMouseMode(.captured)
            } else if !capture && input.getMouseMode() == .captured {
                input.releasePointerCapture()
            }
            film.fly(FlightControls(input, focused: active))
        } else {
            film.advance()
        }
    }
}

@MainActor
final class Film: Resource {
    private let shot: Shot
    private var camera: Entity?
    private var start: ContinuousClock.Instant?

    private let presentation: Options?

    let status: RenderStatus

    init(shot: Shot, status: RenderStatus = RenderStatus(), presentation: Options? = nil) {
        self.status = status
        self.shot = shot
        self.presentation = presentation
    }

    func configure(_ app: AppWorlds) {
        app.addPlugin(TransformPlugin())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(CameraPlugin())
            .addPlugin(VisibilityPlugin())
            .addPlugin(ScenePlugin())
            .addPlugin(Core3DPlugin())
            .addPlugin(StormPlugin(status: status))
    }

    func prepare(_ world: World, target: RenderTexture? = nil) {
        guard camera == nil else {
            return
        }
        // Windows truncates logical dimensions at creation. Reapply the fractional size
        // once, before warmup, so a 150% desktop can present exactly 2560 pixels.
        if let options = presentation, var window = Application.shared.windowManager.windows.values.first?.value.systemWindow {
            window.position = .zero
            window.size = Size(width: Float(options.size.width) / options.windowScale, height: Float(options.size.height) / options.windowScale)
        }
        let view = target.map { Camera(renderTarget: $0) } ?? Camera()
        var environment = Environment3D()
        environment.antiAliasing = .fxaa
        environment.screenSpaceReflection.isEnabled = false
        environment.ambientOcclusion.isEnabled = false
        environment.atmosphere.isEnabled = false
        environment.atmosphere.clouds.time = Float(shot.start)
        environment.postProcess.bloom.isEnabled = false
        environment.postProcess.vignette.intensity = 0.18
        camera = world.spawn(
            "Storm Pass camera",
            bundle: Camera3D(
                camera: view,
                perspectiveProjection: PerspectiveProjection(near: 0.15, far: 24000, fieldOfView: .degrees(41)),
                environment: environment
            )
        )
    }

    var flight: Flight?

    func fly(_ controls: FlightControls) {
        let now = ContinuousClock.now
        let elapsed = (start ?? now).duration(to: now).secondsValue
        start = now
        guard let snapshot = flight?.update(controls, seconds: Float(elapsed)) else {
            return
        }
        status.publish(snapshot)
        move(snapshot.eye.w)
    }

    func advance() {
        let now = ContinuousClock.now
        let zero = start ?? now
        start = zero
        move(Float(shot.time(zero.duration(to: now).secondsValue)))
    }

    func move(_ time: Float) {
        guard var env = camera?.components[Environment3D.self] else {
            return
        }
        env.atmosphere.clouds.time = time
        camera?.components[Environment3D.self] = env
    }
}
