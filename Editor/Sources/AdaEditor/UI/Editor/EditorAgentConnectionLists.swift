@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

private let connectionControlHeight: Float = {
    #if os(iOS) || os(visionOS)
        44
    #else
        34
    #endif
}()

struct EditorAgentConnectionList: View {
    enum Kind {
        case arguments
        case environment

        var title: String { self == .arguments ? "Arguments" : "Environment" }
        var addTitle: String { self == .arguments ? "Add Argument" : "Add Variable" }
        var removeTitle: String { self == .arguments ? "Remove argument" : "Remove variable" }
        var emptyTitle: String { self == .arguments ? "No arguments added." : "No environment variables added." }
        var identifier: String { self == .arguments ? "AdaEditor.Settings.Agent.Arguments" : "AdaEditor.Settings.Agent.Environment" }
        var addField: EditorAgentConnectionField { self == .arguments ? .addArgument : .addVariable }
    }

    let agent: EditorAgentViewModel
    let kind: Kind
    let compact: Bool
    var stacksHeader = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if stacksHeader {
                VStack(alignment: .leading, spacing: 6) {
                    title
                    addButton
                }
            } else {
                HStack(spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    addButton.fixedSize(horizontal: true, vertical: false)
                }
            }

            switch kind {
            case .arguments:
                ForEach(agent.settings.arguments) { row in
                    argumentRow(row)
                }
                if agent.settings.arguments.isEmpty { emptyState }
            case .environment:
                if !compact && !agent.settings.variables.isEmpty {
                    HStack(spacing: 8) {
                        columnLabel("Name").frame(width: 164, alignment: .leading)
                        columnLabel("Value")
                    }
                }
                ForEach(agent.settings.variables) { row in
                    variableRow(row)
                }
                if agent.settings.variables.isEmpty { emptyState }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
    }

    private var title: some View {
        Text(L10n.tr(kind.title))
            .font(.system(size: 13, weight: .semibold))
    }

    private var addButton: some View {
        focusTarget(kind.addField) {
            Button(action: addRow) {
                HStack(spacing: 5) {
                    Text("\u{E145}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                    Text(L10n.tr(kind.addTitle))
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(minHeight: connectionControlHeight)
            }
            .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors))
            .accessibilityLabel(L10n.tr(kind.addTitle))
            .accessibilityIdentifier("\(kind.identifier).Add")
        }
    }

    private var emptyState: some View {
        Text(L10n.tr(kind.emptyTitle))
            .font(.system(size: 12))
            .foregroundColor(theme.editorColors.muted)
    }

    private func addRow() {
        switch kind {
        case .arguments: agent.addArgument()
        case .environment: agent.addVariable()
        }
    }

    private func argumentRow(_ row: EditorAgentArgumentDraft) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                field("Argument", .argument(row.id), text: agent.argumentBinding(row.id), placeholder: "Empty argument")
                removeButton("\(row.id)") { agent.removeArgument(row.id) }
            }
            errorLine([.argument(row.id)])
        }
    }

    private func variableRow(_ row: EditorAgentVariableDraft) -> some View {
        let nameField = EditorAgentConnectionField.variableName(row.id)
        let valueField = EditorAgentConnectionField.variableValue(row.id)
        let name = field("Name", nameField, text: agent.variableBinding(row.id, \.name))
        let value = field("Value", valueField, text: agent.variableBinding(row.id, \.value))
        let remove = removeButton("\(row.id)") { agent.removeVariable(row.id) }

        return VStack(alignment: .leading, spacing: 3) {
            if compact {
                columnLabel("Name")
                HStack(spacing: 8) {
                    name
                    remove
                }
                errorLine([nameField])
                columnLabel("Value")
                value
                errorLine([valueField])
            } else {
                HStack(spacing: 8) {
                    name.frame(width: 164)
                    value
                    remove
                }
                errorLine([nameField, valueField])
            }
        }
    }

    private func columnLabel(_ label: String) -> some View {
        Text(L10n.tr(label))
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.muted)
    }

    private func errorLine(_ fields: [EditorAgentConnectionField]) -> some View {
        let issue = agent.connectionIssue.flatMap { fields.contains($0.field) ? $0.message : nil }
        return Text(issue.map { L10n.tr($0) } ?? "")
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.danger)
            .frame(minHeight: 14, alignment: .topLeading)
    }

    private func field(_ label: String, _ id: EditorAgentConnectionField, text: Binding<String>, placeholder: String = "") -> some View {
        focusTarget(id) {
            EditorAgentConnectionTextField(
                label: label,
                placeholder: placeholder,
                text: text,
                hasError: agent.connectionIssue?.field == id
            )
            .accessibilityIdentifier("\(kind.identifier).Field.\(id)")
        }
    }

    private func removeButton(_ id: String, action: @escaping () -> Void) -> some View {
        focusTarget(nil) {
            EditorSceneToolbarButton(
                title: kind.removeTitle,
                symbol: "\u{E872}",
                identifier: "\(kind.identifier).Remove.\(id)",
                restingFill: theme.editorColors.surface,
                size: connectionControlHeight,
                action: action
            )
        }
    }

    private func focusTarget<Content: View>(_ field: EditorAgentConnectionField?, @ViewBuilder content: () -> Content) -> some View {
        EditorAgentConnectionFocusTarget(field: field, agent: agent, content: content())
    }
}

private struct EditorAgentConnectionFocusTarget<Content: View>: View {
    let field: EditorAgentConnectionField?
    let agent: EditorAgentViewModel
    let content: Content
    @Environment(\.viewProxy) private var viewProxy

    var body: some View {
        content
            .onAppear { focus(agent.connectionFocus) }
            .onChange(of: field == nil ? nil : agent.connectionFocus) { _, request in focus(request) }
            .onContainedFocusChange { focused in
                if focused { viewProxy.revealInScrollView() }
            }
    }

    private func focus(_ request: EditorAgentConnectionFocus?) {
        guard let request, request.field == field else {
            return
        }
        let proxy = viewProxy
        Task { @MainActor in
            await Task.yield()
            guard agent.connectionFocus == request else {
                return
            }
            proxy.layoutIfNeeded()
            proxy.focusFirstControl()
            agent.didFocusConnectionField(request)
        }
    }
}

private struct EditorAgentConnectionTextField: View {
    let label: String
    let placeholder: String
    let text: Binding<String>
    let hasError: Bool
    @Environment(\.theme) private var theme
    @State private var focused = false

    var body: some View {
        let shape = RoundedRectangleShape(cornerRadius: 6)
        TextField(placeholder.isEmpty ? "" : L10n.tr(placeholder), text: text)
            .preservingLineBreaks()
            .font(.system(size: 12))
            .foregroundColor(theme.editorColors.text)
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 8)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: connectionControlHeight, maxHeight: connectionControlHeight)
            .background(shape.fill(theme.editorColors.surfaceElevated))
            .overlay {
                shape.stroke(hasError ? theme.editorColors.danger : focused ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
            }
            .accessibilityLabel(L10n.tr(label))
            .onContainedFocusChange { focused = $0 }
    }
}
