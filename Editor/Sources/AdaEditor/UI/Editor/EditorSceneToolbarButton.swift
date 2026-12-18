@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

/// Compact scene actions keep their descriptions in a tooltip below the header.
struct EditorSceneToolbarButton: View {
    let title: String
    let symbol: String
    let identifier: String
    var isSelected = false
    var isEnabled = true
    var compact = false
    var tint: Color?
    var restingFill: Color = .clear
    var size: Float?
    var showsTooltip = true
    var emphasized = false
    var shortcut: String?
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        let iconSize: Double = AdaEngineStyleLayoutSpec.usesCompactWorkspace ? AdaEngineStyleLayoutSpec.workspaceIconSize : 17
        Button(action: action) {
            Text(symbol)
                .font(emphasized ? AdaEditorMaterialSymbolFont.toolbarFont(for: symbol) : AdaEditorMaterialSymbolFont.font(size: iconSize))
                .foregroundColor(tint ?? (isSelected ? theme.editorColors.blue : theme.editorColors.text))
                .frame(width: size ?? (compact ? (AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 24) : 28), height: size ?? 26)
        }
        .buttonStyle(EditorPickerRowButtonStyle(
            theme: theme,
            selectionColor: isSelected ? theme.editorColors.blue.opacity(0.14) : restingFill,
            cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius
        ))
        .disabled(!isEnabled)
        .editorCommandHelp(title, shortcut: shortcut, offset: (size ?? 26) + 6, isEnabled: showsTooltip, identifier: "\(identifier).Tooltip")
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    @MainActor
    func editorCommandHelp(
        _ title: String,
        shortcut: String? = nil,
        localizesTitle: Bool = true,
        anchor: AnchorPoint = .topTrailing,
        offset: Float = 32,
        isEnabled: Bool = true,
        identifier: String = "AdaEditor.CommandTooltip"
    ) -> some View {
        modifier(EditorCommandHelp(
            title: title,
            shortcut: shortcut,
            localizesTitle: localizesTitle,
            anchor: anchor,
            offset: offset,
            isEnabled: isEnabled,
            identifier: identifier
        ))
    }
}

@MainActor
private struct EditorCommandHelp: ViewModifier {
    let title: String
    let shortcut: String?
    let localizesTitle: Bool
    let anchor: AnchorPoint
    let offset: Float
    let isEnabled: Bool
    let identifier: String
    @Environment(\.theme) private var theme
    @State private var hovered = false
    @State private var focused = false

    func body(content: Content) -> some View {
        content
            .overlay(anchor: anchor) {
                if isEnabled && (hovered || focused) {
                    HStack(spacing: 8) {
                        Text(localizesTitle ? L10n.tr(title) : title).foregroundColor(theme.editorColors.text)
                        if let shortcut {
                            Text(verbatim: shortcut).foregroundColor(theme.editorColors.muted)
                        }
                    }
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
                    .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 5) }
                    .offset(y: offset)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier(identifier)
                }
            }
            .onHover { hovered = $0 }
            .onContainedFocusChange { focused = $0 }
    }
}
