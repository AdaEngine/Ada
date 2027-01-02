import AdaApp
import AdaCorePipelines
import AdaECS
import AdaInput
@_spi(Internal) import AdaRender
import AdaUI
import AdaUtils
import Dispatch
import Foundation
import Math
import Synchronization

private final class Retirements: Sendable {
    private let slots = DispatchSemaphore(value: 4)
    private let group = DispatchGroup()
    private let succeeded = Mutex(true)

    func begin() throws {
        guard slots.wait(timeout: .now() + 30) == .success else { throw Failure("GPU queue stalled") }
        group.enter()
    }

    func finish(_ success: Bool) {
        if !success { succeeded.withLock { $0 = false } }
        slots.signal()
        group.leave()
    }

    func drain() throws {
        guard group.wait(timeout: .now() + 30) == .success, succeeded.withLock({ $0 }) else {
            throw Failure("GPU retirement failed or timed out")
        }
    }
}

@MainActor
final class Renderer {
    private let device: any RenderDevice
    private let queue: any CommandQueue
    private let app: AppWorlds
    private let world: World
    private let view: Entity
    private let retirements = Retirements()
    private var target: RenderTexture
    private var size = Size(width: 1728, height: 1080)
    private(set) var submissions = 0

    init() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        guard unsafe RenderEngine.shared.type == .saga else { throw Failure("SAGA unavailable") }
        device = unsafe RenderEngine.shared.renderDevice
        queue = device.createCommandQueue()
        app = AppWorlds(main: World(name: "Realistic UI"))
        app.insertResource(OffscreenRenderWorld())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(CameraPlugin())
            .addPlugin(ViewportUIOverlayPlugin())
        try await app.build()
        guard let render = app.getSubworldBuilder(by: .renderWorld) else { throw Failure("No render world") }
        world = render.main
        RenderViewTarget.registerComponent()
        target = RenderTexture(size: [1728, 1080], scaleFactor: 1, format: .bgra8)
        var component = RenderViewTarget()
        component.mainTexture = target
        view = world.spawn { component }
    }

    func draw(_ host: UIContainerView<Workspace>) async throws {
        host.layoutIfNeeded()
        host.update(0)
        let bounds = host.bounds
        if size != bounds.size {
            size = bounds.size
            target = RenderTexture(size: [Int(size.width), Int(size.height)], scaleFactor: 1, format: .bgra8)
            var component = RenderViewTarget()
            component.mainTexture = target
            world.insert(component, for: view.id)
        }
        let context = UIGraphicsContext()
        host.draw(in: bounds, with: context)
        context.commitDraw()
        world.getRefResource(PendingUIGraphicsContext.self).graphicContexts = [context]
        world.getRefResource(UIRenderBuildState.self).needsRebuild = true
        await world.runScheduler(.update)
        guard let items = world.getResource(RenderItems<UITransparentRenderItem>.self)?.items, !items.isEmpty else {
            throw Failure("No UI draw items")
        }

        let command = queue.makeCommandBuffer()
        let pass = command.beginRenderPass(.init(colorAttachments: [
            .init(texture: target, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        pass.setViewport(bounds)
        let projection = Transform3D.createUIProjection(width: size.width, height: size.height)
        let uniform = GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection)
        pass.setVertexBuffer(uniform, slot: GlobalBufferIndex.viewUniform)
        let drawPass = UIDrawPass()
        for item in items {
            pass.setScissorRect(bounds)
            try drawPass.render(with: pass, world: world, view: view, item: item)
        }
        pass.endRenderPass()
        guard let retained = command as? any CommandBufferWithDeferredRetention else {
            throw Failure("Renderer cannot retain in-flight geometry")
        }
        try retirements.begin()
        retained.retainUntilRetired(items)
        command.observeSubmissionResult { [retirements] in retirements.finish($0) }
        command.commit()
        submissions += 1
    }

    func drain() throws { try retirements.drain() }

    func capture(to url: URL) async throws {
        guard let image = try await device.readImage(from: target) else { throw Failure("Missing readback") }
        try image.writePNG(to: url)
    }

    func inspect(_ host: UIContainerView<Workspace>, capture: URL?, popup: Bool) async throws {
        try drain()
        guard let items = world.getResource(RenderItems<UITransparentRenderItem>.self)?.items else {
            throw Failure("Missing geometry")
        }
        let glyphs = items.reduce(0) { $0 + $1.drawData.glyphIndexBuffer.count / 6 }
        let quads = items.reduce(0) { $0 + $1.drawData.quadIndexBuffer.count / 6 }
        print("AdaUI glyphs=\(glyphs) quads=\(quads) items=\(items.count)")
        if let capture { try await self.capture(to: capture) }
        guard glyphs > 4000, quads > 150 else { throw Failure("Incomplete UI geometry") }
        let widths: [(String, Float)] = [("project", 280), ("pane-0", 514), ("pane-1", 514), ("chat", 420)]
        var origin: Float = 0
        for (key, width) in widths {
            let frame = try host.uiNode(matching: .accessibilityIdentifier(key)).absoluteFrame
            guard abs(frame.width - width) < 1, abs(frame.minX - origin) < 1,
                  abs(frame.height - 1016) < 1, abs(frame.minY - 34) < 1 else {
                throw Failure("Incorrect \(key) frame: \(frame)")
            }
            origin += width
        }
        if popup {
            let frame = try host.uiNode(matching: .accessibilityIdentifier("completions")).absoluteFrame
            guard abs(frame.width - 420) < 1, frame.height >= 192 else { throw Failure("Incorrect popup \(frame)") }
        }
    }
}

@MainActor
final class Sample {
    let state: Session
    let revisions = Revisions()
    let host: UIContainerView<Workspace>

    init(_ state: Session) {
        self.state = state
        host = UIContainerView(rootView: Workspace(state: state, revisions: revisions))
        resize()
    }

    func resize() {
        host.frame = Rect(x: 0, y: 0, width: state.width, height: state.height)
        host.bounds.size = host.frame.size
    }

    func perform() {
        state.advance()
        switch state.scenario {
        case .resize, .refresh, .zoom:
            if state.scenario == .resize { resize() }
            host.updateRootView(Workspace(state: state, revisions: revisions))
        case .hover:
            let event = MouseEvent(
                window: .empty,
                button: .none,
                mousePosition: state.point,
                phase: .changed,
                modifierKeys: [],
                time: Float(state.step) / 120
            )
            host.onMouseEvent(event)
        case .navigate: revisions.project?.wrappedValue += 1
        case .stream: revisions.chat?.wrappedValue += 1
        case .typing:
            withTransaction(Transaction()) {
                revisions.editor?.wrappedValue += 1
                revisions.status?.wrappedValue += 1
                revisions.popup?.wrappedValue += 1
            }
        case .scroll: revisions.editor?.wrappedValue += 1
        case .blink: revisions.caret?.wrappedValue = state.caret
        }
    }
}
