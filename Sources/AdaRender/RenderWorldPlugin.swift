//
//  WorldPlugin.swift
//  AdaEngine
//
//  Created by v.prusakov on 8/11/22.
//

import AdaApp
import AdaAssets
import AdaECS
import AdaUtils
import Foundation
import Logging
import Math

/// The plugin that sets up the render world.
public struct RenderWorldPlugin: Plugin, DeferredRenderSnapshotPlugin {
    public init() {}

    /// Setup the render world.
    /// - Parameter app: The app to setup the render world for.
    public func setup(in app: AppWorlds) {
        VisibleEntities.registerComponent()
        Visibility.registerComponent()
        NoFrustumCulling.registerComponent()
        BoundingComponent.registerComponent()
        Texture.registerTypes()

        let renderWorld = AppWorlds(main: World(name: "RenderWorld"))
        renderWorld.updateScheduler = .renderRunner
        renderWorld
            .insertResource(RenderGraph(label: "RenderWorld_Root"))
            .insertResource(RenderGraphDiagnostics())
            .insertResource(
                DefaultSchedulerOrder(order: [
                    .preUpdate,
                    .prepare,
                    .batching,
                    .update,
                    .render,
                    .postUpdate,
                ])
            )
        renderWorld.setExctractor(RenderWorldExctractor())
        renderWorld.main.setSchedulers([
            .startup,
            .extract,
            .preUpdate,
            .prepare,
            .batching,
            .update,
            .render,
            .postUpdate,
        ])

        do {
            try RenderEngine.setupRenderEngine()
        } catch {
            fatalError("Critical Error RenderWorldPlugin: \(error.localizedDescription)")
        }

        let renderDevice = unsafe RenderDeviceHandler(renderDevice: RenderEngine.shared.renderDevice)
        app.insertResource(renderDevice)

        unsafe renderWorld
            .insertResource(renderDevice)
            .insertResource(RenderEngineHandler(renderEngine: RenderEngine.shared))
            .insertResource(
                WindowSurfaces(
                    windows: [:],
                    allowsWindowRendering: app.main.getResource(OffscreenRenderWorld.self) == nil,
                    allowedWindowIDs: app.main.getResource(RenderWindowScope.self)?.windowIDs
                )
            )
            .addSystem(CreateWindowSurfacesSystem.self, on: .prepare)
            .addSystem(DefaultSchedulerRunner.self, on: .renderRunner)
            .addSystem(RenderSystem.self, on: .render)

        app.addSubworld(renderWorld, by: .renderWorld)
    }
}

public struct RenderDeviceHandler: Resource {
    public var renderDevice: RenderDevice

    public init(renderDevice: RenderDevice) {
        self.renderDevice = renderDevice
    }
}

public struct RenderEngineHandler: Resource {
    public var renderEngine: RenderEngine

    public init(renderEngine: RenderEngine) {
        self.renderEngine = renderEngine
    }
}

@PlainSystem
@_spi(Internal)
public struct RenderSystem {
    @Res<RenderGraph?>
    private var renderGraph

    @Res<WindowSurfaces>
    private var surfaces

    @Res<RenderDeviceHandler?>
    private var renderDevice

    @Res<RenderGraphDiagnostics?>
    private var renderGraphDiagnostics

    public init(world _: World) {}

    public func update(context: UpdateContext) async {
        renderGraph?.update(from: context.world)

        // We should capture drawables before we start async task.
        // Because we can have a situation when we start task, but main thread already cleared surfaces.
        let windows = surfaces.windows
        do {
            if RenderPipelining.isActive(in: context.world) {
                try await runPipelinedRenderGraph(in: context.world)
            } else {
                try await runRenderGraph(in: context.world)
            }
            for window in windows {
                try window.currentDrawable?.present()
            }
        } catch {
            assertionFailure("Failed to execute render graph \(error)")
        }
    }

    /// A pipelined render world executes off the shared `RenderGraphActor`, so a serial world's graph
    /// (for example the UI window) does not queue behind it. Its own updates never overlap: the parent
    /// waits for the previous update before extracting the next frame.
    @concurrent
    private func runPipelinedRenderGraph(in world: World) async throws {
        try await executeRenderGraph(in: world)
    }

