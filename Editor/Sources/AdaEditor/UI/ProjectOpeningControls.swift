@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

struct ProjectOpeningLayout {
    static let usesNavigationSplitView = false
    static let detailUsesSearchable = false
    static let windowWidth: Float = 1024
    static let windowHeight: Float = 700
    static let sidebarWidth = AdaEngineStyleLayoutMetrics(size: Size(width: windowWidth, height: windowHeight)).toolStripWidth
    static let explorerWidth: Float = 320
    static let detailWidth = windowWidth - sidebarWidth - explorerWidth
    static let detailPadding: Float = 32
    static let detailBottomPadding: Float = 16
    static let detailContentWidth: Float = 560
    static let previewHeight: Float = 160
    static let detailRowHeight: Float = 32
    static let detailsRowCount: Float = 5
    static let actionButtonHeight: Float = 32
    static let actionButtonSpacing: Float = 8
    static let detailActionButtonCount = 0
    static let searchUsesGradient = false
    static let searchCapsuleWidth = explorerWidth - 32
    static let searchCapsuleHeight: Float = 28
    static let searchBottomPadding: Float = 12
    static let trafficLightOffsetY: Float = 8
    static let logoTopPadding: Float = 16

    static var columnsWidth: Float { sidebarWidth + explorerWidth + detailWidth }
    static var fixedDetailContentHeight: Float {
        28 + previewHeight + detailRowHeight * detailsRowCount + 3 * 16
    }

    let touch: Bool
    var stripWidth: Float { touch ? 56 : Self.sidebarWidth }
    var listWidth: Float { touch ? 268 : Self.explorerWidth }
    var headerHeight: Float { touch ? 60 : 36 }
    var fieldHeight: Float { touch ? 44 : Self.searchCapsuleHeight }
    var bodySize: Double { touch ? 14 : 13 }
}

struct ProjectOpeningButton: View {
    let title: String
    var icon: String?
    var prominent = false
    var selected = false
    var height: Float = ProjectOpeningLayout.actionButtonHeight
    var width: Float?
    var expands = false
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.userInterfaceIdiom) private var idiom
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let colors = theme.editorColors
        let touch = idiom != .desktop
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol = selected ? "\u{E5CA}" : icon {
                    Text(verbatim: symbol)
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(enabled ? colors.controlInfo : colors.muted)
                }
                Text(verbatim: title)
                    .font(.system(size: touch ? 14 : 12))
                    .foregroundColor(enabled ? colors.text : colors.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, height < ProjectOpeningLayout.actionButtonHeight ? 9 : 12)
            .frame(width: width, height: touch ? max(44, height) : height)
            .frame(minWidth: touch ? 44 : nil, maxWidth: expands ? .infinity : nil)
        }
        .buttonStyle(ProjectOpeningButtonStyle(colors: colors, accented: prominent || selected, enabled: enabled))
        .accessibilityLabel(selected ? "\(title), \(L10n.tr("Selected"))" : title)
    }
}

/// A single stroke and fill for commands, including persistent provider selection.
private struct ProjectOpeningButtonStyle: ButtonStyle {
    let colors: EditorThemeColors
    let accented: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let focused = enabled && configuration.state.contains(.focused)
        let active = enabled && accented
        let shape = RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
        let fill = active
            ? colors.blue.opacity(configuration.isPressed ? 0.36 : configuration.isHighlighted ? 0.28 : 0.20)
            : !enabled ? colors.surfaceElevated : configuration.isPressed ? colors.border : configuration.isHighlighted ? colors.border.opacity(0.65) : colors.surface
        return configuration.label
            .background(shape.fill(fill))
            .overlay {
                shape.stroke(focused ? colors.controlInfo : active ? colors.blue : colors.border, lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }
}

struct ProjectOpeningTextField: View {
    let label: String
    let placeholder: String
    let text: Binding<String>
    var invalid = false
    var onSubmit: (() -> Void)?

    @Environment(\.theme) private var theme
    @Environment(\.userInterfaceIdiom) private var idiom
    @State private var focused = false

    var body: some View {
        let layout = ProjectOpeningLayout(touch: idiom != .desktop)
        let colors = theme.editorColors
        let shape = RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
        TextField(placeholder, text: text, onSubmit: onSubmit)
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: layout.bodySize))
            .foregroundColor(colors.text)
            .accessibilityLabel(label)
            .frame(height: layout.fieldHeight)
            .frame(minWidth: 0, maxWidth: .infinity)
            .background(shape.fill(colors.surfaceElevated))
            .overlay {
                shape.stroke(invalid ? colors.controlDestructive : focused ? colors.blue : colors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onContainedFocusChange { focused = $0 }
    }
}

struct ProjectOpeningListRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let selected: Bool
    var available = true
    var badge: String?
    var wraps = false
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.userInterfaceIdiom) private var idiom

    var body: some View {
        let colors = theme.editorColors
        let layout = ProjectOpeningLayout(touch: idiom != .desktop)
        let secondary = colors.text.opacity(0.74)
        let trailing: Float = (badge == nil ? 0 : 38) + (selected ? 24 : 0)
        let labelWidth = layout.listWidth - 24 - 18 - 8 - trailing
        let minimumHeight: Float = wraps ? (layout.touch ? 86 : 68) : (layout.touch ? 56 : 48)
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: icon)
                    .font(AdaEditorMaterialSymbolFont.font(size: AdaEngineStyleLayoutSpec.workspaceIconSize))
                    .foregroundColor(available ? colors.controlInfo : secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(.system(size: layout.bodySize))
                        .foregroundColor(available ? colors.text : secondary)
                        .lineLimit(2)
                        .frame(width: labelWidth, alignment: .leading)
                    Text(verbatim: subtitle)
                        .font(.system(size: layout.touch ? 12 : 11))
                        .foregroundColor(secondary)
                        .lineBreakMode(wraps ? .byWordWrapping : .byCharWrapping)
                        .lineLimit(wraps ? 3 : 2)
                        .frame(width: labelWidth, alignment: .leading)
                }
                if let badge {
                    Text(verbatim: badge)
                        .font(.system(size: 11))
                        .foregroundColor(colors.controlInfo)
                        .frame(width: 30, alignment: .trailing)
                }
                if selected {
                    Text(verbatim: "\u{E5CA}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(colors.controlInfo)
                        .frame(width: 16)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(width: layout.listWidth, alignment: .leading)
            .frame(minHeight: minimumHeight, alignment: .leading)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 0))
        .background(selected ? colors.blue.opacity(0.20) : .clear)
        .accessibilityLabel(accessibleName)
        .disabled(!available)
    }

    private var accessibleName: String {
        var labels = [title, subtitle]
        if let badge { labels.append(badge) }
        if selected { labels.append(L10n.tr("Selected")) }
        if !available { labels.append(L10n.tr("Unavailable")) }
        return labels.joined(separator: ", ")
    }
}
