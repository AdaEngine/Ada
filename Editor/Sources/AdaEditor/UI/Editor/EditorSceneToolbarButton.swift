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
    let action: () -> Void

    @State private var isHovered = false
    @State private var isFocused = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(symbol)
                .font(emphasized ? AdaEditorMaterialSymbolFont.toolbarFont(for: symbol) : AdaEditorMaterialSymbolFont.font(size: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? AdaEngineStyleLayoutSpec.workspaceIconSize : 17))
                .foregroundColor(tint ?? (isSelected ? theme.editorColors.blue : theme.editorColors.text))
                .frame(width: size ?? (compact ? (AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 24) : 28), height: size ?? 26)
        }
        .buttonStyle(EditorPickerRowButtonStyle(
            theme: theme,
            selectionColor: isSelected ? theme.editorColors.blue.opacity(0.14) : restingFill,
            cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius
        ))
        .disabled(!isEnabled)
        .overlay(anchor: .topTrailing) {
            if showsTooltip && (isHovered || isFocused) {
                Text(L10n.tr(title))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
                    .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 5) }
                    .offset(y: (size ?? 26) + 6)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("\(identifier).Tooltip")
            }
        }
        .onHover { isHovered = $0 }
        .onContainedFocusChange { isFocused = $0 }
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier(identifier)
    }
}
