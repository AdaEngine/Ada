@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

/// Shared first-use and search states live directly on the mobile background.
struct MobileLibraryState<Action: View>: View {
    enum Kind { case projects, community, search, offline, busy }

    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    let kind: Kind
    let title: String
    let detail: String
    let action: Action
    private let horizontal: Bool

    init(
        _ kind: Kind,
        title: String,
        detail: String,
        viewport: Size? = nil,
        @ViewBuilder action: () -> Action
    ) {
        horizontal = viewport.map { $0.width >= 540 && $0.height < 440 } ?? false
        self.kind = kind
        self.title = title
        self.detail = detail
        self.action = action()
    }

    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: 12) {
                    illustration
                    message
                        .frame(width: 312)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(spacing: 18) {
                    illustration
                    message
                }
                .padding(.vertical, 16)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var illustration: some View {
        switch kind {
        case .projects, .community:
            MobileLibraryIllustration(world: kind == .community)
                .frame(width: 196, height: 148)
        case .busy:
            EditorFlipLoadingIndicator(size: 24, color: theme.editorColors.blue)
                .frame(height: 76)
        case .search, .offline:
            Text(kind == .search ? "\u{E8B6}" : "\u{E2C1}")
                .font(AdaEditorMaterialSymbolFont.font(size: 40))
                .foregroundColor(theme.editorColors.blue)
                .frame(width: 84, height: 84)
                .background(Circle().fill(theme.editorColors.blue.opacity(0.16)))
        }
    }

    private var message: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(MobileEditorFont.navigationFont(size: 23 * textScale))
                .foregroundColor(theme.editorColors.text)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 15 * textScale))
                .foregroundColor(theme.editorColors.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 292, minHeight: horizontal ? 36 * Float(textScale) : 0)
                .padding(.top, 10)
            action.padding(.top, horizontal ? 14 : 23)
        }
    }
}

struct MobileLibraryAction: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    let label: String
    var symbol: String?
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol {
                    Text(symbol).font(AdaEditorMaterialSymbolFont.font(size: 21))
                }
                Text(label).font(.system(size: 15 * textScale, weight: .semibold))
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 24))
        .background(CapsuleShape().fill(primary ? theme.editorColors.blue : theme.editorColors.surface))
        .accessibilityLabel(label)
    }
}

struct MobileLibraryIllustration: View {
    let world: Bool
    @State private var illustration: Image?

    var body: some View {
        ZStack {
            if let illustration {
                illustration.resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: 156, height: 156)
        .allowsHitTesting(false)
        .task {
            let image = await Self.artwork(world: world)
            guard !Task.isCancelled else {
                return
            }
            await MainActor.run { illustration = image }
        }
    }

    nonisolated private static let projects = load("MobileProjects")
    nonisolated private static let community = load("MobileCommunity")

    @concurrent
    nonisolated private static func artwork(world: Bool) async -> Image? {
        world ? community : projects
    }

    nonisolated static func load(_ name: String) -> Image? {
        let bundle = Bundle.editor
        let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Assets/Icons")
            ?? bundle.url(forResource: name, withExtension: "png")
        guard let url, var image = try? Image(contentsOf: url) else {
            return nil
        }
        image.samplerDescription = SamplerDescriptor(minFilter: .linear, magFilter: .linear)
        return image
    }
}