    @RenderGraphActor
    @inline(__always)
    private func runRenderGraph(in world: World) async throws {
        try await executeRenderGraph(in: world)
    }

    @inline(__always)
    private func executeRenderGraph(
        in world: World
    ) async throws {
        guard
            let renderGraph,
            let renderDevice = renderDevice?.renderDevice
        else {
            return
        }
        let renderGraphExecutor = RenderGraphExecutor()
        try await renderGraphExecutor.execute(
            renderGraph,
            renderDevice: renderDevice,
            in: world,
            diagnostics: renderGraphDiagnostics
        )
    }
}

/// The extractor that extracts the main world to the render world.
struct RenderWorldExctractor: FrameDeferringWorldExtractor {
    @MainActor
    func needsUpdate(from main: World, to subworld: AppWorlds) -> Bool {
        if main.getResource(OffscreenRenderWorld.self)?.isWaitingForTarget == true {
            // The previous pipelined frame has joined. Preserve its camera caches
            // but advance material time together with the simulation.
            Self.advanceClock(from: main, to: subworld.main)
            return false
        }
        #if (os(macOS) || os(iOS)) && SAGA_METAL && canImport(SAGACompiler)
        return OnDemandRenderWorld.needsUpdate(from: main, to: subworld)
        #else
        return true
        #endif
    }

    func exctract(from mainWorld: World, to renderWorld: World) async {
        renderWorld.clear()
        renderWorld.insertResource(MainWorld(world: mainWorld))
        Self.extractPlaytestFrame(from: mainWorld, to: renderWorld)
        Self.advanceClock(from: mainWorld, to: renderWorld)
        if let primaryWindow = mainWorld.getResource(PrimaryWindowId.self) {
            renderWorld.insertResource(primaryWindow)
        } else {
            renderWorld.removeResource(PrimaryWindowId.self)
        }
        // The automatic path snapshots camera demand after simulation. Explicit updates use the usual main-world requests.
        let surfaces = renderWorld.getResource(WindowSurfaces.self)
        let frameRequests = surfaces?.automaticFrameRequests ?? mainWorld.getResource(WindowFrameRequests.self)
        surfaces?.automaticFrameRequests = nil
        if let frameRequests {
            renderWorld.insertResource(frameRequests)
        } else {
            renderWorld.removeResource(WindowFrameRequests.self)
        }
        await renderWorld.runScheduler(.extract)
        // A pipelined render world renders while the main world simulates the next frame.
        // Reading the main world after extraction would race, so the reference ends here.
        if RenderPipelining.isActive(in: renderWorld) {
            renderWorld.removeResource(MainWorld.self)
        }
    }

    private static func extractPlaytestFrame(from main: World, to render: World) {
        if let metrics = main.getResource(PlaytestRenderMetrics.self), metrics.isEnabled || metrics.recordsCameraOrder {
            for entity in main.performQuery(EntityQuery(where: .has(Camera.self))) {
                guard let camera = entity.components[Camera.self], camera.isActive,
                    case let .texture(handle) = camera.renderTarget,
                    let texture = handle.asset, texture.isSceneViewSurface else { continue }
                if let frame = metrics.beginFrame(for: texture) {
                    render.insertResource(frame)
                    return
                }
                break
            }
        }
        if render.getResource(PlaytestRenderMetrics.Frame.self) != nil {
            render.removeResource(PlaytestRenderMetrics.Frame.self)
        }
    }

    static func advanceClock(from main: World, to render: World) {
        if main.getResource(OffscreenRenderWorld.self)?.reusesSimulationTime == true {
            return
        }
        var clock = render.getResource(ShaderGraphClock.self) ?? ShaderGraphClock()
        clock.advance(delta: main.getResource(DeltaTime.self)?.deltaTime ?? 0)
        render.insertResource(clock)
    }
}

/// The resource that contains the main world.
package struct MainWorld: Resource {
    package var world: World

    package init(world: World) {
        self.world = world
    }
}

public struct WindowSurface: Sendable {
    public var swapchain: (any Swapchain)?
    public var currentDrawable: (any Drawable)?
}

