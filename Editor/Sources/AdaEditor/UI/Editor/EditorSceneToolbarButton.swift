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

    private var buttonWidth: Float { size ?? (compact ? (AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 24) : 28) }
    private var buttonHeight: Float { size ?? 26 }

    var body: some View {
        let iconSize: Double = AdaEngineStyleLayoutSpec.usesCompactWorkspace ? AdaEngineStyleLayoutSpec.workspaceIconSize : 17
        Button(action: action) {
            Text(symbol)
                .font(emphasized ? AdaEditorMaterialSymbolFont.toolbarFont(for: symbol) : AdaEditorMaterialSymbolFont.font(size: iconSize))
                .foregroundColor(tint ?? (isSelected ? theme.editorColors.blue : theme.editorColors.text))
                .frame(width: buttonWidth, height: buttonHeight)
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

/// Only changes that affect the arranged controls invalidate the toolbar.
/// A narrower scroll viewport still lays out the same minimum-width strip.
struct EditorViewportToolbarLayout: Equatable {
    let compact: Bool
    let scrollingWidth: Float?
    let modeWidth: Float
    let fitsInlineTools: Bool
    let fitsPath: Bool

    init(width: Float, minimumWidth: Float, iconSpace: Float) {
        let available = max(minimumWidth, width)
        compact = available < 540
        scrollingWidth = width < minimumWidth ? minimumWidth : nil
        modeWidth = compact ? min(174, max(92, available - iconSpace)) : 174
        fitsInlineTools = available >= 680
        fitsPath = available >= 800
    }
}

/// Keep help outside the scrollable toolbar and its height-constrained layout.
struct EditorViewportToolbar<Content: View>: View {
    let height: Float
    var minimumWidth: Float = 0
    var iconSpace: Float = 0
    @ViewBuilder var content: (EditorViewportToolbarLayout) -> Content
    @State private var help = EditorToolbarHelp()

    var body: some View {
        GeometryReader(projecting: { [minimumWidth, iconSpace] size in
            EditorViewportToolbarLayout(width: size.width, minimumWidth: minimumWidth, iconSpace: iconSpace)
        }) { layout in
            content(layout)
                .environment(\.viewportToolbarHelp, help)
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: height)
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

/// Keep the label outside the horizontal scroll clip and give hover precedence over keyboard focus.
struct EditorViewportActionRow<Content: View>: View {
    let content: (EditorViewportHelp) -> Content
    @Environment(\.theme) private var theme
    @State private var hovered: EditorViewportHelp.Item?
    @State private var focused: EditorViewportHelp.Item?

    var body: some View {
        content(EditorViewportHelp(hovered: $hovered, focused: $focused))
            .overlay(anchor: .topLeading) {
                if let item = hovered ?? focused {
                    GeometryReader { geometry in
                        let center = item.frame.midX - geometry.frame(in: .global).minX
                        let width = min(geometry.size.width, 200)
                        let origin = max(0, min(center - width / 2, geometry.size.width - width))
                        Text(L10n.tr(item.title))
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.text)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
                            .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 5) }
                            .accessibilityIdentifier(item.identifier + ".Tooltip")
                            .frame(width: width, alignment: .center)
                            .offset(x: origin, y: geometry.size.height + 4)
                            .allowsHitTesting(false)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

struct EditorViewportHelp {
    struct Item {
        let identifier: String
        let title: String
        let frame: Rect
    }

    let hovered: Binding<Item?>
    let focused: Binding<Item?>
}

extension EditorSceneToolbarButton {
    func viewportAction(_ help: EditorViewportHelp, tint: Color) -> some View {
        var button = self
        button.tint = isEnabled ? tint : theme.editorColors.muted
        button.showsTooltip = false
        if isEnabled && help.hovered.wrappedValue?.identifier == identifier {
            button.restingFill = theme.editorColors.text.opacity(0.10)
        }
        let styled = button
        return GeometryReader { proxy in
            styled
                .onHover { inside in
                    update(help.hovered, active: inside, proxy: proxy)
                    // A click can give the button focus. Only a new keyboard focus should reopen the hint.
                    if !inside { help.focused.wrappedValue = nil }
                }
                .onContainedFocusChange { update(help.focused, active: $0, proxy: proxy) }
                .onChange(of: title) { _, _ in
                    if help.hovered.wrappedValue?.identifier == identifier {
                        update(help.hovered, active: true, proxy: proxy)
                    }
                    if help.focused.wrappedValue?.identifier == identifier {
                        update(help.focused, active: true, proxy: proxy)
                    }
                }
                .onDisappear {
                    update(help.hovered, active: false, proxy: proxy)
                    update(help.focused, active: false, proxy: proxy)
                }
        }
        .frame(width: buttonWidth, height: buttonHeight)
    }

    private func update(_ target: Binding<EditorViewportHelp.Item?>, active: Bool, proxy: GeometryProxy) {
        if active {
            target.wrappedValue = .init(identifier: identifier, title: title, frame: proxy.frame(in: .global))
        } else if target.wrappedValue?.identifier == identifier {
            target.wrappedValue = nil
        }
    }
}
