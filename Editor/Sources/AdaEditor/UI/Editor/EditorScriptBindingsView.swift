@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorScriptFieldOption: Identifiable, Equatable {
    let script: String
    let scriptName: String
    let field: String
    let type: UIValueType
    var id: String { "\(script):\(field)" }
    var label: String { "\(scriptName).\(field)" }
    var binding: UIScriptFieldBinding { .init(script: script, field: field) }
    func accepts(_ type: UIValueType) -> Bool { type == .any || type == self.type }

    static func valueType(for kind: EditorComponentFieldKind) -> UIValueType? {
        switch kind {
        case .string: .string
        case .bool: .bool
        case .float,
            .int:
            .number
        default: nil
        }
    }

    static func encode(_ mappings: [String: UIScriptFieldBinding]) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(mappings)).flatMap { String(bytes: $0, encoding: .utf8) }
    }
}

struct EditorScriptFieldPicker: View {
    struct Input {
        let name: String
        let type: UIValueType
        let narrow: Bool
    }

    let options: [EditorScriptFieldOption]
    let selection: UIScriptFieldBinding?
    var input: Input?
    let onSelect: (UIScriptFieldBinding?) -> Void

    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var expanded = false
    @State private var containsFocus = false
    @State private var search = ""
    @State private var highlightedID: String?

    private var rowHeight: Float { AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 44 }
    private var identifier: String { input.map { "AdaEditor.ScriptFieldPicker.\($0.name)" } ?? "AdaEditor.ScriptFieldPicker" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let input, !input.narrow {
                HStack(spacing: 6) {
                    inputLabel(input).frame(width: 90)
                    trigger
                }
            } else {
                if let input { inputLabel(input) }
                trigger
            }
            if expanded { choices }
        }
        .onContainedFocusChange {
            containsFocus = $0
            if !$0 && expanded { expanded = false }
        }
        .keyboardShortcuts(expanded && containsFocus ? [KeyboardShortcutAction(.escape) { closePicker() }] : [])
    }

    private func inputLabel(_ input: Input) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: input.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.editorColors.text)
                .lineLimit(1)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text(verbatim: input.type.rawValue).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
        }
        .editorCommandHelp(input.name, localizesTitle: false, identifier: "\(identifier).Input.Tooltip")
    }

    private var trigger: some View {
        Button {
            if expanded {
                closePicker()
            } else {
                search = ""
                highlightedID = nil
                expanded = true
            }
        } label: {
            HStack(spacing: 2) {
                if selection != nil {
                    editorUIComponentSymbol("\u{E157}", color: theme.editorColors.controlInfo)
                }
                Text(verbatim: selectionLabel)
                    .environment(\.font, .system(size: 11))
                    .foregroundColor(selection == nil ? theme.editorColors.muted : theme.editorColors.text)
                    .lineLimit(1)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                editorUIComponentSymbol(expanded ? "\u{E5CE}" : "\u{E5CF}", color: theme.editorColors.muted)
            }
            .padding(.horizontal, 4)
            .frame(height: rowHeight)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(input.map { "\($0.name), \(selectionLabel)" } ?? selectionLabel)
        .accessibilityIdentifier("\(identifier).Toggle")
        .editorCommandHelp(selectionLabel, localizesTitle: false, isEnabled: !expanded, identifier: "\(identifier).Tooltip")
    }

    private var choices: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = options.filter { query.isEmpty || "\($0.script) \($0.label)".localizedCaseInsensitiveContains(query) }
        let duplicateLabels = Set(Dictionary(grouping: options, by: \.label).filter { $0.value.count > 1 }.keys)
        let preferred = highlightedID ?? options.first { $0.binding == selection }?.id
        let highlighted = shown.firstIndex { $0.id == preferred } ?? 0
        let shape = RoundedRectangleShape(cornerRadius: 4)
        return VStack(alignment: .leading, spacing: 4) {
            EditorHierarchySearchField(
                placeholder: L10n.tr("Find script or field…"),
                identifier: "\(identifier).Search",
                clearIdentifier: "\(identifier).ClearSearch",
                height: rowHeight,
                text: $search,
                autofocus: AdaEngineStyleLayoutSpec.usesCompactWorkspace,
                onSubmit: {
                    if shown.indices.contains(highlighted) { select(shown[highlighted].binding) }
                },
                onMove: { step in
                    if !shown.isEmpty { highlightedID = shown[max(0, min(highlighted + step, shown.count - 1))].id }
                },
                onEscape: { closePicker() }
            )
            if shown.isEmpty {
                Text(options.isEmpty ? L10n.text("No compatible exported fields.") : L10n.text("No matching fields."))
                    .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(4)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 1) {
                            ForEach(shown) { option in
                                choiceRow(
                                    option.label,
                                    detail: duplicateLabels.contains(option.label) ? option.script : nil,
                                    selected: option.binding == selection,
                                    highlighted: option.id == shown[highlighted].id
                                ) { select(option.binding) }
                                .accessibilityIdentifier("\(identifier).Option.\(option.id)")
                                .id(option.id)
                            }
                        }
                    }
                    .frame(height: min((rowHeight + 1) * Float(shown.count), 156))
                    .onChange(of: highlightedID) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            RectangleShape().fill(theme.editorColors.border).frame(height: 1)
            choiceRow(L10n.tr("Not bound"), selected: selection == nil, highlighted: false) { select(nil) }
                .accessibilityIdentifier("\(identifier).Unlink")
        }
        .padding(5)
        .background(shape.fill(theme.editorColors.surface))
        .overlay { shape.stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .onChange(of: search) { _, _ in highlightedID = nil }
    }

    private func choiceRow(_ title: String, detail: String? = nil, selected: Bool, highlighted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.system(size: 11)).foregroundColor(theme.editorColors.text).lineLimit(1)
                    if let detail {
                        Text(verbatim: detail).font(.system(size: 9)).foregroundColor(theme.editorColors.muted).lineLimit(1)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                if selected { editorUIComponentSymbol("\u{E5CA}", color: theme.editorColors.controlInfo) }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: rowHeight)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: theme.editorColors.blue.opacity(highlighted ? 0.23 : selected ? 0.13 : 0)))
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }

    private var selectionLabel: String {
        guard let selection else {
            return L10n.tr("Not bound")
        }
        return options.first { $0.binding == selection }?.label ?? "\(selection.script).\(selection.field)"
    }

    private func select(_ mapping: UIScriptFieldBinding?) {
        closePicker()
        onSelect(mapping)
    }

    private func closePicker() {
        expanded = false
        viewProxy.focusFirstControl()
    }
}

