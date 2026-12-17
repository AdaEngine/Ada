import AdaApp
import AdaECS
import AdaRender
import AdaUI
import AdaUtils
import Math
import Observation

/// Embeds one persistent scene runtime and its optional companion UI in application display regions.
/// Changing `layout` never creates a second world or restarts the scene. `nil` uses the available size.
public struct AdaptiveSceneView: View {
    private let layout: DisplayLayout?
    private let fitsAvailableSpace: Bool
    private let frameCaptureLabel: String?
    private let useSceneCameras: Bool
    private let isInteractive: Bool
    private let make: @MainActor (inout AppWorlds) -> Void
    private let updateContent: @MainActor (World, AdaUtils.TimeInterval) -> Void
    private let onFrameRendered: (@MainActor (Texture2D) -> Void)?
    private var prepareRenderedFrame: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))?
    @State private var session = AdaptiveSceneSession()

    public init(
        layout: DisplayLayout? = nil,
        fitsAvailableSpace: Bool = true,
        frameCaptureLabel: String? = nil,
        useSceneCameras: Bool = false,
        isInteractive: Bool = true,
        make: @escaping @MainActor (inout AppWorlds) -> Void,
        updateContent: @escaping @MainActor (World, AdaUtils.TimeInterval) -> Void = { _, _ in },
        onFrameRendered: (@MainActor (Texture2D) -> Void)? = nil
    ) {
        self.frameCaptureLabel = frameCaptureLabel
        self.useSceneCameras = useSceneCameras
        self.isInteractive = isInteractive
        self.layout = layout
        self.fitsAvailableSpace = fitsAvailableSpace
        self.make = make
        self.updateContent = updateContent
        self.onFrameRendered = onFrameRendered
    }

    /// Captures companion state for the primary game image at its render boundary.
    @_spi(AdaEngine)
    public func onPrepareRenderedFrame(
        _ prepare: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))?
    ) -> Self {
        var view = self
        view.prepareRenderedFrame = prepare
        return view
    }

    public var body: some View {
        GeometryReader { geometry in
            let resolved = layout ?? .standard(size: geometry.size)
            let surface = session.configure(
                layout: resolved,
                frameCaptureLabel: frameCaptureLabel,
                useSceneCameras: useSceneCameras,
                isInteractive: isInteractive,
                make: make,
                updateContent: updateContent,
                onFrameRendered: onFrameRendered,
                prepareRenderedFrame: prepareRenderedFrame
            )
            AdaptiveSurface(content: surface, contentSize: resolved.size, zoom: fitsAvailableSpace ? resolved.fitScale(in: geometry.size) : 1)
                .mask(RectangleShape())
        }
    }
}

@MainActor @Observable
final class AdaptiveSceneSession {
    var layout = DisplayLayout.standard(size: Size(width: 400, height: 640))
    var isInteractive = true
    var companionView: UIView?
    var diagnostic: String?
    @ObservationIgnored private weak var surface: UIView?
    @ObservationIgnored private var panelEntityID: Entity.ID?
    @ObservationIgnored private var panelSource: UIComponentSource?

    func configure(
        layout: DisplayLayout,
        frameCaptureLabel: String? = nil,
        useSceneCameras: Bool = false,
        isInteractive: Bool = true,
        make: @escaping @MainActor (inout AppWorlds) -> Void,
        updateContent: @escaping @MainActor (World, AdaUtils.TimeInterval) -> Void,
        onFrameRendered: (@MainActor (Texture2D) -> Void)? = nil,
        prepareRenderedFrame: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))? = nil
    ) -> UIView {
        if self.layout != layout {
            self.layout = layout
        }
        if self.isInteractive != isInteractive {
            self.isInteractive = isInteractive
        }
        if let surface {
            return surface
        }
        let container = UIContainerView(rootView: AdaptiveSceneContent(
            session: self,
            frameCaptureLabel: frameCaptureLabel,
            useSceneCameras: useSceneCameras,
            make: make,
            updateContent: updateContent,
            onFrameRendered: onFrameRendered,
            prepareRenderedFrame: prepareRenderedFrame
        ))
        container.backgroundColor = .clear
        surface = container
        return container
    }

    func prepare(_ world: World) {
        if world.getResource(DisplayLayout.self) != layout {
            world.insertResource(layout)
        }
        var panel: (Entity, CompanionPanel)?
        for entity in world.getEntities() {
            guard let component = entity.components[CompanionPanel.self] else {
                continue
            }
            if panel != nil {
                diagnostic = "Only one Companion Panel can be presented per scene."
                companionView = nil
                return
            }
            panel = (entity, component)
        }
        guard let (entity, component) = panel else {
            companionView = nil
            panelEntityID = nil
            panelSource = nil
            diagnostic = nil
            return
        }
        guard entity.id != panelEntityID || component.ui.source != panelSource else {
            return
        }
        panelEntityID = entity.id
        panelSource = component.ui.source
        do {
            companionView = try component.ui.resolveView(runtime: world.getResource(UIComponentRuntimeResource.self)?.runtime)
            diagnostic = nil
        } catch {
            companionView = nil
            diagnostic = error.localizedDescription
        }
    }
}

private struct AdaptiveSceneContent: View {
    let session: AdaptiveSceneSession
    let frameCaptureLabel: String?
    let useSceneCameras: Bool
    let make: @MainActor (inout AppWorlds) -> Void
    let updateContent: @MainActor (World, AdaUtils.TimeInterval) -> Void
    let onFrameRendered: (@MainActor (Texture2D) -> Void)?
    let prepareRenderedFrame: (@MainActor (World, Texture2D) -> (@MainActor () -> Void))?

    var body: some View {
        HStack(spacing: 0) {
            SceneView(
                isInteractive: session.isInteractive,
                useSceneCameras: useSceneCameras,
                make: { app in
                    app.main.insertResource(EmbeddedDisplayLayout())
                    app.main.insertResource(session.layout)
                    make(&app)
                },
                updateContent: { world, delta in
                    session.prepare(world)
                    updateContent(world, delta)
                },
                onFrameRendered: onFrameRendered
            )
            .onPrepareRenderedFrame(prepareRenderedFrame)
            .frameCaptureLabel(frameCaptureLabel)
            .frame(width: session.layout.primary.width, height: session.layout.primary.height)
            .accessibilityIdentifier("AdaEngine.Adaptive.Primary")

            Color.black
                .frame(width: session.layout.hinge?.width ?? 0, height: session.layout.primary.height)
                .allowsHitTesting(false)

            if let region = session.layout.secondary {
                ZStack {
                    Color.black
                    if let view = session.companionView {
                        CompanionSurface(content: view)
                    } else {
                        Text(session.diagnostic ?? "Add a Companion Panel to this scene.")
                            .foregroundColor(.white).padding(24)
                    }
                }
                .frame(width: region.width, height: region.height)
                .mask(RectangleShape())
                .accessibilityIdentifier("AdaEngine.Adaptive.Secondary")
            }
        }
    }
}

private struct CompanionSurface: UIViewRepresentable {
    let content: UIView
    func makeUIView(in _: Context) -> UIView { content }
    func updateUIView(_: UIView, in _: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, view _: UIView, context _: Context) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }
}
