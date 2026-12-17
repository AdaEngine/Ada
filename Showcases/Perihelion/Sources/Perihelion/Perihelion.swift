import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Math

@main
struct Perihelion {
    @MainActor
    static func main() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.isEmpty || arguments == ["--play"] {
            try await AppRuntime.run(PerihelionWindow())
            return
        }
        if arguments.count == 2, arguments[0] == "--raw-take" {
            try await rawTake(output: URL(fileURLWithPath: arguments[1]))
            return
        }
        if arguments.first == "--benchmark" && arguments.count <= 2 {
            let clouds = try CloudPreset(argument: arguments.dropFirst().first)
            try await benchmark(clouds: clouds)
            return
        }
        if arguments.first == "--profile" && arguments.count <= 2 {
            try await profile(clouds: CloudPreset(argument: arguments.dropFirst().first))
            return
        }
        if arguments.first == "--still", (2...3).contains(arguments.count) {
            let clouds = try CloudPreset(argument: arguments.dropFirst(2).first)
            try await still(output: URL(fileURLWithPath: arguments[1]), clouds: clouds)
            return
        }
        let configuration =
            try MovieRecordingConfiguration.commandLine()
            ?? MovieRecordingConfiguration(
                outputURL: URL(fileURLWithPath: "Perihelion/overlook.png"),
                width: 1920,
                height: 1080,
                frameCount: 1,
                warmupFrameCount: 4,
                includesAudio: false
            )
        let scene = Overlook()
        let take = try await MovieMaker().record(configuration: configuration) { app in
            scene.configure(app)
        } update: { world, frame in
            try scene.populate(world)
            scene.move(time: Float(frame.time))
        } progress: { count in
            if count.isMultiple(of: configuration.framesPerSecond) { print("Saved \(count) frames") }
        }
        print("\(take.frameCount) AdaEngine SAGA frames saved to \(configuration.outputURL.deletingLastPathComponent().path)")
    }

    @MainActor
    private static func benchmark(clouds: CloudPreset) async throws {
        let target = try await makeOffscreenTarget(clouds: clouds)
        let frames = 120
        let mode = target.app.getSubworldBuilder(by: .renderWorld)?.isUpdatePipelined == true ? "pipelined" : "serial"
        print("Render world: \(mode)")
        for index in 0..<90 {
            target.scene.move(time: Float(index) / 60)
            try await target.app.update()
        }
        try await target.app.waitForPipelinedUpdates()
        guard let warm = try await target.device.readImage(from: target.texture), warm.width == 1920, warm.height == 1080,
            warm.getPixel(x: 960, y: 170) != warm.getPixel(x: 960, y: 850)
        else {
            throw SceneError.missingRenderedFrame
        }
        for round in 0..<3 {
            var motion = Duration.zero
            var updates = Duration.zero
            let start = ContinuousClock.now
            for index in 0..<frames {
                let frameStart = ContinuousClock.now
                target.scene.move(time: Float(round * frames + index) / 60)
                let updateStart = ContinuousClock.now
                try await target.app.update()
                motion += frameStart.duration(to: updateStart)
                updates += updateStart.duration(to: .now)
            }
            let drainStart = ContinuousClock.now
            try await target.app.waitForPipelinedUpdates()
            let syncStart = ContinuousClock.now
            guard let frame = try await target.device.readImage(from: target.texture), frame.width == 1920, frame.height == 1080 else {
                throw SceneError.missingRenderedFrame
            }
            let end = ContinuousClock.now
            let total = milliseconds(start.duration(to: end))
            let stats = String(format: "%.2f ms/frame, %.1f frames/s", total / Double(frames), Double(frames) * 1000 / total)
            print("1920x1080 SAGA offscreen, clouds=\(clouds.rawValue), round \(round + 1), \(frames) frames + final readback, \(stats)")
            print(
                String(
                    format:
                        "  moving scene %.3f ms/frame; app.update %.3f ms/frame; final render-world join %.2f ms; GPU queue drain + image readback %.2f ms",
                    milliseconds(motion) / Double(frames),
                    milliseconds(updates) / Double(frames),
                    milliseconds(drainStart.duration(to: syncStart)),
                    milliseconds(syncStart.duration(to: end))
                )
            )
        }
        let idleReadStart = ContinuousClock.now
        guard try await target.device.readImage(from: target.texture) != nil else {
            throw SceneError.missingRenderedFrame
        }
        print(
            String(
                format: "Readback control with no new frames submitted: %.2f ms",
                milliseconds(idleReadStart.duration(to: .now))
            )
        )
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let elapsed = duration.components
        return Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    }

    @MainActor
    private static func profile(clouds: CloudPreset) async throws {
        let target = try await makeOffscreenTarget(clouds: clouds)
        guard let renderWorld = target.app.getSubworldBuilder(by: .renderWorld)?.main else {
            throw SceneError.missingRenderedFrame
        }
        let metrics = Render3DPerformanceMetrics(warmupSamples: 90)
        renderWorld.insertResource(metrics)
        for index in 0..<210 {
            target.scene.move(time: Float(index) / 60)
            try await target.app.update()
        }
        try await target.app.waitForPipelinedUpdates()
        guard try await target.device.readImage(from: target.texture) != nil else {
            throw SceneError.missingRenderedFrame
        }
        print("GPU pass timings, clouds=\(clouds.rawValue)")
        print(metrics.report())
    }

    @MainActor
    private static func still(output: URL, clouds: CloudPreset) async throws {
        let target = try await makeOffscreenTarget(clouds: clouds)
        for index in -12...180 {
            target.scene.move(time: Float(index) / 60)
            try await target.app.update()
        }
        try await target.app.waitForPipelinedUpdates()
        guard let image = try await target.device.readImage(from: target.texture), image.format == .bgra8, image.width == 1920,
            image.height == 1080
        else {
            throw SceneError.missingRenderedFrame
        }
        try image.data.write(to: output, options: .withoutOverwriting)
    }

    @MainActor
    private static func rawTake(output: URL) async throws {
        guard output.pathExtension == "bgra" else {
            throw SceneError.invalidRawDestination
        }
        let files = FileManager.default
        try files.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = output.appendingPathExtension("partial")
        if files.fileExists(atPath: output.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        try Data().write(to: partial, options: .withoutOverwriting)
        let file = try FileHandle(forWritingTo: partial)
        defer { try? file.close() }
        let target = try await makeOffscreenTarget()
        let framesPerSecond = 60
        try await SimulationClock.$fixedDeltaTime.withValue(1 / Float(framesPerSecond)) {
            for index in -12..<(6 * framesPerSecond) {
                target.scene.move(time: Float(index) / Float(framesPerSecond))
                try await target.app.update()
                guard index >= 0 else { continue }
                try await target.app.waitForPipelinedUpdates()
                guard let image = try await target.device.readImage(from: target.texture), image.format == .bgra8,
                    image.width == 1920, image.height == 1080, image.data.count == 1920 * 1080 * 4
                else {
                    throw SceneError.missingRenderedFrame
                }
                try file.write(contentsOf: image.data)
                if (index + 1).isMultiple(of: framesPerSecond) {
                    print("Saved \(index + 1) raw frames")
                }
            }
        }
        try file.close()
        try files.moveItem(at: partial, to: output)
        print("Saved 360 SAGA frames as BGRA 1920x1080 at 60 fps to \(output.path)")
    }

    @MainActor
    private static func makeOffscreenTarget(clouds: CloudPreset = .scene) async throws -> OffscreenTarget {
        let scene = Overlook(clouds: clouds)
        let world = World(name: "Perihelion benchmark")
        let app = AppWorlds(main: world)
        let scheduler = SchedulerName(rawValue: "PerihelionFrame")
        world.addSchedulers(scheduler, .startup, .preUpdate, .update, .postUpdate)
        app.updateScheduler = scheduler
        app.addSystem(DefaultSchedulerRunner.self, on: scheduler)
        app.insertResource(DefaultSchedulerOrder(order: [.preUpdate, .update, .postUpdate]))
        app.insertResource(OffscreenRenderWorld())
            .insertResource(PrimaryWindowId(windowId: RID()))

            .addPlugin(EventsPlugin())
        scene.configure(app)
        try await app.build()
        enableOverlookPipelining(in: app)
        let texture = RenderTexture(size: SizeInt(width: 1920, height: 1080), scaleFactor: 1, format: .bgra8)
        try scene.populate(world, target: texture)
        let device = unsafe RenderEngine.shared.renderDevice
        return OffscreenTarget(app: app, scene: scene, texture: texture, device: device)
    }
}

