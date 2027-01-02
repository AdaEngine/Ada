#if os(visionOS)
import AdaEngine
@_spi(AdaEngine) import AdaEngineEmbeddable
import CompositorServices
import SwiftUI

@MainActor
struct MirrorVisionApp: SwiftUI.App {
    @SwiftUI.State private var session = MirrorVisionSession()

    var body: some SwiftUI.Scene {
        SwiftUI.WindowGroup("Ada Mirror", id: "mirror-main") {
            MirrorVisionWindow(session: session)
        }
        .defaultSize(width: 960, height: 640)
        .windowResizability(.contentSize)

        SwiftUI.ImmersiveSpace(id: MirrorVisionSession.spaceID, for: UUID.self) { $token in
            let requestedToken = token
            CompositorLayer(configuration: ImmersiveLayerConfiguration()) { layer in
                guard let requestedToken else { return }
                Task { @MainActor in await session.render(layer: layer, token: requestedToken) }
            }
        }
        .immersionStyle(selection: .constant(.full), in: .full)
        .restorationBehavior(.disabled)
    }
}

@MainActor
private struct MirrorVisionWindow: SwiftUI.View {
    let session: MirrorVisionSession
    @SwiftUI.State private var windowID = UUID()
    @SwiftUI.Environment(\.dismiss) private var dismissWindow
    @SwiftUI.Environment(\.openImmersiveSpace) private var openSpace
    @SwiftUI.Environment(\.dismissImmersiveSpace) private var dismissSpace

    var body: some SwiftUI.View {
        ZStack {
            if let owner = session.ownerWindow, owner != windowID {
                Text(L10n.text("Ada Mirror is already open."))
            } else if session.hidesWindowGame {
                VStack(spacing: 18) {
                    Text("Ada Mirror").font(MirrorAppleConnectionView.titleFont)
                    SwiftUI.Button(L10n.text("Exit Immersive Space"), action: session.requestExit)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("AdaMirror.ExitImmersion")
                    SwiftUI.Button(L10n.text("Disconnect"), action: session.player.host.disconnect)
                }.padding(36)
            } else if let runtime = session.player.runtime, session.player.host.phase == .running {
                VStack(spacing: 16) {
                    MirrorVisionGameSurface(deployment: runtime, session: session)
                        .id(session.windowID)
                    if let error = session.error { Text(error).foregroundStyle(.secondary) }
                    HStack {
                        if session.canEnterImmersion {
                            SwiftUI.Button(L10n.text("Enter Immersive Space"), action: enter)
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("AdaMirror.EnterImmersion")
                        } else if session.transitioning {
                            SwiftUI.ProgressView()
                        }
                        SwiftUI.Button(L10n.text("Disconnect"), action: session.player.host.disconnect)
                    }.padding(.bottom, 14)
                }
            } else {
                MirrorAppleConnectionView(controller: session.player)
            }
        }
        .frame(
            minWidth: session.hidesWindowGame ? 290 : 520,
            idealWidth: session.hidesWindowGame ? 340 : 960,
            maxWidth: session.hidesWindowGame ? 380 : 1800,
            minHeight: session.hidesWindowGame ? 210 : 360,
            idealHeight: session.hidesWindowGame ? 250 : 640,
            maxHeight: session.hidesWindowGame ? 300 : 1200
        )
        .onAppear {
            if !session.start(window: windowID, dismiss: { [dismissSpace] in await dismissSpace() }) {
                dismissWindow()
            }
        }
        .onDisappear { session.closeWindow(windowID) }
    }

    private func enter() {
        guard let token = session.beginEntry() else { return }
        Task {
            let result = await openSpace(id: MirrorVisionSession.spaceID, value: token)
            switch result {
            case .opened: session.didOpen(token: token)
            case .userCancelled: session.didDecline(token: token, failure: false)
            default: session.didDecline(token: token, failure: true)
            }
        }
    }
}

@MainActor
private struct MirrorVisionGameSurface: SwiftUI.UIViewRepresentable {
    let deployment: AdaPlayerController.Session
    let session: MirrorVisionSession

