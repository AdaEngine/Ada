@_spi(AdaEngine) @testable import AdaEngine
@_spi(Internal) @testable import AdaRender
import Testing

@MainActor
struct SceneViewTests {
    @Test
    func editingQualityResetsWhenLeaving3D() {
        var navigation = SceneViewNavigationResolution()
        let full = SizeInt(width: 1919, height: 1079)
        let now = ContinuousClock.now
        navigation.configure(.init(mode: .performance))
        #expect(navigation.target(for: full, at: now) == SizeInt(width: 1439, height: 809))
        navigation.configure(nil)
        #expect(navigation.target(for: full, at: now) == full)
        let quality = SceneViewQualitySource { nil }
        #expect(quality.read(aspect: 1.5) == nil)
        #expect(quality.current.quality == nil)
        #expect(quality.current.aspect == 1.5)
    }

    @Test
    func warmEditingTextureRetainsMipChain() throws {
        let image = AdaRender.Image(width: 256, height: 192, color: .white)
        let bytes = try image.pngData()
        var settings = TextureImportSettings()
        settings.purpose = .data
        settings.generateMipmaps = true
        let source = try #require(ProgressiveTexture(source: bytes, settings: settings))
        _ = try source.initial()
        let warm = try source.initial()
        #expect(warm.needsRefinement)
        #expect(warm.data.descriptor.width == 128)
        #expect(warm.data.descriptor.height == 96)
        #expect(warm.data.faces.first?.last?.width == 1)
        let full = try source.refined()
        #expect(full.descriptor.width == 256)
        #expect(full.faces.first?[1].data == warm.data.faces.first?.first?.data)
        settings.generateMipmaps = false
        #expect(ProgressiveTexture(source: bytes, settings: settings) == nil)
    }