private struct PerihelionWindow: App {
    var body: some AppScene {
        DefaultAppWindow()
            .window(
                with: UIWindow.Configuration(
                    title: "Perihelion",
                    frame: Rect(x: 80, y: 80, width: 1280, height: 720)
                )
            )
            .addPlugins(OverlookPreviewPlugin())
    }
}

private struct OverlookPreviewPlugin: Plugin {
    func setup(in app: AppWorlds) {
        AlpineCloudsPlugin().setup(in: app)
        enableOverlookPipelining(in: app)
        app.insertResource(Overlook())
        app.addSystem(PerihelionPreviewFrameSystem.self, on: .update)
    }
}

@MainActor
private func enableOverlookPipelining(in app: borrowing AppWorlds) {
    // All dynamic state sent to the render world is extracted by value.
    app.getSubworldBuilder(by: .renderWorld)?.insertResource(RenderPipelining(isEnabled: true))
}

private struct PerihelionPreviewFrameSystem: System {
    @Res<Overlook> private var scene
    var queries: SystemQueries { SystemQueries(queries: [_scene, ExclusiveWorldAccess()]) }

    init(world _: World) {}

    @MainActor
    func update(context: UpdateContext) {
        scene.advancePreview(in: context.world)
    }
}

private struct OffscreenTarget {
    let app: AppWorlds
    let scene: Overlook
    let texture: RenderTexture
    let device: any RenderDevice
}

