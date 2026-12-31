@_spi(Internal) import AdaApp
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaInput
import Foundation
import Observation

/// Owned by one presentation. The scene remains mounted while its controls are visible.
@MainActor
@Observable
final class MobileCommunityControls {
    enum Page { case game, menu, settings }

    private(set) var page = Page.game
    var trailing = false
    private(set) var sound = true
    @ObservationIgnored private weak var worlds: AppWorlds?
    @ObservationIgnored private var savedGain: Float?
    @ObservationIgnored private var online = false

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    @discardableResult
    func startLoad(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = loadTask
        previous?.cancel()
        let task = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else {
                return
            }
            await operation()
        }
        loadTask = task
        return task
    }

    func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
    }

    func attach(_ worlds: AppWorlds, online: Bool) {
        self.worlds = worlds
        self.online = online
        savedGain = nil
        worlds.preparePlaytestInput = { [weak self] world in
            self?.prepare(world)
        }
        applyPause()
    }

    private func prepare(_ world: World) {
        if let input = world.getResource(Input.self), input.isGameplayInputEnabled != (page == .game) {
            world.getRefResource(Input.self).wrappedValue.setGameplayInputEnabled(page == .game)
        }
        if !sound, savedGain == nil {
            applySound()
        }
    }

    var hasAudio: Bool { worlds?.main.getResource(AudioServer.self) != nil }

    func setSound(_ enabled: Bool) {
        sound = enabled
        applySound()
    }

    private func applySound() {
        guard let server = worlds?.main.getResource(AudioServer.self) else {
            return
        }
        if sound, let savedGain {
            server.masterVolume = savedGain
            self.savedGain = nil
        } else if !sound, savedGain == nil {
            savedGain = server.masterVolume
            server.masterVolume = 0
        }
    }

    func show(_ next: Page) {
        page = next
        applyPause()
    }

    private func applyPause() {
        if !online {
            worlds?.setPlaytestSimulation(paused: page != .game, speed: 1)
        }
    }

    func back() -> Bool {
        guard page != .game else {
            cancelLoad()
            return false
        }
        show(page == .settings ? .menu : .game)
        return true
    }

    func detach(ending: Bool) {
        if let savedGain {
            worlds?.main.getResource(AudioServer.self)?.masterVolume = savedGain
        }
        savedGain = nil
        worlds?.resetPlaytestSimulation()
        worlds = nil
        page = .game
        if ending {
            cancelLoad()
            trailing = false
            sound = true
        }
    }
}