struct EditorScriptBindingsView: View {
    enum Layout {
        case standard, compact, narrow
    }

    let model: EditorInspectorSidebarViewModel
    let typeName: String
    var layout = Layout.standard
    @State private var showsJSON = false
    @Environment(\.theme) private var theme

    var body: some View {
        let inputs = model.uiBindingInputs(for: typeName)
        let mappings = model.uiScriptBindings(for: typeName)
        let bindingsError = model.uiBindingsError(for: typeName)
        let failure = bindingsError ?? model.uiBindingSourceIssue(for: typeName)
        let fieldOptions = model.uiScriptFieldOptions
        VStack(alignment: .leading, spacing: layout == .standard ? 8 : 3) {
            heading(canMatch: !inputs.isEmpty, enabled: failure == nil)
            if let failure {
                warning(bindingsError != nil && layout != .standard ? L10n.tr("Invalid bindings JSON. Open Advanced to fix it.") : L10n.tr(failure))
            }
            if layout == .compact && (!inputs.isEmpty || !mappings.isEmpty) { columnLabels }
            ForEach(inputs, id: \.name) { input in
                bindingRow(input.name, type: input.type, mapping: mappings[input.name], options: fieldOptions)
                    .disabled(failure != nil)
            }
            ForEach(mappings.keys.filter { name in !inputs.contains { $0.name == name } }.sorted(), id: \.self) { name in
                bindingRow(name, type: .any, mapping: mappings[name], options: fieldOptions)
                    .disabled(failure != nil)
            }
            if inputs.isEmpty && failure == nil {
                Text(emptyInputsMessage)
                    .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if layout == .standard {
                if !inputs.isEmpty { matchButton.disabled(failure != nil) }
                Button(showsJSON ? L10n.text("Hide JSON") : L10n.text("Show JSON")) { showsJSON.toggle() }
                    .accessibilityIdentifier("AdaEditor.UIBinding.JSON.Toggle")
                if showsJSON, let field = model.uiFields(for: typeName).first(where: { $0.field.key == "scriptBindings" }) {
                    TextField(L10n.text("Bindings JSON"), text: model.componentFieldBinding(typeName: typeName, field: field.field))
                        .accessibilityIdentifier("AdaEditor.UIBinding.JSON")
                }
            }
        }
        .id("\(model.selectedEntity?.editorID ?? ""): \(typeName)")
    }

    private var emptyInputsMessage: String {
        guard layout != .standard else {
            return L10n.tr("Choose a .ui source with declared inputs. Add inputs in the UI Designer.")
        }
        let fields = model.uiFields(for: typeName)
        let path = fields.first { $0.field.key == "path" }?.value ?? ""
        guard !path.isEmpty else {
            return L10n.tr("Choose a UI source file to see its inputs.")
        }
        guard model.uiSceneFiles[path] != nil else {
            return L10n.tr("Source path unavailable. Choose a project file or correct the path.")
        }
        if fields.first(where: { $0.field.key == "kind" })?.value == "script" {
            return L10n.tr("No inputs found on this AdaScript View. Check the file and View identifier.")
        }
        return L10n.tr("No inputs found in this .ui document. Check its inputs in the UI Designer.")
    }

    @ViewBuilder
    private func heading(canMatch: Bool, enabled: Bool) -> some View {
        let title = Text(L10n.tr("Script field bindings"))
            .font(.system(size: 12, weight: .semibold)).foregroundColor(theme.editorColors.text)
            .fixedSize(horizontal: false, vertical: true)
        switch layout {
        case .standard:
            Text(L10n.text("Connect UI inputs to exported fields on this entity."))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
        case .compact:
            HStack(spacing: 6) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                if canMatch { matchButton.disabled(!enabled) }
            }
            .padding(.bottom, 3)
        case .narrow:
            title
            if canMatch { matchButton.disabled(!enabled) }
        }
    }

