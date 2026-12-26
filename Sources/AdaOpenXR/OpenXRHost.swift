@_spi(Internal) import AdaApp
@_spi(Internal) import AdaAssets
import AdaEngine
import AdaPlatform
@_spi(Internal) import AdaRender
#if os(Android)
import CAndroid
#endif
#if !os(WASI)
import COpenXR
import SAGAVulkan

typealias XRTrackedFrame = AXFrame
#else
public typealias WebXRHost = OpenXRHost
#endif

/// Owns the sole renderer for a standalone immersive game.
@MainActor
public final class OpenXRHost {
    private let app = AppWorlds(main: World(name: "OpenXR"))
    private var world: World { app.main }
    private var eyes: [Entity] = []
    private var targets: [RenderTexture] = []
    private var left = XRInteractionState()
    private var right = XRInteractionState()
    private var panelRouting = XRPanelRouting()
    private var previous: Int64?

    /// Set before run to add Swift attachments alongside world-space scene components.
    public var spatialView = SpatialView { _ in }
    private var panels: SpatialSession?
    private var hasRun = false
    private var feedback: [Side: (Float, Float)] = [:]
    private var generation: UInt64 = 0

    /// A rigid transform in meters from tracking space to the game world.
    public var origin = Transform3D.identity

    /// Hide game-owned markers when a visible session pauses or tracking is reset.
    public var onInputLost: (@MainActor () -> Void)?

    private init(usesSceneCamera: Bool) {
        self.usesSceneCamera = usesSceneCamera
        SpatialGrabbable.registerComponent()
        UIComponent.registerComponent()
        app.insertResource(OffscreenRenderWorld())
            .insertResource(PrimaryWindowId(windowId: RID()))
            .insertResource(SpatialInput())
            .insertResource(SpatialSelection())
            .addPlugin(MainSchedulerPlugin())
    }

    private let usesSceneCamera: Bool
    private var entryPose: Transform3D?

    /// Studio supplies the scene, asset roots, input actions and gameplay plugins.
    public static func scenePlayer(configure: (AppWorlds) throws -> Void) rethrows -> OpenXRHost {
        let host = OpenXRHost(usesSceneCamera: true)
        try configure(host.app)
        return host
    }

