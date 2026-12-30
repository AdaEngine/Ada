@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

/// Shared discovery and native AdaScript play. Web builds use an injected platform action.
struct EditorCommunityView: View {
    @Environment(\.theme) private var theme
    @State private var model: EditorCommunityModel
    @State private var path = NavigationPath()
    @Binding private var playingGame: EditorCommunityGame?
    let openGame: @MainActor @Sendable (URL) -> Bool

    init(
        client: EditorCommunityClient,
        playingGame: Binding<EditorCommunityGame?>,
        openGame: @escaping @MainActor @Sendable (URL) -> Bool = { Application.shared?.openURL($0) ?? false }
    ) {
        self._model = State(wrappedValue: EditorCommunityModel(client: client))
        self._playingGame = playingGame
        self.openGame = openGame
    }

    init(
        model: EditorCommunityModel,
        playingGame: Binding<EditorCommunityGame?> = .constant(nil),
        openGame: @escaping @MainActor @Sendable (URL) -> Bool = { _ in false }
    ) {
        self._model = State(wrappedValue: model)
        self._playingGame = playingGame
        self.openGame = openGame
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geometry in
                let width = min(1000, geometry.size.width)
                if model.games.isEmpty {
                    firstPage(size: geometry.size)
                } else {
                    catalog(width: width, columns: 2)
                }
            }
            .navigationTitle(L10n.text("Community"))
            .navigationTitleFont(MobileEditorFont.navigationFont(size: 24))
            .navigationTitlePosition(.leading)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarColor(theme.editorColors.background)
            .navigationBarTrailingItems {
                if !model.games.isEmpty {
                    Button { Task { @MainActor in await model.reload() } } label: {
                        Text("\u{E863}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 24))
                            .foregroundColor(theme.editorColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .disabled(model.loading)
                    .accessibilityLabel(L10n.text("Refresh"))
                    .accessibilityIdentifier("AdaEditor.Community.Refresh")
                }
            }
            .navigate(for: EditorCommunityGame.self) { game in
                EditorCommunityDetailView(game: game, client: model.client, playingGame: _playingGame, openGame: openGame)
            }
        }
        .background(theme.editorColors.background.ignoresSafeArea())
        .task { await model.reload() }
    }

    private func firstPage(size: Size) -> some View {
        MobileEditorPageScrollView {
            VStack {
                if model.loading || (!model.hasLoaded && model.error == nil) {
                    MobileLibraryState(.busy, title: L10n.text("Loading worlds…"), detail: L10n.text("Connecting to the community.")) {
                        EmptyView()
                    }
                } else if let error = model.error {
                    MobileLibraryState(
                        .offline,
                        title: L10n.text("Couldn’t load the community"),
                        detail: L10n.tr(error)
                    ) {
                        MobileLibraryAction(label: L10n.text("Try again"), symbol: "\u{E5D5}") {
                            Task { @MainActor in await model.reload() }
                        }
                        .accessibilityIdentifier("AdaEditor.Community.Retry")
                    }
                } else {
                    MobileLibraryState(
                        .community,
                        title: L10n.text("No games yet"),
                        detail: L10n.text("Games published by other creators will appear here."),
                        viewport: size
                    ) {
                        MobileLibraryAction(label: L10n.text("Refresh"), symbol: "\u{E5D5}") {
                            Task { @MainActor in await model.reload() }
                        }
                        .accessibilityIdentifier("AdaEditor.Community.Refresh")
                    }
                }
            }
            .padding(.horizontal, 22)
            .frame(width: size.width)
            .frame(minHeight: max(0, size.height - 96))
            .accessibilityIdentifier("AdaEditor.Community.Status")
        }
    }

    private func catalog(width: Float, columns: Int) -> some View {
        let rows = rows(columns: columns)
        let cardWidth = max(0, (width - 44 - Float(columns - 1) * 14) / Float(columns))
        return MobileEditorPageScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(L10n.text("Discover worlds"))
                        .font(MobileEditorFont.navigationFont(size: 28))
                        .foregroundColor(theme.editorColors.text)
                    Text(L10n.text("Games created by the community."))
                        .font(.system(size: 15))
                        .foregroundColor(theme.editorColors.muted)
                }
                TextField(L10n.text("Search worlds and tags"), text: Binding(get: { model.query }, set: { model.query = $0 }))
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 15))
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangleShape(cornerRadius: 14).fill(theme.editorColors.surface))
                    .accessibilityIdentifier("AdaEditor.Community.Search")
                HStack(spacing: 10) {
                    sortButton("Recently added", popular: false)
                    sortButton("Most liked", popular: true)
                }
                if let error = model.error {
                    status("Couldn’t load the community", detail: error)
                    MobileLibraryAction(label: L10n.text("Try again")) {
                        Task { @MainActor in await model.reload() }
                    }
                    .disabled(model.loading)
                    .accessibilityIdentifier("AdaEditor.Community.Retry")
                } else if model.results.isEmpty {
                    MobileLibraryState(
                        .search,
                        title: L10n.text("No results"),
                        detail: L10n.text("Try another name or clear the search.")
                    ) {
                        MobileLibraryAction(label: L10n.text("Clear search")) { model.query = "" }
                            .accessibilityIdentifier("AdaEditor.Community.ClearSearch")
                    }
                }
                LazyVStack(rows.indices, id: \.self, alignment: .leading, spacing: 14, estimatedRowHeight: 220) { row in
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(rows[row]) { game in
                            gameCard(game, width: cardWidth).frame(width: cardWidth)
                        }
                        if rows[row].count < columns { Spacer() }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 120)
            .frame(width: width)
            .frame(maxWidth: .infinity)
        }
        .background(theme.editorColors.background)
    }

    private func rows(columns: Int) -> [[EditorCommunityGame]] {
        let games = model.results
        return stride(from: 0, to: games.count, by: columns).map {
            Array(games[$0..<min(games.count, $0 + columns)])
        }
    }

    private func sortButton(_ title: String, popular: Bool) -> some View {
        Button { model.popularFirst = popular } label: {
            Text(L10n.tr(title))
                .font(.system(size: 13))
                .foregroundColor(model.popularFirst == popular ? theme.editorColors.text : theme.editorColors.muted)
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangleShape(cornerRadius: 12).fill(model.popularFirst == popular ? theme.editorColors.surface : theme.editorColors.background))
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier(popular ? "AdaEditor.Community.Sort.Popular" : "AdaEditor.Community.Sort.Recent")
    }

    private func status(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.tr(title)).font(.system(size: 20)).foregroundColor(theme.editorColors.text)
            Text(L10n.tr(detail)).font(.system(size: 14)).foregroundColor(theme.editorColors.muted).lineLimit(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 24)
        .accessibilityIdentifier("AdaEditor.Community.Status")
    }

    private func gameCard(_ game: EditorCommunityGame, width: Float) -> some View {
        Button { path.append(game) } label: {
            VStack(alignment: .leading, spacing: 8) {
                EditorCommunityArtwork(url: game.coverURL, height: min(140, max(72, (width - 24) * 0.62)))
                Text(game.title)
                    .font(.system(size: 16))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    Text(game.tags.prefix(1).joined()).lineLimit(1)
                    Spacer(minLength: 0)
                    EditorCommunityLikes(count: game.likes)
                }
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: 18).fill(theme.editorColors.surface))
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Community.Game.\(game.id)")
    }
}

