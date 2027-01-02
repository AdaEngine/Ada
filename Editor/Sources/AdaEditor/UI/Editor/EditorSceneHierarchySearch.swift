@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorSceneHierarchySearchBar: View {
    struct Presentation: Equatable, Identifiable {
        let compact: Bool
        let touch: Bool
        let hasComponents: Bool
        let showsPicker: Bool
        let activeLabel: String?
        let restoreFocus: Int
        let searchText: String
        let language: EditorLanguage

        var id: Int { 0 }
        var controlHeight: Float { touch ? 44 : (compact ? 26 : 30) }
        var inset: Float { compact ? 6 : 8 }
        var height: Float { controlHeight + 2 * inset + (activeLabel == nil ? 0 : controlHeight + inset) }
    }

    let presentation: Presentation
    let onFocusChange: (Bool) -> Void
    let togglePicker: () -> Void
    let clearComponent: () -> Void
    @Binding var text: String

    @Environment(\.theme) private var theme

    var body: some View {
        // Scene selection updates the parent even when all search controls are unchanged.
        LazyVStack([presentation], alignment: .leading, spacing: 0, estimatedRowHeight: presentation.height, rowHeight: { $0.height }) { value in
            controls(value)
        }
        .reusingUnchangedRows()
        .frame(height: presentation.height)
        .zIndex(1)
    }

    private func controls(_ presentation: Presentation) -> some View {
        let height = presentation.controlHeight
        let inset = presentation.inset
        return VStack(alignment: .leading, spacing: 0) {
            GeometryReader(projecting: { $0.width < 220 }) { narrow in
                HStack(spacing: 6) {
                    EditorHierarchySearchField(
                        placeholder: L10n.tr("Entity or component…"),
                        identifier: "AdaEditor.SceneHierarchy.Search",
                        clearIdentifier: "AdaEditor.SceneHierarchy.ClearSearch",
                        height: height,
                        text: Binding(get: { text }, set: { text = $0 })
                    )
                    EditorHierarchyComponentTrigger(
                        isOpen: presentation.showsPicker,
                        isActive: presentation.activeLabel != nil,
                        iconOnly: !presentation.touch && narrow,
                        height: height,
                        restoreFocus: presentation.restoreFocus,
                        onFocusChange: onFocusChange,
                        action: togglePicker
                    )
                    .disabled(!presentation.hasComponents)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: height)
            }
            .frame(height: height)
            .padding(inset)
            if let activeLabel = presentation.activeLabel {
                activeFilter(activeLabel, height: height, touch: presentation.touch)
                    .padding(.horizontal, inset)
                    .padding(.bottom, inset)
            }
        }
    }

    private func activeFilter(_ label: String, height: Float, touch: Bool) -> some View {
        Button(action: clearComponent) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                Text("\u{E5CD}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                    .foregroundColor(theme.editorColors.text)
                    .frame(width: touch ? 26 : 18)
            }
            .padding(.horizontal, 8)
            .frame(height: height)
        }
        .buttonStyle(EditorHierarchyFilterButtonStyle(theme: theme, active: true))
        .accessibilityLabel(L10n.text("Clear the \(label) filter"))
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.ClearComponent")
    }
}

private struct EditorHierarchyComponentTrigger: View {
    let isOpen: Bool
    let isActive: Bool
    let iconOnly: Bool
    let height: Float
    let restoreFocus: Int
    let onFocusChange: (Bool) -> Void
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text("\u{EF4F}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                    .frame(width: 16, height: height)
                if !iconOnly {
                    Text(L10n.tr("Components"))
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Text("\u{E5CF}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 14))
                        .frame(width: 12, height: height)
                }
            }
            .foregroundColor(isEnabled ? theme.editorColors.text : theme.editorColors.muted)
            .padding(.horizontal, 6)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
        }
        .buttonStyle(EditorHierarchyFilterButtonStyle(theme: theme, active: isOpen || isActive))
        .onHover { hovered = $0 }
        .onContainedFocusChange(onFocusChange)
        .overlay(anchor: .topTrailing) {
            if iconOnly && hovered && !isOpen {
                Text(L10n.tr("Filter by component"))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(6)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
                    .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
                    .offset(y: -height - 2)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: restoreFocus) { _, _ in
            let proxy = viewProxy
            Task { @MainActor in
                await Task.yield()
                proxy.focusFirstControl()
            }
        }
        .accessibilityLabel(L10n.tr("Filter by component"))
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Components")
    }
}

struct EditorHierarchySearchField: View {
    let placeholder: String
    let identifier: String
    let clearIdentifier: String
    let height: Float
    @Binding var text: String
    var autofocus = false
    var onSubmit: (() -> Void)?
    var onMove: ((Int) -> Void)?
    var onEscape: (() -> Void)?

    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var focused = false
    @State private var receivedFocus = false