    private var columnLabels: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(L10n.tr("Input"))
                Spacer(minLength: 0)
                Text(L10n.tr("Type"))
            }
            .frame(width: 90)
            Text(L10n.tr("Script field")).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 10))
        .foregroundColor(theme.editorColors.muted)
    }

    private var matchButton: some View {
        Button(action: { model.matchUIBindingsByName(typeName: typeName) }) {
            Text(L10n.text("Match by name"))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 7).frame(minHeight: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 44)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityIdentifier("AdaEditor.UIBinding.Add")
    }

    private func bindingRow(_ name: String, type: UIValueType, mapping: UIScriptFieldBinding?, options: [EditorScriptFieldOption]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if layout == .standard {
                HStack {
                    Text(verbatim: name).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(verbatim: type.rawValue).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                }
            }
            EditorScriptFieldPicker(
                options: options.filter { $0.accepts(type) },
                selection: mapping,
                input: layout == .standard ? nil : .init(name: name, type: type, narrow: layout == .narrow)
            ) { model.setUIBinding(name, to: $0, typeName: typeName) }
            if let mapping, let issue = model.uiBindingIssue(input: name, mapping: mapping, typeName: typeName) { warning(issue) }
        }
        .accessibilityIdentifier("AdaEditor.UIBinding.\(name)")
    }

    private func warning(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            editorUIComponentSymbol("\u{E002}", color: theme.editorColors.controlWarning)
            Text(verbatim: message).font(.system(size: 11)).foregroundColor(theme.editorColors.controlWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