public final class WindowSurfaces: Resource, @unchecked Sendable {
    public var windows: SparseSet<WindowRef, WindowSurface>
    var pendingFrameRequests = PendingWindowFrameRequests()
    var automaticFrameRequests: WindowFrameRequests?
    #if (os(macOS) || os(iOS)) && SAGA_METAL && canImport(SAGACompiler)
    let onDemand = OnDemandRenderWorld()
    #endif
    let allowsWindowRendering: Bool
    let allowedWindowIDs: Set<WindowID>?

    public convenience init(windows: SparseSet<WindowRef, WindowSurface>) {
        self.init(windows: windows, allowsWindowRendering: true)
    }

    init(windows: SparseSet<WindowRef, WindowSurface>, allowsWindowRendering: Bool, allowedWindowIDs: Set<WindowID>? = nil) {
        self.windows = windows
        self.allowsWindowRendering = allowsWindowRendering
        self.allowedWindowIDs = allowedWindowIDs
    }
}

@System
@_spi(Internal)
public func CreateWindowSurfaces(
    _ surfaces: ResMut<WindowSurfaces>,
    _ renderDevice: Res<RenderDeviceHandler>,
    _ renderInstance: Res<RenderEngineHandler>,
    _ primaryWindow: Res<PrimaryWindowId?>,
    _ frameRequests: Res<WindowFrameRequests?>,
    _ cameras: Query<Camera, CameraRenderGraph>,
    _ renderGraph: Res<RenderGraph?>
) async {
    surfaces.windows.removeAll()
    // Keep this system in the camera dependency graph, but never acquire host drawables offscreen.
    guard surfaces.wrappedValue.allowsWindowRendering else {
        return
    }
    let device = renderDevice.renderDevice
    let requests = frameRequests.wrappedValue
    surfaces.wrappedValue.pendingFrameRequests.include(requests)

    do {
        let renderWindows = try await renderInstance.renderEngine.getRenderWindows()
        surfaces.wrappedValue.pendingFrameRequests.retainWindows(renderWindows.windows.values.lazy.map { $0.0 })
        #if (os(macOS) || os(iOS)) && SAGA_METAL && canImport(SAGACompiler)
            let allowed = surfaces.wrappedValue.allowedWindowIDs
            let hasOneWindow = renderWindows.windows.values.lazy.filter { allowed?.contains($0.0) != false }.prefix(2).count == 1
            let primary = primaryWindow.wrappedValue?.windowId
            let graph = renderGraph.wrappedValue
            let hasCameraNode = graph?.nodes[.cameraRender]?.node is CameraRenderNode
            var fullWindowWriters: Set<WindowID> = []
            var historyReaders: Set<WindowID> = []
            cameras.forEach { camera, cameraGraph in
                guard camera.isActive, case let .window(ref) = camera.renderTarget else {
                    return
                }
                let id: WindowID?
                switch ref {
                case .primary: id = primary
                case let .windowId(windowID): id = windowID
                }
                guard let id else {
                    return
                }
                let viewport = camera.viewport.rect
                if hasCameraNode, (cameraGraph.subgraphLabel == .camera2D || cameraGraph.subgraphLabel == .camera3D),
                    graph?.getSubgraph(by: cameraGraph.subgraphLabel)?.allowsDeferredSnapshots == true,
                    viewport.width >= 1, viewport.height >= 1,
                    camera.windowViewport == nil, viewport.origin == .zero,
                    camera.postEffect == nil, !camera.clearFlags.contains(.loadExistingColor) {
                    fullWindowWriters.insert(id)
                } else {
                    historyReaders.insert(id)
                }
            }
        #endif
        for (windowId, _) in renderWindows.windows.values {
            if let allowed = surfaces.wrappedValue.allowedWindowIDs, !allowed.contains(windowId) {
                continue
            }
            guard surfaces.wrappedValue.pendingFrameRequests.shouldAcquireDrawable(for: windowId, requests: requests) else { continue }
            guard let swapchain = await device.createSwapchain(from: windowId) else {
                Logger(label: "org.adaengine.render")
                    .debug("Swapchain not enable for \(windowId)")
                continue
            }

            let ref: WindowRef =
                if primaryWindow.wrappedValue?.windowId == windowId {
                    .primary
                } else {
                    .windowId(windowId)
                }
            let drawable: (any Drawable)?
            #if (os(macOS) || os(iOS)) && SAGA_METAL && canImport(SAGACompiler)
                if let swapchain = swapchain as? SAGASwapchain {
                    // Draws that load the last frame must reuse its attachment.
                    let preservingColor = !fullWindowWriters.contains(windowId) || historyReaders.contains(windowId)
                    // In a multi-window world, keep a saturated window's request pending while peers draw.
                    if !swapchain.window.usesBufferedPresentation || hasOneWindow {
                        _ = await swapchain.window.pacePendingPresentation(preservingColor: preservingColor)
                    }
                    drawable = swapchain.getNextDrawable(preservingColor: preservingColor)
                } else {
                    drawable = swapchain.getNextDrawable(device)
                }
            #elseif SAGA_RENDER && SAGA_WEBGPU && canImport(SAGACompiler)
                // Let simulation overlap the previous frame, without acquiring a busy backbuffer.
                if let swapchain = swapchain as? SAGASwapchain {
                    _ = await swapchain.window.pacePendingPresentation()
                }
                drawable = swapchain.getNextDrawable(device)
            #elseif os(Windows) && SAGA_RENDER && SAGA_NATIVE && canImport(SAGACompiler)
                // A full presentation queue is temporary backpressure. Skipping
                // this camera would create a gap in the next frame's motion history.
                if ref == .primary,
                   renderWindows.windows.values.count == 1,
                   surfaces.wrappedValue.allowedWindowIDs == nil,
                   let window = (swapchain as? SAGASwapchain)?.window,
                   window.presentationMode == .uncapped {
                    _ = await window.pacePendingPresentation()
                }
                drawable = swapchain.getNextDrawable(device)
            #else
                drawable = swapchain.getNextDrawable(device)
            #endif
            if drawable != nil { surfaces.wrappedValue.pendingFrameRequests.didAcquireDrawable(for: windowId) }
            surfaces.windows[ref] = WindowSurface(
                swapchain: swapchain,
                currentDrawable: drawable
            )
        }
    } catch {
        Logger(label: "org.adaengine.AdaRender").error("\(error)")
    }
}

