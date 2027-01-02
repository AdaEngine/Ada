@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

@MainActor
@ViewBuilder
func adaEditorPanelBorder(theme: Theme, cornerRadius: Float) -> some View {
    if cornerRadius > 0 {
        RoundedRectangleShape(cornerRadius: cornerRadius)
            .stroke(theme.editorColors.border, lineWidth: 1)
            .allowsHitTesting(false)
    }
}

@MainActor
struct EditorPanelClip: ViewModifier {
    let cornerRadius: Float

    @ViewBuilder
    func body(content: Content) -> some View {
        if cornerRadius > 0 {
            content.mask(RoundedRectangleShape(cornerRadius: cornerRadius))
        } else {
            content.mask(RectangleShape())
        }
    }
}

@MainActor
struct EditorWorkspaceHeader: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .background(AdaEngineStyleLayoutSpec.usesCompactWorkspace ? theme.editorColors.surface : .clear)
            .overlay(anchor: .bottom) {
                if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                    RectangleShape().fill(theme.editorColors.border).frame(height: 1).allowsHitTesting(false)
                }
            }
    }
}

@MainActor
struct EditorWorkspaceTabChrome: ViewModifier {
    let isSelected: Bool
    var isDropTarget = false
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        let colors = theme.editorColors
        let selectedBackground = compact ? colors.surfaceElevated : colors.surface
        let tabBackground = compact ? colors.surface : colors.surfaceElevated
        return content
            .background(
                RoundedRectangleShape(cornerRadius: compact ? 0 : 5)
                    .fill(isSelected ? selectedBackground : tabBackground)
            )
            .overlay {
                if !compact || isDropTarget {
                    RoundedRectangleShape(cornerRadius: compact ? 0 : 5)
                        .stroke(
                            isDropTarget ? colors.blue : isSelected ? colors.blue.opacity(0.72) : colors.border.opacity(0.52),
                            lineWidth: isDropTarget ? 2 : 1
                        )
                        .allowsHitTesting(false)
                }
            }
            .overlay(anchor: .trailing) {
                if compact {
                    RectangleShape().fill(colors.border).frame(width: 1).allowsHitTesting(false)
                }
            }
            .overlay(anchor: .bottom) {
                if compact && isSelected {
                    RectangleShape().fill(colors.blue).frame(height: 2).allowsHitTesting(false)
                }
            }
    }
}

enum AdaEditorTitleFont {
    private static let resource: FontResource? = {
        guard
            let fontURL = Foundation.Bundle.editor.url(
                forResource: "CalSans-Regular",
                withExtension: "ttf",
                subdirectory: "Assets/Fonts"
            )
        else {
            return nil
        }

        return FontResource.custom(fontPath: fontURL)
    }()

    static func font(size: Double) -> Font {
        guard let resource else {
            return .system(size: size)
        }

        return Font(fontResource: resource, pointSize: size)
    }
}

@MainActor
func adaEditorPanelTitle(_ title: String, trailing: String, theme: Theme) -> some View {
    let colors = theme.editorColors
    return HStack(spacing: 8) {
        Text(L10n.tr(title))
            .font(.system(size: 12))
            .foregroundColor(colors.muted)
            .lineLimit(1)
        if !trailing.isEmpty {
            Text(trailing)
                .font(.system(size: 11))
                .foregroundColor(colors.muted)
                .lineLimit(1)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        } else {
            Spacer()
        }
    }
    .padding(.horizontal, 12)
    .frame(height: 34)
}

@MainActor
func adaEditorInspectorTitle(theme: Theme) -> some View {
    HStack {
        Text(L10n.text("Inspector"))
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(theme.editorColors.text)
        Spacer()
    }
    .padding(.horizontal, 12)
    .frame(height: AdaEngineStyleLayoutSpec.workspaceHeaderHeight)
    .modifier(EditorWorkspaceHeader())
}

@MainActor
func adaEditorToolbarPill(_ text: String, active: Bool, theme: Theme) -> some View {
    let colors = theme.editorColors
    return Text(text)
        .font(.system(size: 12))
        .foregroundColor(active ? colors.blue : colors.text)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangleShape(cornerRadius: 7).fill(active ? colors.blue.opacity(0.16) : colors.background))
        .overlay { RoundedRectangleShape(cornerRadius: 7).stroke(colors.border, lineWidth: 1) }
}

@MainActor
func adaEditorStripButton(
    _ item: EditorToolStripItem,
    active: Bool,
    theme: Theme,
    accent: Color? = nil,
    tooltipEdge: EditorToolStripTooltipEdge = .left,
    action: @escaping () -> Void = {}
) -> some View {
    EditorToolStripButton(
        item: item,
        active: active,
        theme: theme,
        accent: accent,
        tooltipEdge: tooltipEdge,
        action: action
    )
}