    public convenience init(assetBundle: Bundle? = nil, configure: (AppWorlds) -> Void = { _ in }) {
        self.init(usesSceneCamera: false)
        app.addPlugin(TransformPlugin())
            .addPlugin(InputPlugin())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(EventsPlugin())
            .addPlugin(CameraPlugin())
            .addPlugin(AssetsPlugin(filePath: #filePath, assetBundle: assetBundle))
            .addPlugin(VisibilityPlugin())
            .addPlugin(ScenePlugin())
            .addPlugin(Core3DPlugin())
        configure(app)
    }

    public enum Side { case left, right }

    /// The native runtime clamps feedback to half a second and ignores unavailable outputs.
    public func pulse(_ side: Side, strength: Float = 0.4, seconds: Float = 0.06) {
        guard previous != nil else {
            return
        }
        feedback[side] = (strength, seconds)
    }

    private var resumed: Bool {
        #if os(Android)
        ada_android_is_resumed() && generation == ada_android_activity_generation()
        #else
        true
        #endif
    }

    /// Create a new host for each run. Setup and gameplay execute in the game's asset scope.
    public func run(
        setup: (World) throws -> Void = { _ in },
        update: (World, OpenXRInput) -> Void = { _, _ in }
    ) async throws {
        guard !hasRun else { throw OpenXRFailure(description: "Create a new OpenXRHost for each session") }
        hasRun = true
        #if !os(WASI)
        #if os(Android)
        var reportedFrame = false
        generation = ada_android_activity_generation()
        let runtime = unsafe try Session(activity: ada_android_activity())
        #else
        let runtime = unsafe try Session(activity: nil)
        #endif
        let device: VulkanDevice
        do {
            device = try VulkanBackend.makeDevice(using: runtime)
        } catch {
            let failure = OpenXRFailure(description: "OpenXR Vulkan setup failed: \(error). \(runtime.failure)")
            unsafe ax_close(runtime.handle)
            throw failure
        }
        defer { withExtendedLifetime(device) { unsafe ax_close(runtime.handle) } }
        let ready = await device.withQueueAccess { instance, gpu, device, family in
            unsafe ax_bind(runtime.handle, instance, gpu, device, family)
        }
        guard ready else { throw runtime.failure }
        try RenderEngine.installImmersiveDevice(device)
        defer {
            targets.removeAll()
            eyes.removeAll()
            RenderEngine.uninstallImmersiveDevice()
            let id = app.executionID
            Task { @AssetActor in AssetsManager.destroyScope(id) }
        }
        #endif
        app.addPlugin(SpatialUIPlugin(camera: true))
        try await app.build()
        app.removeSystem(CameraSystem.self, on: .preUpdate)
        app.removeSystem(VisibilitySystem.self, on: .preUpdate)
        world.addScheduler(Scheduler(name: .xrInteraction))
        world.addScheduler(Scheduler(name: .xrViews))
        app.addSystem(SpatialInteractionSystem.self, on: .xrInteraction)
        app.addSystem(CameraSystem.self, on: .xrViews)
        app.addSystem(VisibilitySystem.self, on: .xrViews)
        app.addSystem(RefreshXRViewsSystem.self, on: .postUpdate)
        try app.withExecutionContext {
            try setup(world)
            if usesSceneCamera { try prepareSceneCameras() }
        }
        let session = SpatialSession(spatialView, in: world, rendersThroughCamera: true)
        panels = session
        defer {
            app.withExecutionContext { session.stop() }
            panels = nil
        }
        try await app.withExecutionContext { try await session.start() }
        #if os(WASI)
        try await WebXRBrowser.run { [self] frame in
            guard let frame else {
                await cancelInput()
                return
            }
            if frame.reset { await cancelInput() }
            try await draw(frame, update: update)
        }
        #else
        while !Task.isCancelled {
            #if os(Windows)
            guard pumpWindowsMessages() else {
                return
            }
            #elseif os(Android)
            guard generation == ada_android_activity_generation() else {
                return
            }
            #endif
            let status = unsafe ax_poll(runtime.handle)
            if status < 0 { throw runtime.failure }
            if status == 2 {
                return
            }
            if status == 0 {
                await cancelInput()
                try await Task.sleep(for: .milliseconds(10))
                continue
            }
            try await runtime.wait()
            let active = resumed
            do {
                let frame = try await device.withQueueAccess { _, _, _, _ in
                    var frame = AXFrame()
                    guard unsafe ax_begin(runtime.handle, &frame, active) else { throw runtime.failure }
                    return frame
                }
                if frame.reset {
                    let q = frame.rebase
                    if q.x != 0 || q.y != 0 || q.z != 0 || q.w != 0 { origin = origin * q.transform }
                }
                if !frame.focused || frame.reset { await cancelInput() }
                if frame.visible { try await draw(frame, update: update) }
                if frame.focused && resumed {
                    for (side, value) in feedback {
                        guard (side == .left ? left.source : right.source) == .controller else { continue }
                        unsafe ax_pulse(runtime.handle, side == .left ? 0 : 1, value.0, value.1)
                    }
                }
                feedback.removeAll(keepingCapacity: true)
                let submit = frame.visible && resumed
                let ended = await device.withQueueAccess { _, _, _, _ in unsafe ax_end(runtime.handle, submit) }
                guard ended else { throw runtime.failure }
                #if os(Android)
                if submit && !reportedFrame {
                    AndroidRuntime.log("OpenXR stereo frame submitted")
                    reportedFrame = true
                }
                #endif
            } catch {
                let frameError = error
                do {
                    try await device.waitForExternalWork()
                } catch {
                    throw OpenXRFailure(description: "OpenXR frame failed: \(frameError). GPU drain failed: \(error)")
                }
                _ = await device.withQueueAccess { _, _, _, _ in unsafe ax_end(runtime.handle, false) }
                throw error
            }
        }
        #endif
    }

    private func cancelInput() async {
        guard previous != nil else {
            return
        }
        app.withExecutionContext { panels?.interrupt() }
        panelRouting = XRPanelRouting()
        previous = nil
        feedback.removeAll(keepingCapacity: true)
        left = XRInteractionState()
        right = XRInteractionState()
        world.removeResource(OpenXRInput.self)
        world.removeResource(SpatialTrackingFrame.self)
        world.insertResource(SpatialInput())
        onInputLost?()
        await world.runScheduler(.xrInteraction)
    }

    private func prepareSceneCameras() throws {
        for entity in world.getEntities() {
            guard var camera = entity.components[Camera.self], camera.isActive else { continue }
            if entryPose == nil, case .perspective = camera.projection {
                var pose = Transform3D.identity
                var node: Entity? = entity
                while let ancestor = node, ancestor.isActive {
                    if let local = ancestor.components[Transform.self] { pose = local.matrix * pose }
                    node = ancestor.parent
                }
                if node == nil { entryPose = Transform(rotation: pose.rotation, position: pose.origin).matrix }
            }
            camera.isActive = false
            entity.components[Camera.self] = camera
        }
        guard entryPose != nil else { throw OpenXRFailure(description: "The OpenXR entry scene needs an active 3D camera.") }
    }

    private func draw(_ frame: XRTrackedFrame, update: (World, OpenXRInput) -> Void) async throws {
        if let entryPose {
            origin = entryPose * frame.head.transform.inverse
            self.entryPose = nil
        }
        let base = origin
        let delta = previous.map { min(0.05, max(0, Float(frame.time - $0) * 1e-9)) } ?? 0
        if frame.focused {
            #if os(WASI)
            let first = left.update(frame.hands.0, joints: frame.hands.0.joints, side: .leftHand, time: frame.time)
            let second = right.update(frame.hands.1, joints: frame.hands.1.joints, side: .rightHand, time: frame.time)
            #else
            let first = left.update(
                frame.hands.0,
                joints: OpenXRHand.samples(frame.skeletons.0, origin: base),
                side: .leftHand,
                time: frame.time,
                origin: base
            )
            let second = right.update(
                frame.hands.1,
                joints: OpenXRHand.samples(frame.skeletons.1, origin: base),
                side: .rightHand,
                time: frame.time,
                origin: base
            )
            #endif
            var input = OpenXRInput(
                left: left.controller,
                right: right.controller,
                leftInteractor: first,
                rightInteractor: second,
                head: base * frame.head.transform,
                floorBased: frame.floor,
                delta: delta,
                reset: previous == nil
            )
            #if os(WASI)
            input.floorY = frame.floorY
            #endif
            previous = frame.time
            world.insertResource(input)
            world.insertResource(SpatialTrackingFrame(head: input.head, hands: [first.hand?.palm, second.hand?.palm].compactMap { $0 }))
            world.insertResource(input.panelInput)
            app.withExecutionContext { panels?.tick(delta: delta) }
            let remaining = world.getResource(SpatialInput.self) ?? SpatialInput()
            world.insertResource(panelRouting.gameplay(&input, remaining: remaining))
            world.insertResource(input)
            await world.runScheduler(.xrInteraction)
            app.withExecutionContext { update(world, input) }
        }
        #if os(WASI)
        let views = frame.views
        if targets.count != views.count || zip(targets, views).contains(where: { $0.width != $1.width || $0.height != $1.height }) {
            for eye in eyes { world.removeEntity(eye) }
            eyes.removeAll()
            targets.removeAll()
        }
        #else
        let views = [frame.left, frame.right]
        #endif
        try app.withExecutionContext {
            for (index, eye) in views.enumerated() {
                if eyes.count == index {
                    let size = SizeInt(width: Int(eye.width), height: Int(eye.height))
                    let texture = RenderTexture(size: size, scaleFactor: 1, format: eye.rgba ? .rgba8 : .bgra8)
                    var environment = Environment3D()
                    environment.antiAliasing = .none
                    environment.screenSpaceReflection.isEnabled = false
                    environment.skybox.isEnabled = false
                    eyes.append(world.spawn("XR eye \(index)", bundle: Camera3D(camera: Camera(renderTarget: texture), environment: environment)))
                    targets.append(texture)
                }
                guard var camera = eyes[index].components[Camera.self] else { throw OpenXRFailure(description: "Missing XR camera") }
                camera.projection = .custom(EyeProjection(eye))
                camera.temporalUpscaling = nil
                camera.isActive = index == 0
                eyes[index].components[Camera.self] = camera
                let pose = base * eye.pose.transform
                eyes[index].components[Transform.self] = Transform(matrix: pose)
                // A visible, unfocused session skips the gameplay transform scheduler.
                eyes[index].components[GlobalTransform.self] = GlobalTransform(matrix: pose)
            }
        }
        #if os(WASI)
        let submission = WebXRSubmission(targets)
        #else
        let submission = StereoSubmission(targets)
        #endif
        for index in views.indices {
            var offscreen = OffscreenRenderWorld()
            offscreen.reusesSimulationTime = index != 0 || !frame.focused
            world.insertResource(offscreen)
            world.getResource(DebugDraw3D.self)?.preserveForNextView(index + 1 < views.count || !frame.focused)
            if index == 0 && frame.focused {
                try await SimulationClock.$fixedDeltaTime.withValue(delta) { try await app.update() }
            } else {
                for (i, entity) in eyes.enumerated() {
                    if var camera = entity.components[Camera.self] {
                        camera.isActive = i == index
                        entity.components[Camera.self] = camera
                    }
                }
                await world.runScheduler(.xrViews)
                try await app.updateSubworld(by: .renderWorld)
            }
        }
        guard let renderer = unsafe RenderEngine.shared else { throw OpenXRFailure(description: "Lost immersive renderer") }
        #if os(WASI)
        try await renderer.presentWebXR(targets, submission: submission)
        #else
        try await renderer.transferStereo(targets, submission: submission, left: frame.left.image, right: frame.right.image)
        #endif
    }
}

extension SchedulerName {
    static let xrInteraction: SchedulerName = "OpenXRInteraction"
    static let xrViews: SchedulerName = "OpenXRViews"
}

@System(dependencies: [.after("AdaTransform.ChildTransformSystem")])
@MainActor
func RefreshXRViews(_ context: WorldUpdateContext) async {
    // Scene navigation can introduce a fresh window camera after startup.
    for entity in context.world.performQuery(EntityQuery(where: .has(Camera.self))) {
        guard var camera = entity.components[Camera.self], camera.isActive, case .window = camera.renderTarget else { continue }
        camera.isActive = false
        entity.components[Camera.self] = camera
    }
    await context.world.runScheduler(.xrViews)
}
