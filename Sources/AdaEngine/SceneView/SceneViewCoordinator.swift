//
//  SceneViewCoordinator.swift
//  AdaEngine
//
//  Created by AdaEngine on 04.04.2026.
//

@_spi(Internal) import AdaApp
@_spi(Internal) import AdaAssets
import AdaAudio
import AdaCorePipelines
@_spi(Internal) import AdaECS
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaRender
import AdaTransform
import AdaUI
import AdaUtils
import Foundation
import Math

/// An editing viewport may reuse its last image while its simulation and input keep updating.
@_spi(AdaEngine)
public struct SceneViewFrameReuse: Resource {
    let canReuse: @MainActor @Sendable () -> Bool

    public init(_ canReuse: @escaping @MainActor @Sendable () -> Bool) {
        self.canReuse = canReuse
    }
}

/// Presentation budget for a hosted game whose active cameras all draw
/// ordinary perspective views. The host chooses whether to opt in.
@_spi(AdaEngine)
public struct SceneViewPerspectivePlayback: Resource, Sendable, Equatable {
    public let maximumScale: Float
    public let queueDepth: Int

    public init(maximumScale: Float, queueDepth: Int) {
        self.maximumScale = maximumScale.isFinite ? max(1, maximumScale) : .greatestFiniteMagnitude
        self.queueDepth = max(1, queueDepth)
    }
}

/// Resolution hysteresis for editable 3D previews. Ignore a single camera cut.
/// Keep the full layout size separate so picking and overlay coordinates stay stable.
struct SceneViewNavigationResolution {
    private var policy: SceneViewQuality?
    private var step = 8
    private var lastPublication: ContinuousClock.Instant?
    private var samples = 0
    private var total = 0.0
    private var beforeReduction: (cost: Double, step: Int)?
    private var navigationStep = 8
    private var fastWindows = 0
    private var limitedUntil: ContinuousClock.Instant?
    private var nextAdjustment: ContinuousClock.Instant?

    mutating func configure(_ value: SceneViewQuality?) {
        guard value != policy else {
            return
        }
        self = .init()
        policy = value
        step = value?.steps.upperBound ?? 8
    }

    mutating func resetSamples() {
        lastPublication = nil
        beforeReduction = nil
        nextAdjustment = nil
        limitedUntil = nil
        fastWindows = 0
        samples = 0
        total = 0
    }

    // Sample completed images, never a UI tick or an empty slot. Test one step
    // before sacrificing more resolution on a CPU- or refresh-limited view.
    mutating func published(at now: ContinuousClock.Instant) {
        guard let policy, policy.mode != .cinematic, reduced else {
            return
        }
        defer { lastPublication = now }
        guard let previous = lastPublication, now > previous, now - previous < .milliseconds(100),
              nextAdjustment.map({ now >= $0 }) ?? true else { return }
        let duration = Double((now - previous).components.attoseconds) * 1e-18
        // A good average can conceal regularly missed deadlines. Give late
        // images more weight but don't let a single upload dominate the window.
        let budget = policy.frameBudget
        let cost = min(duration, 2 * budget)
        total += cost + max(0, cost - budget) * 2
        samples += 1
        guard samples >= 48 else {
            return
        }
        let mean = total / Double(samples)
        samples = 0
        total = 0
        let range = policy.steps
        let oldStep = step
        // Compare with the last measured size. Native can be just as fast on
        // a refresh-limited display, even if the target is 90 or 120 Hz.
        if let baseline = beforeReduction, mean > baseline.cost * 0.96, mean > budget * 1.02 {
            step = baseline.step
            limitedUntil = now + .seconds(8)
            beforeReduction = nil
        } else if mean > budget * 1.02, step > range.lowerBound,
                  limitedUntil.map({ now >= $0 }) ?? true {
            beforeReduction = (mean, step)
            step = step == 8 ? min(step - 1, navigationStep) : step - 1
        } else {
            beforeReduction = nil
            fastWindows = mean < budget * 0.65 ? fastWindows + 1 : 0
            if fastWindows >= 4 { step = min(range.upperBound, step + 1) }
        }
        if oldStep != step {
            fastWindows = 0
            nextAdjustment = now + .milliseconds(650)
        }
    }

    private var lastMovement: ContinuousClock.Instant?
    private(set) var reduced = false

    mutating func recordMovement(at now: ContinuousClock.Instant) {
        if let lastMovement, now - lastMovement < .milliseconds(250) {
            reduced = true
        }
        lastMovement = now
    }

    mutating func target(for size: SizeInt, at now: ContinuousClock.Instant) -> SizeInt {
        if let policy {
            if reduced, let lastMovement, now - lastMovement >= .milliseconds(450) {
                reduced = false
                resetSamples()
                step = policy.steps.upperBound
            }
            guard size.width > 0, size.height > 0 else {
                return size
            }
            // Only try the established navigation pixel budget after measuring
            // sustained pressure at native resolution.
            if step == 8 {
                let ratio = (1_600_000 / (Double(size.width) * Double(size.height))).squareRoot()
                navigationStep = min(8, max(policy.steps.lowerBound, Int((ratio * 8).rounded())))
            }
            guard step != 8 else {
                return size
            }
            return SizeInt(width: max(1, (size.width * step + 4) / 8), height: max(1, (size.height * step + 4) / 8))
        }
        guard reduced, let lastMovement, now - lastMovement < .milliseconds(450) else {
            reduced = false
            return size
        }
        let pixels = Double(size.width) * Double(size.height)
        let budget = 1_600_000.0
        // Avoid reallocating the texture pool for a marginal saving.
        guard pixels > budget * 1.25 else {
            return size
        }
        let ratio = (budget / pixels).squareRoot()
        return SizeInt(
            width: max(1, Int((Double(size.width) * ratio).rounded())),
            height: max(1, Int((Double(size.height) * ratio).rounded()))
        )
    }
}