struct MobileCommunityOverlay: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @Environment(\.viewProxy) private var viewProxy
    let controls: MobileCommunityControls
    let game: EditorCommunityGame
    let room: EditorCommunityRoom?
    let restart: () -> Void
    let leave: () -> Void
    private static let logo = ProjectOpeningAssets.loadAdaEngineLogo()

    var body: some View {
        if controls.page == .game {
            menuButton
                .onAppear { viewProxy.focusFirstControl() }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: controls.trailing ? .topTrailing : .topLeading)
        } else {
            ZStack(anchor: .bottom) {
                Button { controls.show(.game) } label: {
                    theme.editorColors.background.opacity(0.52)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityLabel(L10n.text("Resume"))
                GeometryReader { geometry in
                    let base: Float = controls.page == .menu ? 366 : 330
                    let height = min(geometry.size.height, base * Float(max(1, textScale)))
                    ScrollView(.vertical, showsIndicators: false) {
                        sheet
                            .modifier(MobileMenuFocus(page: controls.page))
                            .frame(width: min(460, geometry.size.width))
                    }
                    .frame(width: min(460, geometry.size.width), height: height)
                    .background(RoundedRectangleShape(cornerRadius: 28).fill(theme.editorColors.surfaceElevated))
                    .overlay {
                        RoundedRectangleShape(cornerRadius: 28)
                            .stroke(theme.editorColors.border.opacity(0.55), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var menuButton: some View {
        Button { controls.show(.menu) } label: {
            HStack(spacing: 9) {
                if let logo = Self.logo {
                    logo.resizable().scaledToFit().frame(width: 22, height: 22)
                }
                symbol("\u{E5D2}")
            }
            .padding(.horizontal, 13)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundColor(theme.editorColors.text)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 24))
        .background(CapsuleShape().fill(theme.editorColors.surfaceElevated.opacity(0.9)))
        .overlay {
            CapsuleShape().stroke(theme.editorColors.text.opacity(0.22), lineWidth: 1).allowsHitTesting(false)
        }
        .accessibilityLabel(L10n.text("Game menu"))
        .accessibilityIdentifier("AdaEditor.Community.Player.Menu")
    }

    private var sheet: some View {
        VStack(spacing: 3) {
            if controls.page == .settings {
                settings
            } else {
                actions
            }
        }
        .padding(20)
        .foregroundColor(theme.editorColors.text)
    }

    private var actions: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                EditorCommunityArtwork(url: game.coverURL, height: 52).frame(width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.title).font(MobileEditorFont.navigationFont(size: 22 * textScale)).lineLimit(1)
                    Text(room == nil ? L10n.text("Paused") : L10n.text("Online game continues"))
                        .font(.system(size: 13 * textScale)).foregroundColor(theme.editorColors.muted)
                    if let code = room?.joinCode {
                        Text(L10n.text("Room code: \(code)")).font(.system(size: 13 * textScale))
                    }
                }
                Spacer(minLength: 0)
                circle("\u{E5CD}", label: L10n.text("Resume")) { controls.show(.game) }
            }
            .padding(.bottom, 10)
            row("\u{E8B8}", L10n.text("Settings"), detail: true) { controls.show(.settings) }
                .accessibilityIdentifier("AdaEditor.Community.Player.Settings")
            row("\u{E042}", L10n.text("Restart"), action: restart)
                .disabled(room != nil)
                .opacity(room == nil ? 1 : 0.4)
                .accessibilityIdentifier("AdaEditor.Community.Player.Restart")
            divider
            row("\u{E879}", L10n.text("Leave game"), danger: true, action: leave)
                .accessibilityIdentifier("AdaEditor.Community.Player.Close")
            primary(L10n.text("Resume"), icon: "\u{E037}") { controls.show(.game) }
                .accessibilityIdentifier("AdaEditor.Community.Player.Resume")
        }
    }

    private var settings: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                circle("\u{E5CB}", label: L10n.text("Back")) { controls.show(.menu) }
                Text(L10n.text("Settings")).font(MobileEditorFont.navigationFont(size: 21 * textScale))
                Spacer()
            }
            if controls.hasAudio {
                Toggle(L10n.text("Game sound"), isOn: Binding(get: { controls.sound }, set: { controls.setSound($0) }))
                    .toggleStyle(SwitchToggleStyle(
                        tint: theme.editorColors.blue,
                        offTint: theme.editorColors.border,
                        rowHeight: 48,
                        labelFont: .system(size: 15 * textScale)
                    ))
                    .accessibilityIdentifier("AdaEditor.Community.Player.Sound")
            }
            divider
            HStack(spacing: 8) {
                Text(L10n.text("Menu position")).font(.system(size: 15 * textScale))
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    placement(false)
                    placement(true)
                }
                .padding(3)
                .background(CapsuleShape().fill(theme.editorColors.surface))
            }
            Text(L10n.text("Applies until you leave this game."))
                .font(.system(size: 13 * textScale))
                .foregroundColor(theme.editorColors.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            primary(L10n.text("Done")) { controls.show(.menu) }
                .accessibilityIdentifier("AdaEditor.Community.Player.Done")
        }
    }

    private var divider: some View {
        theme.editorColors.text.opacity(0.12).frame(height: 1).frame(maxWidth: .infinity)
    }

    private func placement(_ right: Bool) -> some View {
        Button { controls.trailing = right } label: {
            symbol(right ? "\u{E5C8}" : "\u{E5C4}").frame(width: 56, height: 44)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .background(CapsuleShape().fill(controls.trailing == right ? theme.editorColors.border : Color.clear))
        .accessibilityLabel(right ? L10n.text("Right") : L10n.text("Left"))
        .accessibilityIdentifier(right ? "AdaEditor.Community.Player.Right" : "AdaEditor.Community.Player.Left")
    }

    private func symbol(_ code: String) -> some View {
        Text(code).font(AdaEditorMaterialSymbolFont.font(size: 22))
    }

    private func circle(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            symbol(icon).frame(width: 44, height: 44)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .background(Circle().fill(theme.editorColors.surface))
        .accessibilityLabel(label)
    }

    private func primary(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { symbol(icon) }
                Text(title).font(.system(size: 16 * textScale, weight: .semibold))
            }
            .frame(minHeight: 48)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 24))
        .background(CapsuleShape().fill(theme.editorColors.blue))
        .padding(.top, 12)
    }

    private func row(
        _ icon: String,
        _ title: String,
        detail: Bool = false,
        danger: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                symbol(icon)
                Text(title).font(.system(size: 16 * textScale))
                Spacer(minLength: 0)
                if detail { symbol("\u{E5CC}").foregroundColor(theme.editorColors.muted) }
            }
            .foregroundColor(danger ? theme.editorColors.danger : theme.editorColors.text)
            .padding(.horizontal, 4)
            .frame(minHeight: 50)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 12))
    }
}

