@_spi(AdaEngine) import AdaEngine
import Foundation

enum MobileEditorHomeTab: String, Hashable {
    case studio
    case community
}

struct MobileEditorHomeTabs<Studio: View>: View {
    @Environment(\.theme) private var theme
    @State private var selection: MobileEditorHomeTab
    @Binding private var playingGame: EditorCommunityGame?
    let studio: Studio
    let controls: MobileCommunityControls?
    var showsTabBar = true
    let server: URL?

    init(
        studio: Studio,
        playingGame: Binding<EditorCommunityGame?>,
        controls: MobileCommunityControls? = nil,
        showsTabBar: Bool = true,
        server: URL? = nil
    ) {
        self.controls = controls
        self.studio = studio
        self._playingGame = playingGame
        self.server = server
        self.showsTabBar = showsTabBar
        let saved = UserDefaults.standard.string(forKey: "AdaEditor.mobile.homeTab")
        self._selection = State(wrappedValue: saved.flatMap(MobileEditorHomeTab.init(rawValue:)) ?? .studio)
    }

    private var resolvedServer: URL {
        if let server {
            return server
        }
        let address = EditorCloudConfiguration.server(
            environment: ProcessInfo.processInfo.environment["ADA_CLOUD_API_URL"],
            saved: UserDefaults.standard.string(forKey: "AdaEditor.cloud.server"),
            bundled: Bundle.main.object(forInfoDictionaryKey: "AdaCloudAPIURL") as? String
        )
        return URL(string: address) ?? URL(fileURLWithPath: "/")
    }

    var body: some View {
        let client = EditorCommunityClient(server: resolvedServer)
        TabView(selection: Binding(
            get: { showsTabBar ? selection : .studio },
            set: { selection = $0 }
        )) {
            Tab(L10n.text("Studio"), value: MobileEditorHomeTab.studio) {
                studio
            }
            Tab(L10n.text("Community"), value: MobileEditorHomeTab.community) {
                EditorCommunityView(client: client, playingGame: _playingGame)
                    .id(client.server)
            }
        }
        .tabViewPosition(.automatic)
        .tabViewStyle(MobileEditorNavigation(
            sideStyle: LiquidGlassTabBarStyle(
                backgroundColor: theme.editorColors.surface.opacity(0.12),
                borderColor: theme.editorColors.border,
                selectedColor: theme.editorColors.text,
                unselectedColor: theme.editorColors.muted,
                symbols: [L10n.text("Studio"): "\u{E871}", L10n.text("Community"): "\u{E80B}"],
                symbolFont: AdaEditorMaterialSymbolFont.font(size: 22),
                labelFont: .system(size: 11),
                bottomPadding: 6,
                reservesSideSpaceForContent: false,
                sideControlsClearance: 172
            ),
            showsTabBar: showsTabBar
        ))
        .background(theme.editorColors.background.ignoresSafeArea())
        .onChange(of: selection) { _, tab in
            UserDefaults.standard.set(tab.rawValue, forKey: "AdaEditor.mobile.homeTab")
        }
        .communityPlayer(item: _playingGame, client: client, controls: controls)
    }
}

extension View {
    /// Keep the catalog and its detail stack mounted below the game.
    func communityPlayer(
        item: Binding<EditorCommunityGame?>,
        client: EditorCommunityClient,
        controls: MobileCommunityControls? = nil
    ) -> some View {
        fullScreenCover(item: item) { game in
            EditorCommunityPlayerView(game: game, client: client, controls: controls)
        }
    }
}