private enum CloudPreset: String {
    case scene, high, medium, off

    init(argument: String?) throws {
        guard let argument else {
            self = .scene
            return
        }
        guard let preset = Self(rawValue: argument) else {
            throw SceneError.invalidCloudPreset(argument)
        }
        self = preset
    }
}

private enum SceneError: Error {
    case invalidCloudPreset(String)
    case invalidRawDestination
    case missingRenderedFrame
    case unexpectedRenderer
}

@MainActor
private final class Overlook: Resource {
    private let clouds: CloudPreset
    private var camera: Entity?
    private var ribbon: [Entity] = []
    private var previewStart: ContinuousClock.Instant?
    private var previewFailed = false
    private let explorerX: Float = 1.47
    private let explorerZ: Float = 0.1

    init(clouds: CloudPreset = .scene) {
        self.clouds = clouds
    }

    func configure(_ app: AppWorlds) {
        app.addPlugin(TransformPlugin())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(CameraPlugin())
            .addPlugin(VisibilityPlugin())
            .addPlugin(ScenePlugin())
            .addPlugin(Core3DPlugin())
        if clouds == .scene {
            app.addPlugin(AlpineCloudsPlugin())
        }
    }

    func populate(_ world: World, target: RenderTexture? = nil) throws {
        guard camera == nil else {
            return
        }
        guard let renderer = unsafe RenderEngine.shared, renderer.type == .saga else { throw SceneError.unexpectedRenderer }
        let device = renderer.renderDevice
        var view = target.map { Camera(renderTarget: $0) } ?? Camera()
        view.backgroundColor = Color(red: 0.21, green: 0.26, blue: 0.34)
        var environment = Environment3D()
        environment.antiAliasing = .fxaa
        environment.screenSpaceReflection.isEnabled = false
        environment.ambientOcclusion.isEnabled = false
        environment.shadowCascadeCount = 1
        environment.postProcess.exposureEV = 0.22
        environment.postProcess.bloom = .init(isEnabled: true, intensity: 0.24, threshold: 1.10)
        environment.postProcess.colorGrading = ColorGrading3D(
            saturation: 1.05,
            lutIntensity: 0.82,
            correctionMode: .curves,
            curves: ColorCurves3D(
                red: .init(points: [.init(0, 0), .init(0.20, 0.22), .init(0.53, 0.61), .init(0.84, 0.90), .init(1, 1)]),
                green: .init(points: [.init(0, 0), .init(0.48, 0.49), .init(0.78, 0.81), .init(1, 1)]),
                blue: .init(points: [.init(0, 0), .init(0.28, 0.27), .init(0.56, 0.51), .init(0.86, 0.80), .init(1, 0.99)])
            )
        )
        environment.postProcess.vignette.intensity = 0.14
        environment.atmosphere = Atmosphere3D(
            isEnabled: true,
            intensity: 1.24,
            rayleighScale: 0.94,
            mieScale: 2.35,
            mieAnisotropy: 0.86,
            sunDiscScale: 1.8,
            sunDiscIntensity: 0.81,
            aerialPerspectiveScale: 0.88,
            aerialPerspectiveMaxDistance: 21_000,
            quality: .medium,
            clouds: VolumetricClouds3D(
                isEnabled: false,
                coverage: 0.9,
                density: 2.45,
                cloudType: 0.68,
                baseAltitudeMeters: 2340,
                thicknessMeters: 940,
                windDirection: [0.91, 0.41],
                windSpeed: 23,
                detailScale: 2.1,
                lightingScale: 1.26,
                ambientScale: 1.91,
                time: 23,
                seed: 39,
                quality: .high
            )
        )
        switch clouds {
        case .scene: break
        case .high, .medium:
            environment.atmosphere.clouds.isEnabled = true
            environment.atmosphere.clouds.quality = clouds == .high ? .high : .medium
        case .off: environment.atmosphere.clouds.isEnabled = false
        }
        environment.fog = Fog3D(
            isEnabled: true,
            color: Color(red: 0.49, green: 0.55, blue: 0.65),
            density: 0.000026,
            heightFalloff: 0.00115,
            baseHeight: 3_260,
            startDistance: 170,
            maximumOpacity: 0.36,
            sunInscattering: 0.080,
            sunExponent: 20
        )
        camera = world.spawn(
            "Overlook camera",
            bundle: Camera3D(
                camera: view,
                perspectiveProjection: PerspectiveProjection(near: 0.19, far: 43_000, fieldOfView: .degrees(41.5)),
                environment: environment
            )
        )
        world.spawn("Dawn sunlight") {
            DirectionalLightComponent(radiance: [1, 0.65, 0.35], intensity: 4.35, castShadows: true, shadowDistance: 37)
            Transform(rotation: orientation(yaw: Float.pi - 0.13, pitch: 0.047))
        }
        world.spawn("Cold bounce off the snow") {
            DirectionalLightComponent(radiance: [0.57, 0.70, 0.94], intensity: 1.24, castShadows: false)
            Transform(rotation: orientation(yaw: 0.26, pitch: 0.58))
        }
        world.spawn("Sky fill on the overlook") {
            PointLightComponent(radiance: [0.58, 0.73, 1], intensity: 34, castShadows: false, range: 19)
            Transform(position: [-3.6, 3304.8, -3.1])
        }
        let mountains = world.spawn("Glaciated basin") { Transform() }
        let rock = PBRMaterial()
        rock.metallicFactor = 0
        rock.roughnessFactor = 0.91
        rock.specularFactor = 0.35
        let stoneDetail = rockDetailTexture()
        rock.baseColorTexture = stoneDetail

        for (name, geometry) in mountainRanges() {
            let mesh = Mesh.generate(from: [geometry.descriptor(named: name, above: 2_690, rockScale: 310)], renderDevice: device)
            mountains.addChild(
                world.spawn(name) {
                    Mesh3DComponent(mesh: mesh, materials: [rock], castShadows: false, receiveShadows: false)
                    Transform()
                }
            )
        }
        let skyVeils = world.spawn("Wind-sheared cirrus") { Transform() }
        let cirrusMaterial = PBRMaterial()
        cirrusMaterial.metallicFactor = 0
        cirrusMaterial.roughnessFactor = 1
        cirrusMaterial.doubleSided = true
        cirrusMaterial.alphaMode = .blend
        cirrusMaterial.specularFactor = 0
        cirrusMaterial.emissiveStrength = 0.095
        cirrusMaterial.emissiveFactor = [0.86, 0.56, 0.41]
        let highClouds = [
            cirrus(center: [-2580, 4960, 4500], width: 3790, height: 780, seed: 39),
            cirrus(center: [-620, 4980, 6850], width: 3840, height: 530, seed: 42),
            cirrus(center: [3800, 6440, 9900], width: 2400, height: 340, seed: 51),
        ]
        for (index, cloud) in highClouds.enumerated() {
            let name = "Cirrus bank \(index + 1)"
            let layer = Mesh.generate(from: [cloud.descriptor(named: name)], renderDevice: device)
            skyVeils.addChild(
                world.spawn(name) {
                    Mesh3DComponent(mesh: layer, materials: [cirrusMaterial], castShadows: false, receiveShadows: false)
                    Transform()
                }
            )
        }
        let cliffMaterial = PBRMaterial()
        cliffMaterial.metallicFactor = 0
        cliffMaterial.roughnessFactor = 0.94
        cliffMaterial.specularFactor = 0.27
        cliffMaterial.baseColorTexture = stoneDetail
        cliffMaterial.emissiveFactor = [0.20, 0.27, 0.37]
        cliffMaterial.emissiveStrength = 0.075
        let cliff = Mesh.generate(
            from: [overlook().descriptor(named: "Fractured rock and snow", rockScale: 3.8)],
            renderDevice: device
        )
        world.spawn("Fractured rock and snow") {
            Mesh3DComponent(mesh: cliff, materials: [cliffMaterial], castShadows: true, receiveShadows: true)
            Transform()
        }
        let orbital = world.spawn("Perihelion orbital relic") { Transform() }
        let ring = orbitalRing()
        let alloy = PBRMaterial()
        alloy.metallicFactor = 0.40
        alloy.roughnessFactor = 0.49
        alloy.doubleSided = true
        let emissive = PBRMaterial()
        emissive.metallicFactor = 0
        emissive.emissiveFactor = [1, 0.25, 0.018]
        emissive.emissiveStrength = 2.8
        for (name, geometry, material) in [("Ribs and armored bays", ring.structure, alloy), ("Amber marker lights", ring.lights, emissive)] {
            let mesh = Mesh.generate(from: [geometry.descriptor(named: name, above: 2_600)], renderDevice: device)
            orbital.addChild(
                world.spawn(name) {
                    Mesh3DComponent(mesh: mesh, materials: [material], castShadows: false, receiveShadows: false)
                    Transform()
                }
            )
        }
        let expedition = world.spawn("Explorer") {
            Transform(position: [explorerX, cliffHeight(explorerX, explorerZ), explorerZ])
        }
        let suit = Mesh.generate(from: [explorer().descriptor(named: "Insulated suit and expedition pack")], renderDevice: device)
        expedition.addChild(
            world.spawn("Insulated suit and expedition pack") {
                Mesh3DComponent(mesh: suit, materials: [rock])
                Transform()
            }
        )
        let displayMaterial = PBRMaterial()
        displayMaterial.metallicFactor = 0
        displayMaterial.roughnessFactor = 0.36
        displayMaterial.baseColorFactor = [0.20, 0.062, 0.009, 1]
        displayMaterial.emissiveFactor = [1, 0.39, 0.062]
        displayMaterial.emissiveStrength = 5.2
        let display = Mesh.generate(from: [backpackDisplay().descriptor(named: "Backpack status LEDs")], renderDevice: device)
        expedition.addChild(
            world.spawn("Backpack status LEDs") {
                Mesh3DComponent(mesh: display, materials: [displayMaterial], castShadows: false, receiveShadows: false)
                Transform()
            }
        )
        let fabric = PBRMaterial()
        fabric.metallicFactor = 0
        fabric.roughnessFactor = 0.94
        fabric.doubleSided = true
        let strip = Mesh.generate(from: [ribbonSegment().descriptor(named: "Ribbon link")], renderDevice: device)
        for index in 0..<12 {
            let link = world.spawn("Wind ribbon \(index)") {
                Mesh3DComponent(mesh: strip, materials: [fabric], castShadows: false, receiveShadows: true)
                Transform()
            }
            expedition.addChild(link)
            ribbon.append(link)
        }
    }