@MainActor
final class SceneViewCoordinator: OffscreenViewportDelegate {
    nonisolated private static let tracesInput = ProcessInfo.processInfo.environment["ADAENGINE_VIEWPORT_LATENCY_TRACE"] == "1"

    private func traceInput(_ stage: String, texture: RenderTexture?) {
        guard Self.tracesInput else {
            return
        }
        print("[viewport-latency]", Time.absolute, stage, texture.map { String(describing: ObjectIdentifier($0)) } ?? "-")
    }

    private(set) var appWorlds: AppWorlds?
    private var overlayKeys: Set<KeyCode> = []
    private var cameraEntity: Entity?
    private let useSceneCameras: Bool
    private var targetRenderTexture: RenderTexture?
    private var renderTexturePool: [RenderTexture] = []
    private var pendingDisplayTargets: [PendingDisplayTarget] = []
    private var retiredDisplayTargets: [RetiredDisplayTarget] = []
    private var nextRenderTextureIndex = 0
    private var frontRenderTexture: RenderTexture?
    private(set) var renderTexture: Texture2D?
    /// Frames that finished rendering and were made visible.
    private(set) var completedFrameCount = 0
    private(set) var frameSource: SceneViewFrameSource?
    var renderTextureDidChange: (@MainActor @Sendable () -> Void)?
    var renderFrameDidChange: (@MainActor @Sendable () -> Void)?

    private var isBootstrapping = false
    private(set) var isShutdown = false
    private var hasCalledSetup = false
    /// When true, this coordinator's ``AppWorlds`` is a subworld of ``AppWorldsSession/current`` and is updated by the host ``AppWorlds/update()`` loop (no separate ``tick`` work).
    private var isHostedSubworld = false
    private weak var hostWorlds: AppWorlds?
    var worldAccessRoot: AppWorlds? { hostWorlds ?? appWorlds }
    private var pendingPointerSuspension: Task<Void, Never>?
    private var isRenderingEnabled = true
    /// Fallback when no host session exists (e.g. unusual test harnesses).
    private(set) var standaloneTickInFlight = false
    private var shutdownAfterTick = false
    private var standalonePointerRelease: (@MainActor () -> Void)?
    private weak var overlayWindow: UIWindow?
    private enum PendingInput {
        case event(any InputEvent)
        case mousePosition(Point)
    }
    private var pendingInput: [PendingInput] = []

    private let hostSubworldName: AppWorldName
    private let pipelinedRendering: Bool
    private let maximumPendingFrames: Int?
    private let maximumRenderSize: SizeInt?
    private let queuesCompletedFrames: Bool
    private var activePlayback: SceneViewPerspectivePlayback?
    private var lastNativeCameraFrame: Int?
    private var navigation = SceneViewNavigationResolution()
    private var layoutSize: SizeInt = .zero
    private var currentSize: SizeInt = .zero
    private var scaleFactor: Float = 1
    private var pendingResize: (size: SizeInt, scaleFactor: Float, readyAt: ContinuousClock.Instant)?
    private let resizeClock: () -> ContinuousClock.Instant
    private var contentDeltaTime: AdaUtils.TimeInterval = 0