/// Limits a runtime's drawable acquisition to its own native windows.
/// Insert before building render plugins; other embedded panels keep their own frame loop.
public struct RenderWindowScope: Resource {
    public let windowIDs: Set<WindowID>
    public init(windowIDs: Set<WindowID>) { self.windowIDs = windowIDs }
}

/// Insert before building plugins to render only into textures, without presenting windows.
@_spi(Internal)
public struct OffscreenRenderWorld: Resource {
    package var isWaitingForTarget = false
    package var reusesSimulationTime = false

    public init() {}
}

public struct PrimaryWindowId: Resource {
    public var windowId: RID

    public init(windowId: RID) {
        self.windowId = windowId
    }
}

public struct RenderWindows: Resource {
    public var windows: SparseSet<WindowID, RenderWindow>

    public init(windows: SparseSet<WindowID, RenderWindow>) {
        self.windows = windows
    }
}

public struct RenderWindow: Sendable, Hashable {
    public var windowId: WindowID
    public var height: Int
    public var width: Int
    public var scaleFactor: Float

    public var physicalSize: Size {
        Size(
            width: Float(width) * scaleFactor,
            height: Float(height) * scaleFactor
        )
    }

    public var logicalSize: SizeInt {
        SizeInt(width: width, height: height)
    }

    public init(windowId: WindowID, height: Int, width: Int, scaleFactor: Float) {
        self.windowId = windowId
        self.height = height
        self.width = width
        self.scaleFactor = scaleFactor
    }
}

extension SchedulerName {
    /// The render scheduler.
    public static let renderRunner = SchedulerName(rawValue: "RenderWorld_RenderRunner")

    public static let prepare = SchedulerName(rawValue: "RenderWorld_Prepare")
    public static let batching = SchedulerName(rawValue: "RenderWorld_Batching")
    public static let render = SchedulerName(rawValue: "RenderWorld_Render")
    public static let extract = SchedulerName(rawValue: "RenderWorld_Extract")
}

extension AppWorldName {
    /// The render world that will render the scene.
    public static let renderWorld = AppWorldName(rawValue: "RenderWorld")
}