    func advancePreview(in world: World) {
        guard !previewFailed else {
            return
        }
        do {
            try populate(world)
            let now = ContinuousClock.now
            let start = previewStart ?? now
            previewStart = start
            let elapsed = start.duration(to: now).components
            let time = Float(elapsed.seconds) + Float(elapsed.attoseconds) / 1e18
            let loop = time.truncatingRemainder(dividingBy: 12)
            move(time: time, cameraTime: min(loop, 12 - loop))
        } catch {
            previewFailed = true
            print("Perihelion preview: \(error)")
        }
    }

    func move(time: Float, cameraTime: Float? = nil) {
        let t = smooth(max(0, cameraTime ?? time) / 6)
        let x = Math.lerpf(-1.06, -0.30, t)
        let y = Math.lerpf(3301.29, 3301.31, t)
        let z = Math.lerpf(-6.14, -5.37, t)
        let pose = orientation(yaw: Math.lerpf(0.045, 0.055, t), pitch: -Math.lerpf(0.022, 0.033, t))
        camera?.components[Transform.self] = Transform(rotation: pose, position: [x, y, z])
        if var environment = camera?.components[Environment3D.self] {
            environment.atmosphere.clouds.time = 23 + time
            camera?.components[Environment3D.self] = environment
        }
        func tail(_ u: Float) -> Vector3 {
            let phase = u * 11.6 - time * 8.3
            return Vector3(0.23 + u * 0.87, 0.96 - u * 0.28 + Math.sin(phase) * u * 0.105, -0.09 - u * 0.38 + Math.cos(phase) * u * 0.075)
        }
        for (index, link) in ribbon.enumerated() {
            let a = tail(Float(index) / Float(ribbon.count))
            let b = tail(Float(index + 1) / Float(ribbon.count))
            let direction = (b - a).normalized
            let yaw = Math.atan2(direction.x, direction.z)
            let pitch = -asin(direction.y)
            let rotation = orientation(yaw: yaw, pitch: pitch, roll: time * 2.4 - Float(index) * 0.28)
            link.components[Transform.self] = Transform(rotation: rotation, scale: [1, 1, (b - a).length], position: a)
        }
    }
}

private func orientation(yaw: Float, pitch: Float, roll: Float = 0) -> Quat {
    // Compose world yaw, local pitch and a twist around local forward (+Z).
    let x = Math.cos(yaw * 0.5) * Math.sin(pitch * 0.5)
    let y = Math.sin(yaw * 0.5) * Math.cos(pitch * 0.5)
    let z = -Math.sin(yaw * 0.5) * Math.sin(pitch * 0.5)
    let w = Math.cos(yaw * 0.5) * Math.cos(pitch * 0.5)
    let sr = Math.sin(roll * 0.5)
    let cr = Math.cos(roll * 0.5)
    return Quat(x: x * cr + y * sr, y: y * cr - x * sr, z: z * cr + w * sr, w: w * cr - z * sr)
}