    private let makeClosure: @MainActor (inout AppWorlds) -> Void
    private let updateContentClosure: @MainActor (World, AdaUtils.TimeInterval) -> Void
    private let onFrameRendered: (@MainActor (Texture2D) -> Void)?
    private let prepareFramePresentation: (@MainActor () -> (@MainActor () -> Void))?
    private let prepareRenderedFrame: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))?
    private let frameCaptureLabel: String?
    /// `false` keeps the scene on its own update loop even when a host session exists, so it
    /// advances without the host's display link (for automation that must not depend on a visible window).
    private let joinsHostSession: Bool
    private let resizeApplyDelay = Duration.milliseconds(80)
    /// Common guaranteed 2D texture limit across the supported Metal and WebGPU device families.
    private let maximumRenderTextureDimension = 8_192

    private struct PendingDisplayTarget {
        var texture: RenderTexture
        var present: (@MainActor () -> Void)?
        var presentRenderedFrame: (@MainActor () -> Void)?
        var isPresentationPrepared = false
        var isCompleted = false
        var hasCheckedSubmission = false
    }

    private struct RetiredDisplayTarget {
        var texture: RenderTexture
        var remainingFrames: Int
    }

    init(
        useSceneCameras: Bool = false,
        make: @escaping @MainActor (inout AppWorlds) -> Void,
        updateContent: @escaping @MainActor (World, AdaUtils.TimeInterval) -> Void,
        onFrameRendered: (@MainActor (Texture2D) -> Void)? = nil,
        prepareFramePresentation: (@MainActor () -> (@MainActor () -> Void))? = nil,
        prepareRenderedFrame: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))? = nil,
        frameCaptureLabel: String? = nil,
        pipelinedRendering: Bool = false,
        maximumPendingFrames: Int? = nil,
        maximumRenderSize: SizeInt? = nil,
        queuesCompletedFrames: Bool = false,
        joinsHostSession: Bool = true,
        resizeClock: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.pipelinedRendering = pipelinedRendering
        self.maximumPendingFrames = maximumPendingFrames
        self.maximumRenderSize = maximumRenderSize
        self.queuesCompletedFrames = queuesCompletedFrames
        self.joinsHostSession = joinsHostSession
        self.resizeClock = resizeClock
        self.frameCaptureLabel = frameCaptureLabel
        self.useSceneCameras = useSceneCameras
        self.makeClosure = make
        self.updateContentClosure = updateContent
        self.onFrameRendered = onFrameRendered
        self.prepareFramePresentation = prepareFramePresentation
        self.prepareRenderedFrame = prepareRenderedFrame
        self.hostSubworldName = AppWorldName(rawValue: "SceneView.\(UUID().uuidString)")
        if let frameCaptureLabel {
            let source = SceneViewFrameSource(label: frameCaptureLabel, coordinator: self)
            frameSource = source
            SceneViewFrameRegistry.register(source)
        }
    }

    deinit {
        let name = hostSubworldName
        let host = hostWorlds
        Task { @MainActor in
            host?.removeSubworld(by: name)
        }
    }

    /// The last frame that finished rendering. It is no longer a render target, so it is safe to read back.
    var completedFrameTexture: RenderTexture? { frontRenderTexture }

    /// Names of cameras that contribute to the frame. A display camera mirroring an authored one is included.
    var activeCameraNames: [String] {
        guard let appWorlds else {
            return []
        }
        return appWorlds.main.performQuery(EntityQuery(where: .has(Camera.self)))
            .filter { $0.components[Camera.self]?.isActive == true }
            .map(\.name)
            .sorted()
    }

    // MARK: - OffscreenViewportDelegate

    func bootstrapIfNeeded() {
        guard appWorlds == nil && !isBootstrapping && !isShutdown else {
            return
        }
        isBootstrapping = true

        Task { @MainActor [weak self] in
            guard let self, !self.isShutdown else {
                return
            }
            let app = self.buildAppWorlds()
            guard !self.isShutdown else {
                self.isBootstrapping = false
                return
            }
            if self.joinsHostSession, let host = AppWorldsSession.current {
                self.hostWorlds = host
                self.isHostedSubworld = true
            } else {
                self.isHostedSubworld = false
            }
            try? await app.build()
            self.configureContentScheduling(in: app)
            guard !self.isShutdown else {
                self.hostWorlds?.removeSubworld(by: self.hostSubworldName)
                self.isBootstrapping = false
                return
            }
            self.appWorlds = app
            self.overlayWindow = ViewportUIOverlayPlugin.window(in: app.main)
            // Visible game UI may consume every click before it reaches the
            // viewport. Install the driver before gameplay requests capture.
            // Standalone offscreen runtimes must never capture a host cursor.
            if self.isHostedSubworld, app.main.getResource(Input.self) != nil {
                app.main.getRefResource(Input.self).wrappedValue.attachPointerDriver(UIWindowManager.shared)
            } else if !self.isHostedSubworld {
                self.standalonePointerRelease = app.main.getResource(Input.self)?.pointerReleaseAction
            }
            app.isHostedUpdateSuspended = !self.isRenderingEnabled
            self.hostWorlds?.addSubworld(app, by: self.hostSubworldName)
            self.isBootstrapping = false
            self.finalizeSetupIfReady()
        }
    }

    func beginShutdown() {
        isShutdown = true
        overlayWindow = nil
        cancelPendingPointerSuspension()
        frameSource.map { SceneViewFrameRegistry.unregister($0) }
    }

    func shutdown() {
        overlayKeys.removeAll()
        beginShutdown()
        pendingInput.removeAll()
        if standaloneTickInFlight {
            standalonePointerRelease?()
            shutdownAfterTick = true
            return
        }
        standalonePointerRelease = nil
        releasePointerCapture()
        stopAudioPlaybacks()
        hostWorlds?.removeSubworld(by: hostSubworldName)
        if let executionID = appWorlds?.executionID {
            Task { @AssetActor in
                AssetsManager.destroyScope(executionID)
            }
        }
        appWorlds = nil
        cameraEntity = nil
        targetRenderTexture = nil
        renderTexturePool.removeAll()
        pendingDisplayTargets.removeAll()
        retiredDisplayTargets.removeAll()
        nextRenderTextureIndex = 0
        frontRenderTexture = nil
        renderTexture = nil
        isBootstrapping = false
        hasCalledSetup = false
        isHostedSubworld = false
        hostWorlds = nil
        standaloneTickInFlight = false
        navigation = .init()
        activePlayback = nil
        lastNativeCameraFrame = nil
        spareSlots.removeAll()
        layoutSize = .zero
        currentSize = .zero
        scaleFactor = 1
        pendingResize = nil
    }

    func updateSize(_ requestedSize: SizeInt, scaleFactor: Float) {
        guard requestedSize.width > 0 && requestedSize.height > 0 else {
            return
        }
        let size = boundedRenderSize(requestedSize)
        guard
            size.width <= maximumRenderTextureDimension,
            size.height <= maximumRenderTextureDimension,
            scaleFactor.isFinite,
            scaleFactor > 0
        else {
            return
        }
        guard size != layoutSize || scaleFactor != self.scaleFactor else {
            pendingResize = nil
            return
        }

        if currentSize == .zero || appWorlds == nil {
            applySize(size, scaleFactor: scaleFactor)
            return
        }

        if pendingResize?.size != size || pendingResize?.scaleFactor != scaleFactor {
            // Frame delta can include a render stall that occurred before this request.
            pendingResize = (size, scaleFactor, resizeClock().advanced(by: resizeApplyDelay))
        }
    }

    private func boundedRenderSize(_ size: SizeInt) -> SizeInt {
        guard let limit = maximumRenderSize, limit.width > 0, limit.height > 0,
            size.width > limit.width || size.height > limit.height
        else {
            return size
        }
        let factor = min(Double(limit.width) / Double(size.width), Double(limit.height) / Double(size.height))
        let width = max(1, Int((Double(size.width) * factor).rounded()))
        let height = max(1, Int((Double(size.height) * factor).rounded()))
        // A layout rounded to physical pixels can be a pixel off the intended aspect ratio.
        // Normalize that difference so the capped render texture survives window resizing.
        if width >= limit.width - 1 && height >= limit.height - 1 {
            return limit
        }
        return SizeInt(width: width, height: height)
    }

    func tick(_ deltaTime: AdaUtils.TimeInterval) {
        // Even checking edit quality reads camera components and world resources.
        // Keep resize requests pending until the previous update has finished.
        guard isRenderingEnabled, !isShutdown, !standaloneTickInFlight else {
            return
        }
        applyPendingSizeIfReady()
        let quality = editingQuality
        let wasConfigured = hasEditingQuality
        hasEditingQuality = quality != nil
        navigation.configure(quality)
        if (navigation.reduced || hasEditingQuality || wasConfigured), pendingResize == nil {
            let target = navigation.target(for: layoutSize, at: resizeClock())
            if target != currentSize { applyRenderSize(target) }
        }
        // GPU completion may arrive between UI extraction and submission. Only
        // swap the displayed texture and its companion UI at the next UI tick.
        publishRenderTextureIfReady()

        guard appWorlds != nil, hasCalledSetup else {
            return
        }
        if useSceneCameras { updatePlaybackAfterPublication() }
        contentDeltaTime = deltaTime
        ageRetiredDisplayTargets()
        prepareNextRenderTarget()
        if isHostedSubworld {
            return
        }
        standaloneTick(deltaTime)
    }

    func setRenderingEnabled(_ enabled: Bool) {
        guard enabled != isRenderingEnabled else {
            return
        }
        isRenderingEnabled = enabled
        navigation.resetSamples()
        appWorlds?.isHostedUpdateSuspended = !enabled
    }

    func offerTab(_ event: KeyEvent) -> Bool {
        guard let overlayWindow else {
            return false
        }
        return ViewportUIOverlayPlugin.offerTab(event, in: overlayWindow)
    }

    func receiveInputEvent(_ event: any InputEvent) {
        guard !isShutdown else {
            return
        }
        // Resolve keyboard focus before it can move. Only events destined for
        // gameplay need to wait until the scene is safe to mutate.
        if let key = event as? KeyEvent, overlayConsumes(key) {
            return
        }
        if let mouse = event as? MouseEvent, mouse.button == .left, mouse.phase == .began {
            cancelPendingPointerSuspension()
        }
        if standaloneTickInFlight {
            pendingInput.append(.event(event))
            return
        }
        forwardGameInput(event)
    }

    private func overlayConsumes(_ key: KeyEvent) -> Bool {
        if key.status == .up {
            return overlayKeys.remove(key.keyCode) != nil
        }
        if overlayKeys.contains(key.keyCode) {
            return true
        }
        guard key.status == .down, !key.isRepeated, let overlayWindow,
              ViewportUIOverlayPlugin.activateButton(key, in: overlayWindow) else {
            return false
        }
        overlayKeys.insert(key.keyCode)
        return true
    }

    private func forwardGameInput(_ event: any InputEvent) {
        guard let app = appWorlds, app.main.getResource(Input.self) != nil else {
            return
        }
        let input = app.main.getRefResource(Input.self)
        input.wrappedValue.attachPointerDriver(UIWindowManager.shared)
        if !isHostedSubworld, standalonePointerRelease == nil {
            standalonePointerRelease = input.wrappedValue.pointerReleaseAction
        }
        // Parse on the next preUpdate. Flushing during an in-flight async frame
        // lets its postUpdate cleanup discard the event before input systems see it.
        if event is MouseEvent { traceInput("receive", texture: nil) }
        input.wrappedValue.receiveEvent(event)
    }

    func releasePointerCapture() {
        guard let app = appWorlds else {
            return
        }
        if standaloneTickInFlight {
            standalonePointerRelease?()
        } else {
            app.main.getResource(Input.self)?.releasePointerCapture()
        }
        guard app.isPlaytestSimulationConfigured, !isShutdown, pendingPointerSuspension == nil,
              let root = worldAccessRoot else {
            return
        }
        // Release the native lease immediately and change ECS input only between frames.
        pendingPointerSuspension = Task { @MainActor [weak self, weak app, weak root] in
            defer {
                if !Task.isCancelled { self?.pendingPointerSuspension = nil }
            }
            guard let app, let root else {
                return
            }
            try? await root.withWorldAccess {
                guard let self, !self.isShutdown, self.appWorlds === app,
                      app.isPlaytestSimulationConfigured, app.main.getResource(Input.self) != nil else {
                    return
                }
                app.main.getRefResource(Input.self).wrappedValue.suspendGameplayPointerCapture()
            }
        }
    }

    private func cancelPendingPointerSuspension() {
        pendingPointerSuspension?.cancel()
        pendingPointerSuspension = nil
    }

    func updateMousePosition(_ position: Point) {
        guard !isShutdown else {
            return
        }
        if standaloneTickInFlight {
            // Consecutive position assignments have no observer between them.
            if case .mousePosition? = pendingInput.last {
                pendingInput[pendingInput.count - 1] = .mousePosition(position)
            } else {
                pendingInput.append(.mousePosition(position))
            }
            return
        }
        guard let app = appWorlds else {
            return
        }
        guard app.main.getResource(Input.self) != nil else {
            return
        }
        let input = app.main.getRefResource(Input.self)
        input.wrappedValue.mousePosition = position
    }

    // MARK: - Private

    private var hasEditingQuality = false
    private var editingQuality: SceneViewQuality? {
        guard !useSceneCameras, let world = appWorlds?.main,
              cameraEntity?.components[CameraRenderGraph.self]?.subgraphLabel == .main3D else { return nil }
        return world.getResource(SceneViewQualitySource.self)?.read(aspect: Float(layoutSize.width) / Float(max(1, layoutSize.height)))
    }

    private func updateSceneContent(in world: World) {
        guard isRenderingEnabled, hasCalledSetup, !isShutdown else {
            return
        }
        // Run after input parsing and before camera preparation in preUpdate.
        let previousPose = cameraEntity?.components[Transform.self]
        updateContentClosure(world, contentDeltaTime)
        // CameraSystem reads the world transform in preUpdate. Normal transform propagation runs in postUpdate.
        if let cameraEntity, cameraEntity.components[RelationshipComponent.self]?.parent == nil,
            let transform = cameraEntity.components[Transform.self], transform != previousPose {
            cameraEntity.components += GlobalTransform(matrix: transform.matrix)
            // Studio opts in via its edit-preview resource. Never resize Play or authored cameras.
            let legacy = world.getResource(SceneViewQualitySource.self) == nil && world.getResource(SceneViewFrameReuse.self) != nil
            if !useSceneCameras, (hasEditingQuality || legacy),
               cameraEntity.components[CameraRenderGraph.self]?.subgraphLabel == .main3D {
                navigation.recordMovement(at: resizeClock())
            }
        }
        // Target eligibility is decided before simulation. Capture companion UI only
        // after this frame's input has updated the scene and its camera.
        guard let targetRenderTexture,
            let index = pendingDisplayTargets.firstIndex(where: { $0.texture === targetRenderTexture }),
            !pendingDisplayTargets[index].isPresentationPrepared else {
            return
        }
        traceInput("update", texture: targetRenderTexture)
        pendingDisplayTargets[index].isPresentationPrepared = true
        pendingDisplayTargets[index].present = prepareFramePresentation?()
    }

    private func standaloneTick(_ deltaTime: AdaUtils.TimeInterval) {
        guard !standaloneTickInFlight else {
            return
        }
        standaloneTickInFlight = true
        // Retain the coordinator until the accepted frame can finish its own teardown.
        Task { @MainActor [self] in
            defer { finishStandaloneTick() }
            guard !isShutdown, let app = appWorlds else {
                return
            }
            try? await app.update { world in
                guard self.isRenderingEnabled, !self.isShutdown, self.appWorlds === app else {
                    throw CancellationError()
                }
                world.insertResource(DeltaTime(deltaTime: deltaTime))
            }
        }
    }

    private func finishStandaloneTick() {
        standaloneTickInFlight = false
        if shutdownAfterTick {
            shutdownAfterTick = false
            shutdown()
            return
        }
        guard !isShutdown, !pendingInput.isEmpty else {
            return
        }
        let received = pendingInput
        pendingInput = []
        for item in received {
            switch item {
            case .event(let event): forwardGameInput(event)
            case .mousePosition(let position): updateMousePosition(position)
            }
        }
    }

    private func stopAudioPlaybacks() {
        guard let appWorlds else {
            return
        }

        if let server = appWorlds.main.getResource(AudioServer.self), server.isIsolatedOutput {
            try? server.stop()
        }
        for entity in appWorlds.main.getEntities() {
            entity.components[AudioComponent.self]?.playbackController.stop()
            entity.stopAllAudio()
        }
    }

    private func finalizeSetupIfReady() {
        guard
            let app = appWorlds,
            currentSize.width > 0 && currentSize.height > 0,
            !hasCalledSetup
        else {
            return
        }

        if targetRenderTexture == nil {
            activePlayback = playbackForActiveCameras()
            resizeTargets(for: currentSize)
        }

        spawnCamera(in: app)
        hasCalledSetup = true
    }

    private func applyPendingSizeIfReady() {
        guard let resize = pendingResize, resizeClock() >= resize.readyAt else {
            return
        }

        pendingResize = nil
        applySize(resize.size, scaleFactor: resize.scaleFactor)
    }

    private func applySize(_ size: SizeInt, scaleFactor: Float) {
        navigation.resetSamples()
        spareSlots.removeAll()
        renderTexturePool.removeAll()
        layoutSize = size
        self.scaleFactor = scaleFactor
        lastNativeCameraFrame = nil
        // Layout normally precedes async scene setup. Wait for the game's
        // cameras before allocating an entire ring of full-resolution textures.
        if useSceneCameras, appWorlds == nil {
            currentSize = size
            return
        }
        activePlayback = playbackForActiveCameras()
        applyRenderSize(navigation.target(for: size, at: resizeClock()))
    }

    private func updatePlaybackAfterPublication() {
        let next = playbackForActiveCameras()
        // Go native immediately. Let a native image reach the screen and
        // confirm a stable perspective view before shrinking the pool again.
        // A 2D layer toggling every tick must never starve presentation.
        if next == nil, activePlayback != nil || lastNativeCameraFrame != nil {
            lastNativeCameraFrame = completedFrameCount
        } else if let lastNativeCameraFrame {
            guard completedFrameCount - lastNativeCameraFrame >= 2 else {
                return
            }
            self.lastNativeCameraFrame = nil
        }
        guard activePlayback != next else {
            return
        }
        let oldDensity = renderDensity
        activePlayback = next
        if oldDensity != renderDensity {
            // No layout change took place. Keep the just-published frame
            // available to capture until its replacement has actually rendered.
            let displayed = frontRenderTexture
            applyRenderSize(layoutSize)
            frontRenderTexture = displayed
        }
    }

    // A loaded instance or a level change can add a different camera. Check
    // the live set before reserving a surface, between simulation updates.
    private func playbackForActiveCameras() -> SceneViewPerspectivePlayback? {
        guard useSceneCameras, let world = appWorlds?.main,
              let playback = world.getResource(SceneViewPerspectivePlayback.self) else {
            return nil
        }
        var found = false
        for entity in world.performQuery(EntityQuery(where: .has(Camera.self))) {
            guard let camera = entity.components[Camera.self], camera.isActive else { continue }
            guard case .perspective = camera.projection, camera.pixelPerfect == nil, camera.temporalUpscaling == nil,
                  camera.rasterizationRateMap == nil, camera.postEffect == nil else {
                return nil
            }
            found = true
        }
        return found ? playback : nil
    }

    private var renderDensity: Float {
        min(scaleFactor, activePlayback?.maximumScale ?? scaleFactor)
    }

    private func resizeTargets(for requested: SizeInt) {
        // Only the texture's density changes. Layout, clipping and input use
        // the host scale. CameraSystem also reads the density on the texture.
        let density = renderDensity
        let ratio = density / scaleFactor
        let size = density == scaleFactor ? requested : SizeInt(
            width: max(1, Int((Float(requested.width) * ratio).rounded())),
            height: max(1, Int((Float(requested.height) * ratio).rounded()))
        )
        if Self.tracesInput {
            print("[viewport-latency]", Time.absolute, "resolution", size.width, size.height, "layout", layoutSize.width, layoutSize.height)
        }
        currentSize = size
        rebuildRenderTexturePool(size: size, scaleFactor: density)
    }

    private func applyRenderSize(_ size: SizeInt) {
        resizeTargets(for: size)
        if let entity = cameraEntity, let app = appWorlds {
            if let targetRenderTexture {
                updateCameraTarget(app: app, entity: entity, texture: targetRenderTexture)
            }
        } else {
            finalizeSetupIfReady()
        }
    }

    private func spawnCamera(in app: AppWorlds) {
        if useSceneCameras {
            if let texture = targetRenderTexture { makeCameraRenderTargetReady(texture) }
            return
        }
        guard let texture = targetRenderTexture else {
            return
        }

        let logicalSize = Size(
            width: Float(layoutSize.width) / scaleFactor,
            height: Float(layoutSize.height) / scaleFactor
        )
        let physicalSize = Size(
            width: Float(currentSize.width),
            height: Float(currentSize.height)
        )

        var camera = Camera(renderTarget: texture)
        camera.viewport.rect = Rect(origin: .zero, size: physicalSize)
        camera.logicalViewport.rect = Rect(origin: .zero, size: logicalSize)

        cameraEntity = app.main.spawn("SceneView_Camera") {
            camera
            GlobalViewUniform()
            VisibleEntities()
            Transform()
            Visibility.visible
            CameraRenderGraph(
                subgraphLabel: .main2D,
                inputSlot: Main2DRenderNode.InputNode.view
            )
        }
    }

    private func updateCameraTarget(app _: AppWorlds, entity: Entity, texture: RenderTexture) {
        let logicalSize = Size(
            width: Float(layoutSize.width) / scaleFactor,
            height: Float(layoutSize.height) / scaleFactor
        )
        let physicalSize = Size(
            width: Float(currentSize.width),
            height: Float(currentSize.height)
        )

        if var camera: Camera = entity.components[Camera.self] {
            if !useSceneCameras { camera.isActive = true }
            camera.renderTarget = .texture(AssetHandle(texture))
            camera.viewport.rect = Rect(origin: .zero, size: physicalSize)
            camera.logicalViewport.rect = Rect(origin: .zero, size: logicalSize)
            camera.projection.updateView(width: logicalSize.width, height: logicalSize.height)
            entity.components += camera
        }
    }

    private func makeCameraRenderTargetReady(_ texture: RenderTexture) {
        if useSceneCameras, let app = appWorlds {
            for entity in app.main.performQuery(EntityQuery(where: .has(Camera.self))) where entity.components[Camera.self]?.isActive == true {
                updateCameraTarget(app: app, entity: entity, texture: texture)
            }
            return
        }
        if let entity = cameraEntity, let app = appWorlds {
            updateCameraTarget(app: app, entity: entity, texture: texture)
        }
    }

    /// Steady state holds the front texture, `maxFramesInFlight` retired fronts that the window may
    /// still sample, and up to `maxFramesInFlight` frames on the GPU. A smaller pool leaves no free
    /// target while the previous frame renders, which skips the frame and serializes CPU and GPU.
    static var renderTexturePoolSize: Int {
        1 + 2 * max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
    }

    // Only pool idle slots. In-flight and still displayed surfaces retain their own lifetime.
    private var spareSlots: [RenderTexture] = []
    private var spareSize = SizeInt.zero

    private func rebuildRenderTexturePool(size: SizeInt, scaleFactor: Float) {
        let reused = hasEditingQuality && size == spareSize ? spareSlots : []
        spareSlots.removeAll()
        if hasEditingQuality, let old = renderTexturePool.first {
            spareSize = old.size
            spareSlots = renderTexturePool.filter { !isDisplayUnavailable($0) && $0 !== targetRenderTexture }
        }
        renderTexturePool = reused + (reused.count..<Self.renderTexturePoolSize)
            .map { index in
                let texture = RenderTexture(
                    size: size,
                    scaleFactor: scaleFactor,
                    format: .bgra8,
                    debugLabel: "SceneView_RenderTarget_\(index)"
                )
                texture.isSceneViewSurface = true
                texture.setRenderRetirementHandler { [weak self] texture in
                    if Self.tracesInput { print("[viewport-latency]", Time.absolute, "callback", ObjectIdentifier(texture)) }
                    Task { @MainActor in
                        self?.completeRenderTexture(texture)
                    }
                }
                return texture
            }
        pendingDisplayTargets.removeAll()
        retiredDisplayTargets.removeAll()
        nextRenderTextureIndex = 0
        frontRenderTexture = nil
        // Keep presenting the last completed frame (stretched) until the first frame at the new
        // size completes. Dropping it uncovers whatever is behind the viewport, which shows up
        // as a flash on every resize (window layout, panel toggles, Play start).
        if !(renderTexture is Texture2DProxy) {
            renderTexture = nil
            renderTextureDidChange?()
        }

        if let texture = nextAvailableRenderTexture() {
            setTargetRenderTexture(texture)
        }
    }

    private func setTargetRenderTexture(_ texture: RenderTexture) {
        targetRenderTexture = texture
    }

    @discardableResult
    private func publishRenderTextureIfReady() -> Bool {
        guard !pendingDisplayTargets.isEmpty else {
            return false
        }

        var didPublish = false
        var present: (@MainActor () -> Void)?
        var presentRenderedFrame: (@MainActor () -> Void)?
        while let firstTarget = pendingDisplayTargets.first,
            firstTarget.isCompleted {
            let completedTarget = pendingDisplayTargets.removeFirst()
            let previousFrontTexture = frontRenderTexture
            if let currentFront = frontRenderTexture,
                currentFront !== completedTarget.texture {
                retiredDisplayTargets.append(
                    RetiredDisplayTarget(
                        texture: currentFront,
                        remainingFrames: max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
                    )
                )
            }
            frontRenderTexture = completedTarget.texture
            present = completedTarget.present
            presentRenderedFrame = completedTarget.presentRenderedFrame
            if previousFrontTexture !== completedTarget.texture {
                didPublish = true
            }
            if queuesCompletedFrames || activePlayback != nil { break }
        }
        if didPublish {
            if hasEditingQuality { navigation.published(at: resizeClock()) }
            traceInput("publish", texture: frontRenderTexture)
            completedFrameCount += 1
            present?()
            presentRenderedFrame?()
            if let renderTexture = renderTexture as? Texture2DProxy,
                let frontRenderTexture {
                renderTexture.replaceSource(with: frontRenderTexture)
            } else if let frontRenderTexture {
                renderTexture = Texture2DProxy(source: frontRenderTexture)
                renderTextureDidChange?()
            }
            if let frontRenderTexture {
                onFrameRendered?(frontRenderTexture)
            }
            renderFrameDidChange?()
        }
        return didPublish
    }

    private func completeRenderTexture(_ texture: RenderTexture) {
        guard let index = pendingDisplayTargets.firstIndex(where: { $0.texture === texture }) else {
            return
        }

        traceInput("complete", texture: texture)
        pendingDisplayTargets[index].isCompleted = true
    }

    private func finishRenderSubmission(isCameraOutput: (RenderTexture) -> Bool) {
        // Scene navigation can replace every camera after a UI tick reserved a target.
        // That frame never renders the reservation; keeping it would block the FIFO forever.
        // Only check new reservations, preserving older targets whose GPU work is still in flight.
        pendingDisplayTargets.removeAll { pending in
            guard !pending.hasCheckedSubmission, !pending.isCompleted,
                !isCameraOutput(pending.texture) else { return false }
            // Hosts without camera extraction can drive completion themselves. Keep a target
            // that is still bound to an active scene camera in those worlds too.
            return appWorlds?.main.performQuery(EntityQuery(where: .has(Camera.self))).contains { entity in
                guard let camera = entity.components[Camera.self], camera.isActive,
                    case let .texture(handle) = camera.renderTarget else { return false }
                return handle.asset === pending.texture
            } != true
        }
        for index in pendingDisplayTargets.indices {
            pendingDisplayTargets[index].hasCheckedSubmission = true
        }
    }

    private func prepareNextRenderTarget() {
        if !useSceneCameras, frontRenderTexture != nil,
            appWorlds?.main.getResource(SceneViewFrameReuse.self)?.canReuse() == true {
            suspendCameraRendering()
            return
        }
        if let limit = activePlayback?.queueDepth ?? maximumPendingFrames, pendingDisplayTargets.count >= limit {
            suspendCameraRendering()
            return
        }
        if let targetRenderTexture,
            !isDisplayUnavailable(targetRenderTexture) {
            makeCameraRenderTargetReady(targetRenderTexture)
            scheduleForDisplay(targetRenderTexture)
            return
        }

        guard let texture = nextAvailableRenderTexture() else {
            suspendCameraRendering()
            return
        }

        setTargetRenderTexture(texture)
        makeCameraRenderTargetReady(texture)
        scheduleForDisplay(texture)
    }

    private func suspendCameraRendering() {
        // No target this tick. Extracting an empty view list would discard GI,
        // shadows and temporal history. The simulation still runs and handles input.
        appWorlds?.main.getRefResource(OffscreenRenderWorld.self).isWaitingForTarget = true
        if useSceneCameras, let app = appWorlds {
            // The embedded world's primary window has no surface. Preserve authored
            // activation while skipping frames until an offscreen target is available.
            for entity in app.main.performQuery(EntityQuery(where: .has(Camera.self))) {
                if var camera: Camera = entity.components[Camera.self] {
                    camera.renderTarget = .window(.primary)
                    entity.components += camera
                }
            }
            return
        }
        // Idle previews can stay here for many ticks. Avoid writing the same component every time.
        guard let cameraEntity, var camera: Camera = cameraEntity.components[Camera.self], camera.isActive else {
            return
        }

        camera.isActive = false
        cameraEntity.components += camera
    }

    private func scheduleForDisplay(_ texture: RenderTexture) {
        appWorlds?.main.getRefResource(OffscreenRenderWorld.self).isWaitingForTarget = false
        // Authored cameras may appear during the first startup scheduler. Do not leave
        // an unrendered target at the head of the presentation queue before they exist.
        if useSceneCameras,
            appWorlds?.main.performQuery(EntityQuery(where: .has(Camera.self))).contains(where: { $0.components[Camera.self]?.isActive == true }) != true {
            return
        }
        guard !pendingDisplayTargets.contains(where: { $0.texture === texture }) else {
            return
        }

        pendingDisplayTargets.append(PendingDisplayTarget(texture: texture, present: nil))
    }

    private func nextAvailableRenderTexture() -> RenderTexture? {
        guard !renderTexturePool.isEmpty else {
            return nil
        }

        let unavailable = Set(
            (pendingDisplayTargets.map { ObjectIdentifier($0.texture) })
                + retiredDisplayTargets.map { ObjectIdentifier($0.texture) }
                + [frontRenderTexture].compactMap { $0 }.map(ObjectIdentifier.init)
        )

        for offset in 0..<renderTexturePool.count {
            let index = (nextRenderTextureIndex + offset) % renderTexturePool.count
            let texture = renderTexturePool[index]
            guard !unavailable.contains(ObjectIdentifier(texture)) else {
                continue
            }

            nextRenderTextureIndex = (index + 1) % renderTexturePool.count
            return texture
        }

        return nil
    }

    private func isDisplayUnavailable(_ texture: RenderTexture) -> Bool {
        if let frontRenderTexture, frontRenderTexture === texture {
            return true
        }
        if pendingDisplayTargets.contains(where: { $0.texture === texture }) {
            return true
        }
        if retiredDisplayTargets.contains(where: { $0.texture === texture }) {
            return true
        }
        return false
    }

    private func ageRetiredDisplayTargets() {
        for index in retiredDisplayTargets.indices {
            retiredDisplayTargets[index].remainingFrames -= 1
        }
        retiredDisplayTargets.removeAll { $0.remainingFrames <= 0 }
    }

    private func buildAppWorlds() -> AppWorlds {
        let world = World(name: "SceneView")
        var app = AppWorlds(main: world)

        makeClosure(&app)
        MainSchedulerPlugin().setup(in: app)
        app.insertResource(OffscreenRenderWorld())
        app.insertResource(PrimaryWindowId(windowId: RID()))

        return app
    }

    private func configureContentScheduling(in app: AppWorlds) {
        let target = ContentUpdateTarget(coordinator: self)
        app.insertResource(target)
        app.addSystem(ContentUpdateSystem.self, on: .preUpdate)
        if prepareRenderedFrame != nil {
            app.prepareSceneViewFrame = { [weak self] world in
                self?.preparePendingRenderedFrame(world: world)
            }
        }
        guard let renderWorld = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }
        renderWorld.insertResource(target)
        if pipelinedRendering {
            renderWorld.insertResource(RenderPipelining(isEnabled: true))
        }
        if renderWorld.isUpdatePipelined {
            // A pipelined render world still renders frame N while this world reserves frame N+1's target,
            // so the check must use this world's cameras, not the render world's extracted ones.
            app.addSystem(PipelinedFrameSubmissionSystem.self, on: .postUpdate)
        } else {
            renderWorld.addSystem(FrameSubmissionSystem.self, on: .postUpdate)
        }
    }

    private func preparePendingRenderedFrame(world: World) {
        guard isRenderingEnabled, hasCalledSetup, !isShutdown,
              let prepareRenderedFrame, let texture = targetRenderTexture,
              let index = pendingDisplayTargets.firstIndex(where: { $0.texture === texture }),
              !pendingDisplayTargets[index].hasCheckedSubmission,
              pendingDisplayTargets[index].presentRenderedFrame == nil
        else {
            return
        }
        pendingDisplayTargets[index].presentRenderedFrame = prepareRenderedFrame(world, texture)
    }

    /// Main-world counterpart of ``FrameSubmissionSystem`` for pipelined rendering. A reservation counts as
    /// submitted when an active camera of this world targets it; the coordinator performs that check itself
    /// when the extracted-camera predicate reports no match.
    private struct PipelinedFrameSubmissionSystem: System {
        @Res<ContentUpdateTarget> private var target

        var queries: SystemQueries { SystemQueries(queries: [_target]) }

        init(world _: World) {}

        @MainActor
        func update(context _: UpdateContext) {
            target.coordinator?.finishRenderSubmission { _ in false }
        }
    }

    @MainActor
    private final class ContentUpdateTarget: Resource {
        weak var coordinator: SceneViewCoordinator?

        init(coordinator: SceneViewCoordinator) {
            self.coordinator = coordinator
        }
    }

    private struct FrameSubmissionSystem: System {
        @Query<Camera, RenderViewTarget> private var cameras
        @Res<ContentUpdateTarget> private var target

        var queries: SystemQueries { SystemQueries(queries: [_cameras, _target]) }

        init(world _: World) {}

        @MainActor
        func update(context _: UpdateContext) {
            target.coordinator?.finishRenderSubmission { texture in
                var isOutput = false
                cameras.forEach { camera, viewTarget in
                    if camera.isActive, viewTarget.outputTexture === texture { isOutput = true }
                }
                return isOutput
            }
        }
    }

    private struct ContentUpdateSystem: System {
        private let target: ContentUpdateTarget?
        let systemDependencies: [SystemDependency]

        // The client callback can mutate arbitrary components in this world.
        var queries: SystemQueries {
            SystemQueries(queries: [ExclusiveWorldAccess()])
        }

        init(world: World) {
            target = world.getResource(ContentUpdateTarget.self)
            let graph = world.schedulers.getScheduler(.preUpdate)?.systemGraph
            var dependencies: [SystemDependency] = []
            if graph?.containsSystem(InputEventParseSystem.self) == true {
                dependencies.append(.after(InputEventParseSystem.self))
            }
            if graph?.containsSystem(CameraSystem.self) == true {
                dependencies.append(.before(CameraSystem.self))
            }
            systemDependencies = dependencies
        }

        @MainActor
        func update(context: UpdateContext) async {
            target?.coordinator?.updateSceneContent(in: context.world)
        }
    }
}