    var body: some View {
        let shape = RoundedRectangleShape(cornerRadius: 4)
        return HStack(spacing: 6) {
            Text("\u{E8B6}")
                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                .foregroundColor(theme.editorColors.muted)
                .frame(width: 16, height: 20)
            TextField(placeholder, text: Binding(get: { text }, set: { text = $0 }), onSubmit: onSubmit)
                .onKeyPress { event in
                    guard let onMove, event.status == .down else {
                        return false
                    }
                    switch event.keyCode {
                    case .escape:
                        guard let onEscape else {
                            return false
                        }
                        onEscape()
                    case .arrowUp: onMove(-1)
                    case .arrowDown: onMove(1)
                    default: return false
                    }
                    return true
                }
                .accessibilityLabel(placeholder)
                .accessibilityIdentifier(identifier)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.text)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: height, maxHeight: height)
                .onContainedFocusChange { hasFocus in
                    focused = hasFocus
                    if hasFocus { receivedFocus = true }
                }
            if !text.isEmpty {
                Button(action: {
                    text = ""
                    viewProxy.focusFirstControl()
                }) {
                    Text("\u{E5CD}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.muted)
                        .frame(width: height, height: height)
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 4))
                .accessibilityLabel(L10n.tr("Clear search"))
                .accessibilityIdentifier(clearIdentifier)
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, text.isEmpty ? 6 : 0)
        .frame(height: height)
        .background(shape.fill(theme.editorColors.background))
        .overlay { shape.stroke(focused ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .onAppear {
            guard autofocus else {
                return
            }
            let proxy = viewProxy
            Task { @MainActor in
                await Task.yield()
                if !receivedFocus { proxy.focusFirstControl() }
            }
        }
    }
}

struct EditorHierarchyComponentPicker: View {
    let choices: [EditorSceneHierarchyComponent]
    let selectedType: String?
    let touch: Bool
    let availableHeight: Float
    let dismiss: () -> Void
    let dismissOnFocusLoss: () -> Void
    let select: (EditorSceneHierarchyComponent) -> Void

    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var highlightedType: String?
    @State private var containsFocus = false

    private var rowHeight: Float { touch ? 44 : 28 }

    var body: some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = choices.filter { $0.matches(search) }
        let duplicates = Dictionary(grouping: choices, by: \.label)
        let preferred = highlightedType ?? selectedType
        let highlighted = shown.firstIndex { $0.id == preferred } ?? 0
        let shape = RoundedRectangleShape(cornerRadius: 5)
        return VStack(spacing: 5) {
            HStack(spacing: 6) {
                EditorHierarchySearchField(
                    placeholder: L10n.tr("Search components…"),
                    identifier: "AdaEditor.SceneHierarchy.ComponentSearch",
                    clearIdentifier: "AdaEditor.SceneHierarchy.ClearComponentSearch",
                    height: rowHeight,
                    text: $query,
                    autofocus: !touch,
                    onSubmit: {
                        if shown.indices.contains(highlighted) { select(shown[highlighted]) }
                    },
                    onMove: { step in
                        if !shown.isEmpty { highlightedType = shown[max(0, min(highlighted + step, shown.count - 1))].id }
                    }
                )
                if touch {
                    Button(action: dismiss) {
                        Text("\u{E5CD}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 18))
                            .foregroundColor(theme.editorColors.text)
                            .frame(width: rowHeight, height: rowHeight)
                    }
                    .buttonStyle(EditorHierarchyFilterButtonStyle(theme: theme, active: false))
                    .accessibilityLabel(L10n.tr("Close"))
                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.CloseComponents")
                }
            }
            if shown.isEmpty {
                Text(L10n.tr("No matching components"))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                    .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.NoMatchingComponents")
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            ForEach(shown, id: \.id) { choice in
                                option(
                                    choice,
                                    duplicate: (duplicates[choice.label]?.count ?? 0) > 1,
                                    highlighted: shown[highlighted].id == choice.id
                                )
                                .id(choice.id)
                            }
                        }
                    }
                    .frame(height: min(rowHeight * Float(shown.count), max(0, min(224, availableHeight - rowHeight - 17))))
                    .onChange(of: highlightedType) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .padding(6)
        .background(shape.fill(theme.editorColors.surface))
        .overlay { shape.stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .onChange(of: query) { _, _ in highlightedType = nil }
        .onContainedFocusChange { focused in
            containsFocus = focused
            if !focused {
                Task { @MainActor in
                    await Task.yield()
                    if !containsFocus { dismissOnFocusLoss() }
                }
            }
        }
        .keyboardShortcuts(containsFocus ? [KeyboardShortcutAction(.escape) { dismiss() }] : [])
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.ComponentPicker")
    }

    private func option(_ choice: EditorSceneHierarchyComponent, duplicate: Bool, highlighted: Bool) -> some View {
        Button(action: { select(choice) }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(choice.label)
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.text)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    if !duplicate && choice.shortName != choice.label {
                        Text(choice.shortName)
                            .font(.system(size: 11))
                            .foregroundColor(theme.editorColors.muted)
                            .lineLimit(1)
                    }
                    if selectedType == choice.id {
                        Text("\u{E5CA}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 15))
                            .foregroundColor(theme.editorColors.text)
                    }
                }
                if duplicate {
                    Text(choice.id)
                        .font(.system(size: 11))
                        .foregroundColor(theme.editorColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, duplicate ? 4 : 0)
            .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: duplicate ? nil : rowHeight, alignment: .leading)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: highlighted ? theme.editorColors.blue.opacity(0.18) : .clear))
        .accessibilityLabel(duplicate ? "\(choice.label), \(choice.id)" : choice.label)
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Component.\(choice.id)")
    }
}

private struct EditorHierarchyFilterButtonStyle: ButtonStyle {
    let theme: Theme
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangleShape(cornerRadius: 4)
        let emphasized = configuration.state.isEnabled && (active || configuration.state.contains(.focused))
        return configuration.label
            .background(shape.fill(emphasized ? theme.editorColors.blue.opacity(0.16) : theme.editorColors.surface))
            .overlay {
                if configuration.isHighlighted || configuration.isPressed {
                    shape.fill(theme.editorColors.text.opacity(configuration.isPressed ? 0.16 : 0.10)).allowsHitTesting(false)
                }
                shape.stroke(emphasized ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