struct EditorCommunityDetailView: View {
    @Environment(\.theme) private var theme
    @State private var checking = false
    @State private var error: String?
    @State private var openingTask: Task<Void, Never>?
    let game: EditorCommunityGame
    let client: EditorCommunityClient
    @Binding var playingGame: EditorCommunityGame?
    let openGame: @MainActor @Sendable (URL) -> Bool

    var body: some View {
        MobileEditorPageScrollView {
            VStack(alignment: .leading, spacing: 22) {
                EditorCommunityArtwork(url: game.coverURL, height: 240)
                Text(game.title).font(AdaEditorTitleFont.font(size: 32)).foregroundColor(theme.editorColors.text).lineLimit(3)
                HStack {
                    Text(L10n.text("Community creation")).font(.system(size: 14))
                    Spacer()
                    EditorCommunityLikes(count: game.likes)
                }
                .foregroundColor(theme.editorColors.muted)
                Button(action: play) {
                    HStack(spacing: 8) {
                        if checking {
                            EditorFlipLoadingIndicator(size: 14, color: .white)
                            Text(L10n.text("Checking availability…"))
                        } else {
                            Text(game.runtime == .web ? L10n.text("Play in browser") : L10n.text("Play"))
                        }
                    }
                        .font(.system(size: 17))
                        .foregroundColor(.white)
                        .frame(height: 52)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangleShape(cornerRadius: 14).fill(theme.editorColors.blue))
                }
                .buttonStyle(DefaultButtonStyle())
                .disabled(checking)
                .accessibilityIdentifier("AdaEditor.Community.Play")
                if let error {
                    Text(L10n.tr(error)).font(.system(size: 14)).foregroundColor(theme.editorColors.muted).lineLimit(4)
                        .accessibilityIdentifier("AdaEditor.Community.PlayError")
                }
                Text(L10n.text("About this world")).font(.system(size: 22)).foregroundColor(theme.editorColors.text)
                Text(game.description).font(.system(size: 16)).foregroundColor(theme.editorColors.text)
                if !game.tags.isEmpty {
                    Text(game.tags.joined(separator: " · ")).font(.system(size: 13)).foregroundColor(theme.editorColors.purple).lineLimit(3)
                }
                if !game.screenshotURLs.isEmpty {
                    Text(L10n.text("Screenshots")).font(.system(size: 22)).foregroundColor(theme.editorColors.text)
                    ForEach(game.screenshotURLs.indices, id: \.self) { index in
                        EditorCommunityArtwork(url: game.screenshotURLs[index], height: 200)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: 800, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.editorColors.background)
        .navigationTitle(game.title)
        .navigationTitleFont(AdaEditorTitleFont.font(size: 18))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarColor(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.Community.Detail")
        .onDisappear { openingTask?.cancel() }
    }

    private func play() {
        guard !checking else {
            return
        }
        checking = true
        error = nil
        openingTask = Task { @MainActor in
            defer { checking = false }
            do {
                let current = try await client.game(id: game.id)
                try Task.checkCancellation()
                switch current.runtime {
                case .web: error = openGame(current.playURL) ? nil : "Could not open this world in your browser."
                case .adaScript:
                    error = nil
                    playingGame = current
                }
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                self.error = error is URLError ? "Check your connection and try again." : error.localizedDescription
            }
        }
    }
}

private struct EditorCommunityLikes: View {
    @Environment(\.theme) private var theme
    let count: Int64

    var body: some View {
        HStack(spacing: 5) {
            EditorCommunityHeart()
                .fill(theme.editorColors.purple)
                .frame(width: 16, height: 16)
            Text("\(count)").font(.system(size: 12)).lineLimit(1)
        }
        .accessibilityIdentifier("AdaEditor.Community.Likes.\(count)")
    }
}

private struct EditorCommunityHeart: Shape {
    typealias AnimatableData = EmptyAnimatableData

    func path(in rect: Rect) -> Path {
        func point(_ x: Float, _ y: Float) -> Point {
            Point(rect.minX + x * rect.width, rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0.5, 0.92))
        path.addCurve(to: point(0.07, 0.39), control1: point(0.37, 0.8), control2: point(0.07, 0.61))
        path.addCurve(to: point(0.5, 0.24), control1: point(0.07, 0.08), control2: point(0.37, 0.02))
        path.addCurve(to: point(0.93, 0.39), control1: point(0.63, 0.02), control2: point(0.93, 0.08))
        path.addCurve(to: point(0.5, 0.92), control1: point(0.93, 0.61), control2: point(0.63, 0.8))
        path.closeSubpath()
        return path
    }
}
