@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Observation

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
        EditorCommandHelp(
            contentView: self,
            title: title,
            shortcut: shortcut,
            localizesTitle: localizesTitle,
            anchor: anchor,
            offset: offset,
            isEnabled: isEnabled,
            identifier: identifier
        )
    }
}

@MainActor
private struct EditorCommandHelp<Content: View>: View {
    let contentView: Content
    let title: String
    let shortcut: String?
    let localizesTitle: Bool
    let anchor: AnchorPoint
    let offset: Float
    let isEnabled: Bool
    let identifier: String
    @Environment(\.viewportToolbarHelp) private var host
    @State private var hovered = false
    @State private var focused = false

    private var hint: EditorToolbarHint {
        EditorToolbarHint(title: localizesTitle ? L10n.tr(title) : title, shortcut: shortcut, identifier: identifier)
    }

    var body: some View {
        contentView
            .overlay(anchor: anchor) {
                if isEnabled, let host {
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { host.positions[identifier] = { geometry.frame(in: .global).midX } }
                            .onDisappear { host.remove(identifier) }
                    }
                    .allowsHitTesting(false)
                } else if isEnabled && (hovered || focused) {
                    hint.offset(y: offset)
                }
            }
            .onChange(of: title) { _, _ in
                if let host, isEnabled {
                    if host.hover?.identifier == identifier { host.hover = hint }
                    if host.focus?.identifier == identifier { host.focus = hint }
                }
            }
            .onHover { active in
                if let host, isEnabled {
                    if active { host.hover = hint } else if host.hover?.identifier == identifier { host.hover = nil }
                } else { hovered = active }
            }
            .onContainedFocusChange { active in
                if let host, isEnabled {
                    if active { host.focus = hint } else if host.focus?.identifier == identifier { host.focus = nil }
                } else { focused = active }
            }
    }
}

private struct EditorToolbarHint: View {
    let title: String
    let shortcut: String?
    let identifier: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundColor(theme.editorColors.text)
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
        .allowsHitTesting(false)
        .accessibilityIdentifier(identifier)
    }
}

private extension EnvironmentValues {
    @Entry var viewportToolbarHelp: EditorToolbarHelp?
}

@MainActor
@Observable
private final class EditorToolbarHelp {
    var hover: EditorToolbarHint?
    var focus: EditorToolbarHint?
    @ObservationIgnored var positions: [String: () -> Float] = [:]

    func remove(_ id: String) {
        positions[id] = nil
        if hover?.identifier == id { hover = nil }
        if focus?.identifier == id { focus = nil }
    }
}

/// Keep help outside the scrollable toolbar and its height-constrained layout.
struct EditorViewportToolbar<Content: View>: View {
    let height: Float
    @ViewBuilder var content: (Float) -> Content
    @State private var help = EditorToolbarHelp()

    var body: some View {
        GeometryReader { geometry in
            content(geometry.size.width)
                .environment(\.viewportToolbarHelp, help)
                .frame(width: geometry.size.width, height: height)
        }
        .frame(height: height)
        .overlay(anchor: .top) {
            GeometryReader { geometry in
                EditorToolbarHintLayer(help: help, frame: geometry.frame(in: .global), height: height)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Observe only the label. Changing hover must leave the pointer target mounted.
private struct EditorToolbarHintLayer: View {
    let help: EditorToolbarHelp
    let frame: Rect
    let height: Float

    var body: some View {
        if let hint = help.hover ?? help.focus {
            let position = (help.positions[hint.identifier]?() ?? frame.midX) - frame.minX
            let margin = min(frame.width * 0.5, 120)
            let trailing = min(frame.width * 0.5, 150)
            let center = min(frame.width - trailing, max(margin, position))
            hint.frame(width: frame.width, height: 30)
                .offset(x: center - frame.width * 0.5, y: height + 4)
        }
    }
}