    struct Content: AdaEngine.View {
        let deployment: AdaPlayerController.Session

        var body: some AdaEngine.View {
            deployment.view.environment(\.theme, .adaEditor)
        }
    }

    func makeUIView(context: Context) -> AdaUIHostingView<Content> {
        let view = AdaUIHostingView(content: Content(deployment: deployment), assetBundle: .editor, monitorsGameControllers: false)
        let id = deployment.id
        view.onError = { [weak session] error in session?.failWindow(error, sessionID: id) }
        session.stopWindow = { await view.stopAndWait() }
        return view
    }

    func updateUIView(_ uiView: AdaUIHostingView<Content>, context: Context) {
        uiView.updateContent(Content(deployment: deployment), colorScheme: context.environment.colorScheme == .dark ? .dark : .light)
    }

    static func dismantleUIView(_ uiView: AdaUIHostingView<Content>, coordinator: ()) {
        uiView.stop()
    }
}

@Observable @MainActor
private final class MirrorVisionSession {
    static let spaceID = "mirror-immersive"
    let player = AdaPlayerController()
    private(set) var error: String?
    private(set) var hidesWindowGame = false
    private(set) var windowID = UUID()
    private(set) var ownerWindow: UUID?

    private var token: UUID?
    private var awaitingOpen = false
    private var wantsExit = false
    private var spaceEnded = false
    private var handlingLayer = false
    private var windowReady = false
    @ObservationIgnored var stopWindow: (@MainActor () async -> Void)?
    @ObservationIgnored private var dismissSpace: (@MainActor () async -> Void)?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private var rendererTask: Task<Void, Error>?

    var transitioning: Bool { token != nil }
    var canEnterImmersion: Bool { token == nil && windowReady && player.runtime?.artifact.canPlayImmersively == true }

    init() {
        EditorComponentRegistry.registerBuiltIns()
        player.onDeploymentChanged = { [weak self] deployment in self?.deploymentChanged(deployment) }
    }

    func start(window: UUID, dismiss: @escaping @MainActor () async -> Void) -> Bool {
        guard ownerWindow == nil || ownerWindow == window else { return false }
        ownerWindow = window
        dismissSpace = dismiss
        player.watchLifecycle()
        player.start()
        return true
    }

    func closeWindow(_ window: UUID) {
        guard ownerWindow == window else { return }
        ownerWindow = nil
        player.close()
        if !handlingLayer, let stopWindow {
            self.stopWindow = nil
            Task { await stopWindow() }
        }
    }

    func beginEntry() -> UUID? {
        guard canEnterImmersion else { return nil }
        let token = UUID()
        self.token = token
        error = nil
        awaitingOpen = true
        return token
    }

    func didOpen(token: UUID) {
        guard self.token == token else { return }
        awaitingOpen = false
        if spaceEnded { finish(token: token) }
        else if wantsExit { dismiss(token: token) }
    }

    func didDecline(token: UUID, failure: Bool) {
        guard self.token == token else { return }
        awaitingOpen = false
        if failure && !wantsExit { error = L10n.text("Could not enter Immersive Space.") }
        wantsExit = true
        spaceEnded = true
        rendererTask?.cancel()
        if !handlingLayer { finish(token: token) }
    }

    func requestExit() {
        guard let token else { return }
        wantsExit = true
        rendererTask?.cancel()
        if !awaitingOpen { dismiss(token: token) }
    }

    private func dismiss(token: UUID) {
        guard dismissTask == nil, let dismissSpace else { return }
        dismissTask = Task { [weak self] in
            await dismissSpace()
            guard let self, self.token == token else { return }
            self.dismissTask = nil
            self.spaceEnded = true
            if !self.handlingLayer { self.finish(token: token) }
        }
    }

    func failWindow(_ failure: Error, sessionID: UUID) {
        let message = failure.localizedDescription
        Task {
            guard player.runtime?.id == sessionID, !hidesWindowGame else { return }
            await player.host.reportGameFailure(message)
        }
    }