@MainActor
private struct MobileMenuFocus: ViewModifier {
    @Environment(\.viewProxy) private var viewProxy
    let page: MobileCommunityControls.Page

    func body(content: Content) -> some View {
        content
            .onAppear { viewProxy.focusFirstControl() }
            .onChange(of: page) { _, _ in viewProxy.focusFirstControl() }
    }
}

struct MobileCommunityLoading: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    let game: EditorCommunityGame
    @State private var backdrop: Image?
    let progress: CommunityLoadProgress
    let cancel: () -> Void

    var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    EditorCommunityArtwork(url: game.coverURL, height: 110) { backdrop = $0 }
                        .frame(width: 110)
                    Text(game.title)
                        .font(MobileEditorFont.navigationFont(size: 27 * textScale))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.top, 20)
                    status
                        .padding(.top, 28)
                        .frame(width: min(300, max(1, geo.size.width - 72)))
                    MobileLibraryAction(label: L10n.text("Cancel"), action: cancel)
                        .accessibilityIdentifier("AdaEditor.Community.Player.Close")
                        .padding(.top, 28)
                }
                .padding(18)
                .frame(width: geo.size.width)
                .frame(minHeight: geo.size.height)
            }
            .background {
                if let backdrop {
                    ZStack {
                        backdrop.resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                        LinearGradient(
                            colors: [.black.opacity(0.42), .black.opacity(0.76), .black.opacity(0.91)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)
                }
            }
        }
        .accessibilityIdentifier("AdaEditor.Community.Player.Loading")
    }

    @ViewBuilder private var status: some View {
        switch progress {
        case let .downloading(received, total) where total > 0:
            let percent = min(100, received * 100 / total)
            let sizes = L10n.text("\(Self.size(received)) of \(Self.size(total))")
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Text("\u{E2C4}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 22))
                        .foregroundColor(theme.editorColors.blue)
                    Text(L10n.text("Downloading")).font(.system(size: 15 * textScale))
                    Spacer(minLength: 0)
                    Text("\(percent)%").font(.system(size: 15 * textScale, weight: .semibold))
                }
                GeometryReader { geo in
                    ZStack(anchor: .leading) {
                        CapsuleShape().fill(theme.editorColors.border).frame(width: geo.size.width, height: 6)
                        if received > 0 {
                            CapsuleShape().fill(theme.editorColors.blue)
                                .frame(width: geo.size.width * Float(received) / Float(total), height: 6)
                        }
                    }
                }
                .frame(height: 6)
                Text(sizes).font(.system(size: 13 * textScale)).foregroundColor(theme.editorColors.muted)
            }
            .accessibilityLabel(L10n.text("Downloading") + " \(percent)%, " + sizes)
            .accessibilityIdentifier("AdaEditor.Community.Player.Progress")
        default:
            HStack(spacing: 10) {
                EditorFlipLoadingIndicator(size: 16, color: theme.editorColors.blue)
                Text(progress == .starting ? L10n.text("Starting game…") : L10n.text("Checking files…"))
                    .font(.system(size: 15 * textScale))
            }
        }
    }

    private static func size(_ bytes: Int) -> String {
        if bytes < 1024 {
            return L10n.text("\(bytes) B")
        }
        if bytes < 1024 * 1024 {
            return L10n.text("\(bytes / 1024) KB")
        }
        let amount = String(format: "%.1f", Double(bytes) / 1_048_576)
        return L10n.text("\(amount) MB")
    }
}