    @Test
    func coarseGridKeepsBorderVerticesAndWinding() throws {
        let patch = try #require(TerrainGridDetail(columns: 2..<19, rows: 4..<18, stride: 24))
        let indices = patch.indices(coarse: true)
        #expect(indices.count < patch.indices(coarse: false).count)
        let vertices = Set(indices.map(Int.init))
        for x in 2...19 {
            #expect(vertices.contains(24 * 4 + x))
            #expect(vertices.contains(24 * 18 + x))
        }
        var area = 0
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[offset])
            let b = Int(indices[offset + 1])
            let c = Int(indices[offset + 2])
            let twice = (b / 24 - a / 24) * (c % 24 - a % 24) - (b % 24 - a % 24) * (c / 24 - a / 24)
            #expect(twice > 0)
            area += twice
        }
        #expect(area == 17 * 14 * 2)
    }

    @Test
    func editingQualityReservesHeadroomForSlowFrames() {
        let full = SizeInt(width: 2402, height: 1863)
        var navigation = SceneViewNavigationResolution()
        navigation.configure(.init())
        var now = ContinuousClock.now
        navigation.recordMovement(at: now)
        #expect(navigation.target(for: full, at: now) == full)
        // The mean is under budget but one in six frames misses 60 Hz.
        for index in 0..<72 {
            now += .milliseconds(index.isMultiple(of: 6) ? 24 : 13)
            navigation.recordMovement(at: now)
            navigation.published(at: now)
            let size = navigation.target(for: full, at: now)
            if index < 12 { #expect(size == full) }
        }
        let preview = navigation.target(for: full, at: now)
        #expect(preview.width <= 1802)
        #expect(preview.width >= 1201)
        #expect(navigation.target(for: full, at: now + .seconds(1)) == full)
    }

    @Test
    func editingQualityRestoresUnhelpfulReductions() {
        let full = SizeInt(width: 2402, height: 1863)
        var navigation = SceneViewNavigationResolution()
        var now = ContinuousClock.now
        navigation.configure(.init())
        func publish(_ count: Int, _ delta: Duration) -> SizeInt {
            for _ in 0..<count {
                now += delta
                navigation.recordMovement(at: now)
                _ = navigation.target(for: full, at: now)
                navigation.published(at: now)
            }
            return navigation.target(for: full, at: now)
        }
        #expect(publish(150, .microseconds(16667)) == full)
        #expect(publish(54, .milliseconds(23)).width < full.width)
        #expect(publish(95, .milliseconds(23)) == full)
    }

    @Test
    func editingQualityTracksPublishedFramesAndRecovers() {
        let full = SizeInt(width: 1920, height: 1080)
        var navigation = SceneViewNavigationResolution()
        var now = ContinuousClock.now
        navigation.configure(.init(mode: .auto, target: 60))
        for _ in 0..<54 {
            navigation.recordMovement(at: now)
            navigation.published(at: now)
            _ = navigation.target(for: full, at: now)
            now += .milliseconds(25)
        }
        let moving = navigation.target(for: full, at: now)
        #expect(moving.width < full.width)
        #expect(moving.width >= 960)
        #expect(navigation.target(for: full, at: now + .seconds(1)) == full)
        navigation.configure(.init(mode: .performance, target: 120))
        #expect(navigation.target(for: full, at: now).width == 1440)
        navigation.configure(.init(mode: .cinematic, target: 120))
        #expect(navigation.target(for: full, at: now) == full)
    }

    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneViewTests")))
        }
    }

    @Test
    func navigationResolutionKeepsCameraCutsSharpAndRestoresAfterMotion() {
        var navigation = SceneViewNavigationResolution()
        let start = ContinuousClock.now
        let full = SizeInt(width: 2568, height: 1863)
        navigation.recordMovement(at: start)
        #expect(navigation.target(for: full, at: start) == full)
        let next = start.advanced(by: .seconds(1))
        navigation.recordMovement(at: next)
        #expect(navigation.target(for: full, at: next) == full)

        let moving = next.advanced(by: .milliseconds(50))
        navigation.recordMovement(at: moving)
        let preview = navigation.target(for: full, at: moving)
        #expect(preview.width * preview.height < 1_605_000)
        #expect(abs(preview.width * full.height - preview.height * full.width) < full.width)
        #expect(navigation.target(for: [1280, 720], at: moving) == [1280, 720])
        #expect(navigation.target(for: full, at: moving.advanced(by: .milliseconds(400))) == preview)
        #expect(navigation.target(for: full, at: moving.advanced(by: .milliseconds(450))) == full)
        #expect(!navigation.reduced)
    }

    @Test
    func initializersCompile() {
        let sceneView = SceneView(
            make: { _ in },
            updateContent: { _, _ in }
        )
        _ = sceneView

        let sceneViewWithPlaceholder = SceneView(
            make: { _ in },
            updateContent: { _, _ in },
            placeholder: {
                Text("Loading")
            }
        )
        _ = sceneViewWithPlaceholder
    }

    @Test
    func makeRunsOnceBeforeUpdateContent() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless

        var makeCallCount = 0
        var makeSawScheduler: SchedulerName?
        var madeWorld: World?
        var updateCallCount = 0
        var updateReceivedMadeWorld = false

        let coordinator = SceneViewCoordinator(
            make: { app in
                makeCallCount += 1
                makeSawScheduler = app.updateScheduler
                madeWorld = app.main
                app.addPlugin(RenderWorldPlugin())
            },
            updateContent: { world, _ in
                updateCallCount += 1
                updateReceivedMadeWorld = world === madeWorld
            }
        )

        coordinator.bootstrapIfNeeded()

        for _ in 0..<500 {
            if coordinator.appWorlds != nil {
                break
            }
            await Task.yield()
        }

        _ = try #require(coordinator.appWorlds)
        coordinator.updateSize(SizeInt(width: 16, height: 16), scaleFactor: 1)
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        coordinator.shutdown()

        #expect(makeCallCount == 1)
        #expect(makeSawScheduler == nil)
        #expect(updateCallCount == 1)
        #expect(updateReceivedMadeWorld)
    }

    @Test
    func sceneViewDoesNotAcquireHostWindow() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless
        let coordinator = SceneViewCoordinator(
            make: { app in
                app.addPlugin(TransformPlugin())
                app.addPlugin(RenderWorldPlugin())
                app.addPlugin(CameraPlugin())
            },
            updateContent: { _, _ in }
        )
        defer { coordinator.shutdown() }
        coordinator.bootstrapIfNeeded()
        for _ in 0..<500 where coordinator.appWorlds == nil {
            await Task.yield()
        }

        let app = try #require(coordinator.appWorlds)
        let engine = try #require(unsafe RenderEngine.shared)
        let hostWindowID = RID()
        try engine.createWindow(hostWindowID, for: SceneViewTestSurface(), size: SizeInt(width: 16, height: 16))
        defer { try? engine.destroyWindow(hostWindowID) }

        coordinator.updateSize(SizeInt(width: 16, height: 16), scaleFactor: 1)
        try await app.update()

        let renderWorld = try #require(app.getSubworldBuilder(by: .renderWorld))
        let surfaces = try #require(renderWorld.main.getResource(WindowSurfaces.self))
        #expect(surfaces.windows.isEmpty)
        #expect(sceneViewCamera(in: app.main) != nil)
        #expect(try engine.getRenderWindows().windows.firstValue(for: hostWindowID) != nil)
    }

    @Test
    func contentCameraMotionReachesFramePresentationInSameUpdate() async throws {
        let transform = Transform(position: [3, 2, 1])
        var previewCamera: Entity?
        var capturedPose: GlobalTransform?
        let coordinator = SceneViewCoordinator(
            make: { app in
                app.addPlugin(TransformPlugin())
                app.addPlugin(CameraPlugin())
            },
            updateContent: { world, _ in
                previewCamera = world.getEntities().first { $0.name == "SceneView_Camera" }
                if let previewCamera { previewCamera.components += transform }
            },
            prepareFramePresentation: {
                capturedPose = previewCamera?.components[GlobalTransform.self]
                return {}
            }
        )
        defer { coordinator.shutdown() }
        coordinator.bootstrapIfNeeded()
        for _ in 0..<500 where coordinator.appWorlds == nil { await Task.yield() }
        _ = try #require(coordinator.appWorlds)
        coordinator.updateSize(SizeInt(width: 16, height: 16), scaleFactor: 1)
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        #expect(capturedPose?.matrix == transform.matrix)
        let uniform = try #require(previewCamera?.components[GlobalViewUniform.self])
        #expect(uniform.viewMatrix == transform.matrix.inverse)
    }

    @Test(arguments: [nil as Int?, 1, 2])
    func pendingRenderTarget_isNotSubmittedAgain(maximumPendingFrames: Int?) async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless

        let coordinator = SceneViewCoordinator(
            make: { app in
                let render = AppWorlds(main: World(name: "Render"))
                MainSchedulerPlugin().setup(in: render)
                app.addSubworld(render, by: .renderWorld)
            },
            updateContent: { _, _ in },
            maximumPendingFrames: maximumPendingFrames
        )
        defer { coordinator.shutdown() }

        coordinator.bootstrapIfNeeded()
        for _ in 0..<500 {
            if coordinator.appWorlds != nil {
                break
            }
            await Task.yield()
        }

        let appWorlds = try #require(coordinator.appWorlds)
        coordinator.updateSize(SizeInt(width: 16, height: 16), scaleFactor: 1)

        let capacity = maximumPendingFrames ?? SceneViewCoordinator.renderTexturePoolSize
        var submittedTargets = Set<ObjectIdentifier>()
        var oldestTarget: RenderTexture?
        for _ in 0..<capacity {
            coordinator.tick(0.016)
            for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
            let camera = try #require(sceneViewCamera(in: appWorlds.main))
            guard case let .texture(handle) = camera.renderTarget else {
                Issue.record("SceneView camera must render into a texture.")
                break
            }
            let target = try #require(handle.asset)
            if oldestTarget == nil { oldestTarget = target }
            submittedTargets.insert(ObjectIdentifier(target))
            #expect(camera.isActive)
        }

        #expect(submittedTargets.count == capacity)

        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        let exhaustedCamera = try #require(sceneViewCamera(in: appWorlds.main))
        #expect(!exhaustedCamera.isActive)
        let render = try #require(appWorlds.getSubworldBuilder(by: .renderWorld))
        // Extraction waits for a display target. Simulation and material time
        // continue even if several host updates pass before the GPU completes.
        let extractor = RenderWorldExctractor()
        appWorlds.main.insertResource(DeltaTime(deltaTime: 0.125))
        let start = render.main.getResource(ShaderGraphClock.self)?.elapsed ?? 0
        for _ in 0..<2 {
            #expect(!extractor.needsUpdate(from: appWorlds.main, to: render))
        }
        #expect(render.main.getResource(ShaderGraphClock.self)?.elapsed == start + 0.25)
        #expect(!render.isHostedUpdateSuspended)
        #expect(!appWorlds.isHostedUpdateSuspended)

        if maximumPendingFrames != nil {
            try #require(oldestTarget).notifyRenderCompleted()
            for _ in 0..<50 { await Task.yield() }
            coordinator.tick(0.016)
            for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
            let resumedCamera = try #require(sceneViewCamera(in: appWorlds.main))
            #expect(resumedCamera.isActive)
            #expect(extractor.needsUpdate(from: appWorlds.main, to: render))
            #expect(!render.isHostedUpdateSuspended)
            #expect(coordinator.completedFrameTexture === oldestTarget)
        }
    }

    @Test(arguments: [false, true])
    func completedRenderTargets_keepStableDisplayTextureIdentity(queued: Bool) async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless

        var completedFrames: [ObjectIdentifier] = []
        var preparedFrame = 0
        var presentedFrame = 0
        var presentedFrames: [Int] = []
        let coordinator = SceneViewCoordinator(
            make: { _ in },
            updateContent: { _, _ in },
            onFrameRendered: {
                completedFrames.append(ObjectIdentifier($0))
                presentedFrames.append(presentedFrame)
            },
            prepareFramePresentation: {
                preparedFrame += 1
                let snapshot = preparedFrame
                return { presentedFrame = snapshot }
            },
            maximumPendingFrames: queued ? 2 : nil,
            queuesCompletedFrames: queued
        )
        var displayTextureChangeCount = 0
        coordinator.renderTextureDidChange = {
            displayTextureChangeCount += 1
        }

        coordinator.bootstrapIfNeeded()
        for _ in 0..<500 {
            if coordinator.appWorlds != nil {
                break
            }
            await Task.yield()
        }

        let appWorlds = try #require(coordinator.appWorlds)
        coordinator.updateSize(SizeInt(width: 16, height: 16), scaleFactor: 1)
        displayTextureChangeCount = 0

        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        let firstCamera = try #require(sceneViewCamera(in: appWorlds.main))
        guard case let .texture(firstHandle) = firstCamera.renderTarget else {
            Issue.record("SceneView camera must render into a RenderTexture.")
            return
        }
        let firstTarget = try #require(firstHandle.asset)
        #expect(completedFrames.isEmpty)
        firstTarget.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        #expect(coordinator.renderTexture == nil)
        #expect(presentedFrame == 0)
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }

        let stableDisplayTexture = try #require(coordinator.renderTexture)
        let displayIdentity = ObjectIdentifier(stableDisplayTexture)
        let firstBackingIdentity = ObjectIdentifier(stableDisplayTexture.gpuTexture)
        #expect(displayTextureChangeCount == 1)
        #expect(completedFrames == [ObjectIdentifier(firstTarget)])
        #expect(presentedFrames == [1])

        let secondCamera = try #require(sceneViewCamera(in: appWorlds.main))
        guard case let .texture(secondHandle) = secondCamera.renderTarget else {
            Issue.record("SceneView camera must rotate to another RenderTexture.")
            return
        }
        let secondTarget = try #require(secondHandle.asset)
        #expect(secondTarget !== firstTarget)
        secondTarget.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        #expect(ObjectIdentifier(stableDisplayTexture.gpuTexture) == firstBackingIdentity)
        #expect(presentedFrames == [1])
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }

        #expect(ObjectIdentifier(try #require(coordinator.renderTexture)) == displayIdentity)
        #expect(ObjectIdentifier(stableDisplayTexture.gpuTexture) != firstBackingIdentity)
        #expect(displayTextureChangeCount == 1)
        #expect(completedFrames == [ObjectIdentifier(firstTarget), ObjectIdentifier(secondTarget)])
        #expect(presentedFrames == [1, 2])

        // A later completion must wait for the earlier one. At a tick boundary
        // publish one frame in FIFO mode or the newest contiguous frame otherwise.
        let thirdCamera = try #require(sceneViewCamera(in: appWorlds.main))
        guard case let .texture(thirdHandle) = thirdCamera.renderTarget else {
            Issue.record("Expected a render target for the third frame.")
            return
        }
        let thirdTarget = try #require(thirdHandle.asset)
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        let fourthCamera = try #require(sceneViewCamera(in: appWorlds.main))
        guard case let .texture(fourthHandle) = fourthCamera.renderTarget else {
            Issue.record("Expected a render target for the fourth frame.")
            return
        }
        let fourthTarget = try #require(fourthHandle.asset)
        #expect(thirdTarget !== fourthTarget)
        fourthTarget.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        #expect(presentedFrames == [1, 2])
        thirdTarget.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        #expect(presentedFrames == [1, 2])
        coordinator.tick(0.016)
        for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        if queued {
            #expect(presentedFrames == [1, 2, 3])
            #expect(completedFrames.last == ObjectIdentifier(thirdTarget))
            coordinator.tick(0.016)
            for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        }
        #expect(presentedFrames == (queued ? [1, 2, 3, 4] : [1, 2, 4]))
        #expect(completedFrames.last == ObjectIdentifier(fourthTarget))
        coordinator.shutdown()
        secondTarget.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        #expect(completedFrames.count == (queued ? 4 : 3))
    }

    @Test
    func perspectivePlaybackFollowsLiveCamerasAndPreservesPoints() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless
        let coordinator = SceneViewCoordinator(
            useSceneCameras: true,
            make: { app in
                app.main.insertResource(SceneViewPerspectivePlayback(maximumScale: 1.5, queueDepth: 2))
                var camera = Camera()
                camera.projection = .perspective(PerspectiveProjection())
                app.main.spawn("Flight") { camera }
            },
            updateContent: { _, _ in }
        )
        defer { coordinator.shutdown() }
        // Layout requests pixels immediately, before the async bootstrap has
        // installed the game cameras or their playback budget.
        var targetChanges = 0
        coordinator.renderTextureDidChange = { targetChanges += 1 }
        coordinator.bootstrapIfNeeded()
        coordinator.updateSize(SizeInt(width: 1206, height: 2256), scaleFactor: 3)
        #expect(targetChanges == 0)
        for _ in 0..<5000 where coordinator.appWorlds == nil { await Task.yield() }
        let world = try #require(coordinator.appWorlds?.main)
        let flight = try #require(world.getEntities().first { $0.name == "Flight" })
        let initialCamera = try #require(flight.components[Camera.self])
        guard case let .texture(initial) = initialCamera.renderTarget else {
            Issue.record("The first camera should already have its render target.")
            return
        }
        #expect(initial.asset?.size == SizeInt(width: 603, height: 1128))

        func checkFrame(scale: Float) async throws {
            coordinator.tick(0.016)
            for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
            let camera = try #require(flight.components[Camera.self])
            guard case let .texture(handle) = camera.renderTarget else {
                Issue.record("Expected an active scene camera to target the viewport.")
                return
            }
            let texture = try #require(handle.asset)
            #expect(texture.scaleFactor == scale)
            #expect(texture.size == SizeInt(width: Int(402 * scale), height: Int(752 * scale)))
            #expect(camera.logicalViewport.rect.size == Size(width: 402, height: 752))
            texture.notifyRenderCompleted()
            for _ in 0..<50 { await Task.yield() }
        }
        try await checkFrame(scale: 1.5)
        let nested = world.spawn("Nested 2D") { Camera() }
        world.flush()
        try await checkFrame(scale: 3)
        #expect(coordinator.completedFrameCount == 1)
        #expect(coordinator.completedFrameTexture === initial.asset)
        // A camera toggled by gameplay must not discard the only completed
        // image every frame or force repeated reallocations of the pool.
        for index in 0..<6 {
            nested.components[Camera.self]?.isActive = index % 2 == 1
            try await checkFrame(scale: 3)
            #expect(coordinator.completedFrameCount == index + 2)
        }
        nested.components[Camera.self]?.isActive = false
        try await checkFrame(scale: 3)
        try await checkFrame(scale: 1.5)
        flight.components[Camera.self]?.pixelPerfect = PixelPerfectSettings(resolution: [320, 180])
        try await checkFrame(scale: 3)
        flight.components[Camera.self]?.pixelPerfect = nil
        flight.components[Camera.self]?.projection = .orthographic(OrthographicProjection())
        try await checkFrame(scale: 3)
        flight.components[Camera.self]?.projection = .perspective(PerspectiveProjection())
        try await checkFrame(scale: 3)
        try await checkFrame(scale: 1.5)
        #expect(coordinator.completedFrameCount == 13)
        #expect(coordinator.completedFrameTexture?.scaleFactor == 3)
    }

    @Test
    func oversizedViewportSize_isIgnoredUntilValidSizeArrives() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .headless

        let coordinator = SceneViewCoordinator(
            make: { _ in },
            updateContent: { _, _ in }
        )

        coordinator.updateSize(SizeInt(width: 475_659, height: 512), scaleFactor: 2)
        coordinator.bootstrapIfNeeded()
        for _ in 0..<500 {
            if coordinator.appWorlds != nil {
                break
            }
            await Task.yield()
        }

        let appWorlds = try #require(coordinator.appWorlds)
        #expect(sceneViewCamera(in: appWorlds.main) == nil)

        coordinator.updateSize(SizeInt(width: 800, height: 600), scaleFactor: 2)
        #expect(sceneViewCamera(in: appWorlds.main) != nil)
        coordinator.shutdown()
    }

    @Test
    func idlePreviewReusesOnlyCompletedFramesAndKeepsUpdating() async throws {
        var idle = true
        var updates = 0
        var now = ContinuousClock.now
        let coordinator = SceneViewCoordinator(
            make: { app in
                app.main.insertResource(SceneViewFrameReuse { idle })
            },
            updateContent: { _, _ in updates += 1 },
            resizeClock: { now }
        )
        coordinator.bootstrapIfNeeded()
        defer { coordinator.shutdown() }
        for _ in 0..<5000 where coordinator.appWorlds == nil { await Task.yield() }
        let world = try #require(coordinator.appWorlds?.main)
        func tick() async {
            coordinator.tick(0.016)
            for _ in 0..<5000 where coordinator.standaloneTickInFlight { await Task.yield() }
        }
        coordinator.updateSize([16, 16], scaleFactor: 1)
        await tick()
        let camera = try #require(sceneViewCamera(in: world))
        #expect(camera.isActive)
        guard case let .texture(handle) = camera.renderTarget else {
            Issue.record("A new viewport needs its first frame.")
            return
        }
        let target = try #require(handle.asset)
        target.notifyRenderCompleted()
        for _ in 0..<50 { await Task.yield() }
        await tick()
        await tick()
        #expect(coordinator.completedFrameTexture === target)
        #expect(sceneViewCamera(in: world)?.isActive == false)
        #expect(updates == 3)
        idle = false
        await tick()
        #expect(sceneViewCamera(in: world)?.isActive == true)
        idle = true
        coordinator.updateSize([24, 16], scaleFactor: 1)
        now = now.advanced(by: .seconds(1))
        await tick()
        #expect(sceneViewCamera(in: world)?.isActive == true)
        #expect(coordinator.completedFrameTexture == nil)
    }

    private func sceneViewCamera(in world: World) -> Camera? {
        for entity in world.getEntities() {
            if let camera: Camera = entity.components[Camera.self] {
                return camera
            }
        }
        return nil
    }
}

@MainActor
private struct SceneViewTestSurface: RenderSurface {
    var scaleFactor: Float { 1 }
    var prefferedPixelFormat: PixelFormat { .bgra8 }
}
