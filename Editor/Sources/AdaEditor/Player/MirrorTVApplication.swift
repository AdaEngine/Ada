#if os(tvOS)
import AdaEngineEmbeddable
@_spi(AdaEngine) import AdaInput
import GameController
import SwiftUI
import UIKit

@MainActor
final class MirrorTVApplication: UIResponder, UIApplicationDelegate {
    static func run() {
        UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Self.self))
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Ada Mirror", sessionRole: session.role)
        configuration.delegateClass = MirrorTVSceneDelegate.self
        return configuration
    }
}

@MainActor
final class MirrorTVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var player: AdaPlayerController?
    private var root: MirrorTVInputController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        EditorComponentRegistry.registerBuiltIns()
        let player = AdaPlayerController()
        let root = MirrorTVInputController(player: player)
        let window = UIWindow(windowScene: scene)
        self.window = window
        self.root = root
        self.player = player
        window.rootViewController = root
        window.makeKeyAndVisible()
    }

    func sceneWillEnterForeground(_ scene: UIScene) { player?.start() }
    func sceneWillResignActive(_ scene: UIScene) { root?.pause() }
    func sceneDidEnterBackground(_ scene: UIScene) { player?.shutdown() }
    func sceneDidDisconnect(_ scene: UIScene) { player?.close() }
}

@MainActor
private final class MirrorTVInputController: GCEventViewController {
    private let player: AdaPlayerController
    private var content: UIHostingController<MirrorTVView>?

    init(player: AdaPlayerController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(player:)") }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        routeGameplay(false)
        TVGamepadRouting.menuAction = { [weak self] in self?.pause() }
        let host = UIHostingController(rootView: MirrorTVView(player: player) { [weak self] capture in
            self?.routeGameplay(capture)
        })
        content = host
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    func pause() {
        guard let controls = player.runtime?.controls, controls.isReady, !controls.isPaused else { return }
        routeGameplay(false)
        controls.togglePause()
    }

    private func routeGameplay(_ enabled: Bool) {
        TVGamepadRouting.setCapturing(enabled)
        controllerUserInteractionEnabled = !enabled
        if enabled { becomeFirstResponder() } else { resignFirstResponder() }
    }
}

@MainActor
private struct MirrorTVView: View {
    let player: AdaPlayerController
    let routeGameplay: (Bool) -> Void
    @FocusState private var resumeFocused: Bool

    private var controls: EditorGameWindowControls? { player.runtime?.controls }
    private var playing: Bool { player.host.phase == .running && controls?.isReady == true && controls?.isPaused == false }

    var body: some View {
        ZStack {
            if let runtime = player.runtime, player.host.phase == .running {
                ZStack(alignment: .trailing) {
                    AdaUIHost(assetBundle: .editor, monitorsGameControllers: false, onError: { error in
                        let message = error.localizedDescription
                        Task {
                            guard player.runtime?.id == runtime.id else { return }
                            await player.host.reportGameFailure(message)
                        }
                    }) {
                        runtime.view.environment(\.theme, .adaEditor)
                    }
                    .id(runtime.id)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    if controls?.isPaused == true { pauseMenu }
                }
            } else {
                MirrorAppleConnectionView(controller: player)
            }
        }
        .background(Color(red: 30 / 255, green: 31 / 255, blue: 34 / 255).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: playing, initial: true) { _, value in routeGameplay(value) }
        .onDisappear { routeGameplay(false) }
    }

    private var pauseMenu: some View {
        VStack(spacing: 22) {
            Text(L10n.text("Game paused")).font(.title3.bold())
            Button(L10n.text("Resume")) { controls?.togglePause() }.focused($resumeFocused)
            Button(L10n.text("Stop game")) { Task { await player.host.stopGame() } }
            Button(L10n.text("Disconnect"), action: player.host.disconnect)
        }
        .padding(36)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(50)
        .defaultFocus($resumeFocused, true)
        .onExitCommand { controls?.togglePause() }
    }
}
#endif