enum EditorToolStripTooltipEdge: Equatable {
    case left
    case right
}

private struct EditorToolStripButton: View {
    let item: EditorToolStripItem
    let active: Bool
    let theme: Theme
    let accent: Color?
    let tooltipEdge: EditorToolStripTooltipEdge
    let action: () -> Void

    @State private var isHovered = false
    @State private var isFocused = false

    var body: some View {
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        let size: Float = compact ? 26 : 34
        Button(action: action) {
            Text(item.icon)
                .font(AdaEditorMaterialSymbolFont.font(size: compact ? EditorAppearanceSettings.shared.sidebarIconSize : 21))
                .frame(width: size, height: size)
        }
        .buttonStyle(
            AdaEditorStripButtonStyle(
                active: active,
                hovered: isHovered,
                theme: theme,
                accent: accent
            )
        )
        .overlay {
            if isHovered || isFocused {
                HStack(spacing: 8) {
                    if tooltipEdge == .left {
                        tooltipLabel
                        Spacer(minLength: 0)
                    } else {
                        Spacer(minLength: 0)
                        tooltipLabel
                    }
                }
                .frame(width: 220)
                .offset(x: tooltipEdge == .left ? 135 : -135)
                .zIndex(10)
                .allowsHitTesting(false)
            }
        }
        .onHover { isHovered = $0 }
        .onContainedFocusChange { isFocused = $0 }
        .accessibilityLabel(L10n.tr(item.title))
        .accessibilityIdentifier("AdaEditor.ToolStrip.\(item.identifier)")
    }

    private var tooltipLabel: some View {
        HStack(spacing: 8) {
            Text(L10n.tr(item.title)).foregroundColor(theme.editorColors.text)
            if AdaEngineStyleLayoutSpec.usesCompactWorkspace, let shortcut = EditorWorkspaceShortcut.toolStrip[item.identifier] {
                Text(verbatim: shortcut.label).foregroundColor(theme.editorColors.muted)
            }
        }
            .font(.system(size: 13))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangleShape(cornerRadius: 5)
                    .fill(theme.editorColors.surfaceElevated)
            )
            .overlay {
                RoundedRectangleShape(cornerRadius: 5)
                    .stroke(theme.editorColors.border, lineWidth: 1)
            }
            .accessibilityIdentifier("AdaEditor.ToolStrip.Tooltip.\(item.identifier)")
    }
}

enum AdaEditorMaterialSymbolFont {
    static let codepoints: [UInt32] = [
        0xE000, 0xE5C5, 0xE834, 0xE835, 0xE836,
        0xE7F4,
        0xE001,
        0xE029,
        0xE02C,
        0xE034,
        0xE037,
        0xE1B1, 0xE324, 0xE042, 0xE1C1, 0xE30A, 0xE32C, 0xE5C4, 0xE5D1,
        0xE044,
        0xE045,
        0xE047,
        0xE04F,
        0xE050,
        0xE0CA,
        0xE0F0,
        0xE145,
        0xE14C,
        0xE14D,
        0xE150,
        0xE153,
        0xE14F,
        0xE15A,
        0xE15B,
        0xE157,
        0xE161,
        0xE163,
        0xE166,
        0xE167,
        0xE256,
        0xE2C1,
        0xE2C4,
        0xE258,
        0xE25A,
        0xE264,
        0xE24B,
        0xE24D,
        0xE2C7,
        0xE2C8,
        0xE002,
        0xE30C,
        0xE30F,
        0xE312,
        0xE322,
        0xE325,
        0xE32F,
        0xE894,
        0xF4C5,
        0xE3A5,
        0xE3AE,
        0xE3AF,
        0xE3B6,
        0xE3B7,
        0xE3B4,
        0xE3C9,
        0xE3E7,
        0xE3EC,
        0xE3F4,
        0xE40A,
        0xE429,
        0xE48F,
        0xE53B,
        0xE55B,
        0xE55C,
        0xE566,
        0xE564,
        0xE56B,
        0xE5C8,
        0xE5CA,
        0xE5CB,
        0xE5CC,
        0xE569,
        0xE5CD,
        0xE5CE,
        0xE5CF,
        0xE5D0,
        0xE5D2,
        0xE5D3,
        0xE5D4,
        0xE5D5,
        0xE5D6,
        0xE5D7,
        0xE5D8,
        0xE5DA,
        0xE5DB,
        0xE65F,
        0xE6D0,
        0xE71C,
        0xE80B,
        0xE853,
        0xE863,
        0xE868,
        0xE869,
        0xE86C,
        0xE86F,
        0xE871,
        0xE872,
        0xE873,
        0xE879,
        0xE87B,
        0xE88E,
        0xE896,
        0xE897,
        0xE89E,
        0xE89F,
        0xE8B5,
        0xE8B6,
        0xE8B8,
        0xE8E2,
        0xE8F0,
        0xE8F1,
        0xE8F4,
        0xE8F5,
        0xE8FF,
        0xE900,
        0xE913,
        0xE925,
        0xE949,
        0xE97A,
        0xE9C9,
        0xEA0B,
        0xEA23,
        0xEAD5,
        0xEB82,
        0xEB8E,
        0xEF42,
        0xEF4F,
        0xEFC9,
        0xF0D3,
        0xF1C4,
        0xF20E,
        0xF720,
        0xF891,
        0xF897,
    ]

