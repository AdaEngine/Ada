@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

struct EditorUIComponentInspector<WorldSettings: View>: View {
    let model: EditorInspectorSidebarViewModel
    let component: EditorInspectorSidebarViewModel.ComponentSection
    let narrow: Bool
    let isCollapsed: Bool
    let toggle: () -> Void
    @ViewBuilder let worldSettings: () -> WorldSettings

    @Environment(\.theme) private var theme
    @State private var showsActions = false
    @State private var showsAdvanced = false

    var body: some View {
        EditorInspectorComponentCard(
            component: component,
            isCollapsed: isCollapsed,
            toggle: toggle,
            remove: { model.removeComponentRequested(component.typeName) }
        ) {
            sourceSettings
            RectangleShape().fill(theme.editorColors.border).frame(height: 1)
            EditorScriptBindingsView(model: model, typeName: component.typeName, layout: narrow ? .narrow : .compact)
            group("Script actions", symbol: "\u{E86F}", isOpen: $showsActions, identifier: "AdaEditor.UIComponent.Actions")
            if showsActions, let actions = field("scriptActions") {
                EditorScriptActionsView(model: model, field: actions)
            } else if let actions = field("scriptActions"), EditorScriptActionsView.decodeMappings(actions.value) == nil {
                Text(L10n.tr("Invalid actions JSON. Open Advanced to fix it."))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.controlWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            group("Advanced", symbol: "\u{E8B8}", isOpen: $showsAdvanced, identifier: "AdaEditor.UIComponent.Advanced")
            if showsAdvanced {
                editField("contextName")
                editField("inputs")
                editField("scriptBindings", label: "Bindings JSON")
                editField("scriptActions", label: "Actions JSON")
            }
        }
    }

    @ViewBuilder
    private var sourceSettings: some View {
        if let source = field("kind"), case let .enumeration(cases) = source.field.kind {
            labeled("Source type") {
                EditorEnumField(
                    cases: cases,
                    selection: binding(source, defaultingTo: "ui"),
                    accessibilityID: "AdaEditor.Inspector.Enum.\(component.typeName).kind",
                    labels: ["ui": ".ui document", "script": "AdaScript", "swiftView": "Swift View"]
                )
            }
        }
        if sourceKind != "swiftView", let path = field("path") {
            labeled(sourceKind == "script" ? "AdaScript file" : "UI file") {
                EditorUIComponentFilePicker(
                    path: binding(path),
                    sources: model.uiSourcePaths.filter { $0.lowercased().hasSuffix(sourceKind == "script" ? ".ada" : ".ui") },
                    symbol: sourceKind == "script" ? EditorProjectTreeIcon.code : EditorProjectTreeIcon.ui
                )
                .id(sourceKind)
            }
        }
        if let mode = field("behaviour"), case let .enumeration(cases) = mode.field.kind {
            labeled("Render Mode") {
                EditorEnumField(
                    cases: cases,
                    selection: binding(mode, defaultingTo: "overlay"),
                    accessibilityID: "AdaEditor.Inspector.Enum.\(component.typeName).behaviour",
                    labels: mode.field.enumerationLabels
                )
            }
            if mode.value == "worldSpace" { worldSettings() }
        }
        if sourceKind == "script" || sourceKind == "swiftView" { editField("identifier") }
    }

    private var sourceKind: String {
        let kind = field("kind")?.value ?? ""
        return kind.isEmpty ? "ui" : kind
    }

    private func field(_ key: String) -> EditorInspectorSidebarViewModel.ComponentField? {
        component.fields.first { $0.field.key == key }
    }

    private func binding(_ field: EditorInspectorSidebarViewModel.ComponentField, defaultingTo fallback: String = "") -> Binding<String> {
        let value = model.componentFieldBinding(typeName: field.typeName, field: field.field)
        return Binding(get: { value.wrappedValue.isEmpty ? fallback : value.wrappedValue }, set: { value.wrappedValue = $0 })
    }

    @ViewBuilder
    private func labeled<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        let text = Text(L10n.tr(label))
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.muted)
            .fixedSize(horizontal: false, vertical: true)
        let field = control()
        if narrow {
            VStack(alignment: .leading, spacing: 3) {
                text
                field
            }
        } else {
            HStack(spacing: 6) {
                text.frame(width: 84, alignment: .leading)
                field.frame(minWidth: 0, maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func editField(_ key: String, label: String? = nil) -> some View {
        if let field = field(key) {
            let title = L10n.tr(label ?? field.field.label)
            labeled(label ?? field.field.label) {
                EditorUIInspectorTextField(label: title, value: binding(field))
                    .accessibilityIdentifier("AdaEditor.Inspector.Value.\(component.typeName).\(key)")
            }
        }
    }

    private func group(_ title: String, symbol: String, isOpen: Binding<Bool>, identifier: String) -> some View {
        Button(action: { isOpen.wrappedValue.toggle() }) {
            HStack(spacing: 6) {
                editorUIComponentSymbol(isOpen.wrappedValue ? "\u{E5CF}" : "\u{E5CC}", color: theme.editorColors.muted)
                editorUIComponentSymbol(symbol, color: theme.editorColors.muted)
                Text(L10n.tr(title)).font(.system(size: 11, weight: .semibold)).foregroundColor(theme.editorColors.text)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier(identifier)
    }
}

private struct EditorUIComponentFilePicker: View {
    let path: Binding<String>
    let sources: [String]
    let symbol: String
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var showsManualPath = false
    @State private var manualPathContainsFocus = false
    @State private var draftPath = ""

    var body: some View {
        let value = path.wrappedValue
        let manual = "\u{0}manual-path"
        let title = value.isEmpty ? L10n.tr("Choose UI source…") : value
        let choice = Binding(
            get: { path.wrappedValue },
            set: { selection in
                if selection == manual {
                    draftPath = path.wrappedValue
                    showsManualPath = true
                } else {
                    path.wrappedValue = selection
                    showsManualPath = false
                }
            }
        )
        return VStack(alignment: .leading, spacing: 4) {
            DropDown(
                selection: choice,
                options: sources.map { .init(label: $0, value: $0) } + [.init(label: L10n.tr("Enter path…"), value: manual)],
                identifier: "AdaEditor.UIComponent.SourceFile"
            ) {
                HStack(spacing: 5) {
                    editorUIComponentSymbol(symbol, color: theme.editorColors.controlInfo)
                    Text(verbatim: title).environment(\.font, .system(size: 11))
                        .foregroundColor(value.isEmpty ? theme.editorColors.muted : theme.editorColors.text)
                        .lineLimit(1)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    editorUIComponentSymbol(EditorProjectTreeIcon.folderOpen, color: theme.editorColors.muted)
                }
                .padding(.horizontal, 6)
                .frame(height: 26)
            }
            .buttonStyle(EditorFieldButtonStyle(theme: theme))
            .editorCommandHelp(title, localizesTitle: false, identifier: "AdaEditor.UIComponent.SourceFile.Tooltip")
            .accessibilityLabel(title)
            if showsManualPath {
                VStack(alignment: .leading, spacing: 4) {
                    EditorUIInspectorTextField(label: L10n.tr("UI source path"), value: $draftPath, autofocus: true) { savePath() }
                    HStack(spacing: 4) {
                        action("Apply") { savePath() }
                        action("Cancel") { closePathEditor() }
                    }
                }
                .onContainedFocusChange { manualPathContainsFocus = $0 }
                .keyboardShortcuts(manualPathContainsFocus ? [KeyboardShortcutAction(.escape) { closePathEditor() }] : [])
            }
        }
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(L10n.tr(title)).font(.system(size: 11)).foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 8).frame(height: 26)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
    }

    private func savePath() {
        path.wrappedValue = draftPath
        closePathEditor()
    }

    private func closePathEditor() {
        showsManualPath = false
        viewProxy.focusFirstControl()
    }
}

private struct EditorUIInspectorTextField: View {
    let label: String
    let value: Binding<String>
    var autofocus = false
    var onSubmit: (() -> Void)?
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var focused = false

    var body: some View {
        let shape = RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
        return TextField("", text: value, onSubmit: onSubmit)
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 26, maxHeight: 26)
            .background(shape.fill(theme.editorColors.surface))
            .overlay { shape.stroke(focused ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
            .accessibilityLabel(label)
            .onContainedFocusChange { focused = $0 }
            .onAppear {
                guard autofocus else {
                    return
                }
                let proxy = viewProxy
                Task { @MainActor in
                    await Task.yield()
                    proxy.focusFirstControl()
                }
            }
    }
}

@MainActor
func editorUIComponentSymbol(_ glyph: String, color: Color, size: Double = 15) -> some View {
    Text(verbatim: glyph)
        .foregroundColor(color)
        .environment(\.font, AdaEditorMaterialSymbolFont.font(size: size))
        .frame(width: 16, height: 18)
}