    private func deploymentChanged(_ deployment: AdaPlayerController.Session?) {
        windowReady = false
        windowID = UUID()
        error = nil
        guard token != nil else {
            if let deployment { prepareWindow(deployment) }
            return
        }
        if deployment?.artifact.canPlayImmersively == true, hidesWindowGame, !wantsExit {
            rendererTask?.cancel()
        } else {
            requestExit()
        }
    }

    func render(layer: LayerRenderer, token: UUID) async {
        guard self.token == token, !wantsExit, !hidesWindowGame else { return }
        handlingLayer = true
        hidesWindowGame = true
        await stopWindow?()
        stopWindow = nil
        while self.token == token, !wantsExit, layer.state != .invalidated,
            let deployment = player.runtime, deployment.artifact.canPlayImmersively {
            let work = Task { @MainActor in
                try Task.checkCancellation()
                let runtime = try EditorAdaScriptProjectRuntimeView(artifact: deployment.artifact)
                let renderer = AdaImmersiveRenderer(projectLayerRenderer: layer) { renderer in
                    var worlds = renderer.appWorlds
                    runtime.configureRuntime(&worlds, isImmersive: true) { [weak renderer] world, _ in
                        guard let renderer else { return }
                        Self.configureEntryView(in: world, renderer: renderer)
                    }
                }
                defer { runtime.performanceSession.stop() }
                // The installed snapshot stays available until the renderer has unwound.
                defer { withExtendedLifetime(deployment) {} }
                try await renderer.run()
            }
            rendererTask = work
            do {
                try await work.value
            } catch {
                if !work.isCancelled && layer.state != .invalidated {
                    RuntimeLogStore.shared.append(level: "error", label: "Ada Mirror", message: error.localizedDescription)
                    self.error = L10n.text("Could not enter Immersive Space.")
                    requestExit()
                }
            }
            rendererTask = nil
            guard player.runtime?.id != deployment.id else { break }
        }
        // If a compositor callback ran before the open action returned, allow that action
        // to dismiss the space after cancellation instead of accepting another entry yet.
        if layer.state == .invalidated { spaceEnded = true }
        handlingLayer = false
        if spaceEnded && !awaitingOpen { finish(token: token) }
    }

    private func finish(token: UUID) {
        guard self.token == token else { return }
        if hidesWindowGame, let deployment = player.runtime {
            prepareWindow(deployment)
        } else if let deployment = player.runtime, !windowReady {
            prepareWindow(deployment)
        }
        self.token = nil
        hidesWindowGame = false
        dismissTask = nil
        wantsExit = false
        spaceEnded = false
    }

    private func prepareWindow(_ deployment: AdaPlayerController.Session) {
        windowReady = false
        windowID = UUID()
        let id = windowID
        do {
            try deployment.resetWindowRuntime { [weak self] in
                guard let self, self.windowID == id, !self.windowReady else { return }
                self.windowReady = true
            }
        } catch {
            let message = error.localizedDescription
            Task {
                guard player.runtime?.id == deployment.id else { return }
                await player.host.reportGameFailure(message)
            }
        }
    }

    private static func configureEntryView(in world: World, renderer: AdaImmersiveRenderer) {
        var entry: (order: Int, pose: Transform3D)?
        for entity in world.getEntities() {
            guard var camera = entity.components[Camera.self] else { continue }
            if camera.isActive, case .perspective = camera.projection,
                let transform = entity.components[Transform.self], entry.map({ camera.renderOrder > $0.order }) ?? true {
                var pose = transform.matrix
                var ancestor = entity.parent
                var visited = Set([entity.id])
                while let parent = ancestor, visited.insert(parent.id).inserted {
                    if let transform = parent.components[Transform.self] { pose = transform.matrix * pose }
                    ancestor = parent.parent
                }
                entry = (camera.renderOrder, pose)
            }
            camera.isActive = false
            entity.components[Camera.self] = camera
        }
        if let pose = entry?.pose {
            renderer.sceneFromTracking = Transform(rotation: pose.rotation).matrix
            renderer.placeViewer(at: pose.origin)
        }
    }
}

private extension EditorAdaScriptProjectBuildArtifact {
    var canPlayImmersively: Bool {
        sceneModel != nil && plugins.contains(.core3D)
    }
}
#endif