    static let fontURL = Foundation.Bundle.editor.url(
        forResource: "MaterialSymbolsRounded-Regular",
        withExtension: "ttf",
        subdirectory: "Assets/Fonts"
    )

    private static let resource: FontResource? = {
        guard let fontURL else {
            return nil
        }
        return FontResource.custom(
            fontPath: fontURL,
            emFontScale: 96,
            includeDefaultCharset: false,
            additionalCodepoints: codepoints
        )
    }()

    static func font(size: Double) -> Font {
        guard let resource else {
            return .system(size: size)
        }

        return Font(fontResource: resource, pointSize: size)
    }

    private static let boldCodepoints: [UInt32] = [
        0xE034, 0xE037, 0xE045, 0xE047, 0xE145, 0xE256, 0xE3A5, 0xE3AF,
        0xE2C7, 0xE2C8, 0xE429, 0xE5CF, 0xE868, 0xE863, 0xE873, 0xE87B, 0xE89F, 0xE8B8
    ]

    private static let boldResource = Foundation.Bundle.editor.url(
        forResource: "MaterialSymbolsRounded-Bold", withExtension: "ttf", subdirectory: "Assets/Fonts"
    ).flatMap {
        FontResource.custom(fontPath: $0, emFontScale: 96, includeDefaultCharset: false, additionalCodepoints: boldCodepoints)
    }

    static func menuSymbol(_ glyph: String) -> MenuItem.Symbol {
        MenuItem.Symbol(glyph: glyph, font: font(size: 16), fontURL: fontURL)
    }

    static func projectFileFont(for symbol: String, size: Double) -> Font {
        switch symbol {
        case EditorProjectTreeIcon.folder, EditorProjectTreeIcon.folderOpen, EditorProjectTreeIcon.description:
            toolbarFont(for: symbol, size: size)
        default:
            font(size: size)
        }
    }

    static func toolbarFont(for symbol: String, size: Double = 18) -> Font {
        guard let code = symbol.unicodeScalars.first?.value, boldCodepoints.contains(code), let boldResource else {
            return font(size: size)
        }
        return Font(fontResource: boldResource, pointSize: size)
    }
}

struct EditorChromeHoverButtonStyle: ButtonStyle {
    let theme: Theme
    var cornerRadius: Float = AdaEngineStyleLayoutSpec.workspaceControlRadius

    func makeBody(configuration: Configuration) -> some View {
        let focused = configuration.state.isEnabled && configuration.state.contains(.focused)
        let highlighted = configuration.state.isEnabled && (configuration.isHighlighted || configuration.isPressed)
        return configuration.label
            .background(
                RoundedRectangleShape(cornerRadius: cornerRadius)
                    .fill(highlighted ? theme.editorColors.text.opacity(configuration.isPressed ? 0.16 : 0.10) : Color.clear)
            )
            .overlay {
                if focused {
                    RoundedRectangleShape(cornerRadius: cornerRadius)
                        .stroke(theme.editorColors.blue, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct AdaEditorStripButtonStyle: ButtonStyle {
    let active: Bool
    let hovered: Bool
    let theme: Theme
    let accent: Color?

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let accentColor = accent ?? colors.blue
        let isHighlighted = hovered || configuration.state.isHighlighted || configuration.state.isSelected
        let focused = configuration.state.contains(.focused)
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        let radius: Float = compact ? AdaEngineStyleLayoutSpec.workspaceControlRadius : 7
        let background = active
            ? accentColor.opacity(isHighlighted ? 0.30 : 0.20)
            : isHighlighted ? colors.surfaceElevated : .clear

        return configuration.label
            .foregroundColor(active ? accentColor : (isHighlighted ? colors.text : colors.muted))
            .background(
                RoundedRectangleShape(cornerRadius: radius)
                    .fill(background)
            )
            .overlay {
                if configuration.isPressed {
                    RoundedRectangleShape(cornerRadius: radius).fill(colors.text.opacity(0.12)).allowsHitTesting(false)
                }
                if focused {
                    RoundedRectangleShape(cornerRadius: radius).stroke(accentColor, lineWidth: 1).allowsHitTesting(false)
                }
            }
    }
}
