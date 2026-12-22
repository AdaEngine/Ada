@_spi(AdaEngine) import AdaEngine
import Foundation

/// The Tweaks tab: every tweak group of the project and its controls for the open scene.
struct EditorTweaksSidebar: View {
    let model: EditorTweaksViewModel
    let isPlaying: Bool
    /// Opens Agent Chat with an editable, unsent request.
    let onAskAgent: (String) -> Void
    let onOpenScene: (String) -> Void

    @Environment(\.theme) private var theme
    @Environment(\.metrics) private var metrics

    static var addRequest: String {
        L10n.tr("Make a tweak in this scene that lets me adjust: ")
    }

    var body: some View {
        GeometryReader { geometry in
            content(isNarrow: geometry.size.width < 300)
        }
        .background(
            RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                .fill(theme.editorColors.surfaceElevated)
        )
        .mask(RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { model.isVisible = true }
        .onDisappear { model.isVisible = false }
        .accessibilityIdentifier("AdaEditor.Tweaks")
    }

    private func content(isNarrow: Bool) -> some View {
        let colors = theme.editorColors
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.text("Tweaks")).font(.system(size: 14, weight: .bold)).foregroundColor(colors.text)
                Spacer()
                EditorTweakIconButton(icon: "\u{E145}", title: L10n.tr("Ask the agent to add a tweak"), identifier: "AdaEditor.Tweaks.Add") {
                    onAskAgent(Self.addRequest)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: AdaEngineStyleLayoutSpec.workspaceHeaderHeight)
            .modifier(EditorWorkspaceHeader())
            if isPlaying {
                Text(L10n.text("Play is running. Changes apply after you restart it."))
                    .font(.system(size: 11))
                    .foregroundColor(colors.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.blue.opacity(0.16))
                    .accessibilityIdentifier("AdaEditor.Tweaks.PlayNotice")
            }
            if let problem = model.problem {
                Text(verbatim: L10n.text(problem.reason))
                    .font(.system(size: 11))
                    .foregroundColor(colors.danger)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("AdaEditor.Tweaks.Problem")
            }
            if model.files.isEmpty {
                emptyState
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.files) { file in
                            EditorTweakGroupView(model: model, file: file, isNarrow: isNarrow, onAskAgent: onAskAgent, onOpenScene: onOpenScene)
                            RectangleShape().fill(colors.border).frame(height: 1)
                        }
                        askButton.padding(12)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("\u{E429}").font(AdaEditorMaterialSymbolFont.font(size: 24)).foregroundColor(theme.editorColors.muted)
            Text(L10n.text("No tweaks yet")).font(.system(size: 13, weight: .semibold)).foregroundColor(theme.editorColors.text)
            Text(L10n.text("Tell the agent what you want to adjust."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            askButton
        }
        .padding(16)
        .frame(maxWidth: .infinity)
    }

    private var askButton: some View {
        Button {
            onAskAgent(Self.addRequest)
        } label: {
            HStack(spacing: 6) {
                Text("\u{E65F}").font(AdaEditorMaterialSymbolFont.font(size: 14)).foregroundColor(theme.editorColors.purple)
                Text(L10n.text("Ask the agent")).font(.system(size: 12))
            }
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors))
        .accessibilityIdentifier("AdaEditor.Tweaks.Ask")
    }
}

/// A quiet icon button that shows a surface and its name on hover.
struct EditorTweakIconButton: View {
    let icon: String
    let title: String
    let identifier: String
    let action: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(icon)
                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                .foregroundColor(theme.editorColors.text)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .overlay {
            if isHovered {
                Text(verbatim: title)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
                    .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1) }
                    .offset(x: -90, y: 24)
                    .zIndex(10)
                    .allowsHitTesting(false)
            }
        }
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}
