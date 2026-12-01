@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorScriptActionsView: View {
    let model: EditorInspectorSidebarViewModel
    let field: EditorInspectorSidebarViewModel.ComponentField

    @State private var action = ""
    @State private var script = ""
    @State private var method = ""
    @Environment(\.theme) private var theme

    var body: some View {
        let actions = actionSignatures
        let currentBindings = mappings
        let issue = model.uiBindingSourceIssue(for: field.typeName)
        let scriptOptions = compatibleScripts(for: action)
        let methods = compatibleMethods(for: action, script: script)
        VStack(alignment: .leading, spacing: 8) {
            if let issue {
                Text(L10n.tr(issue)).foregroundColor(.red)
            } else if currentBindings == nil {
                Text(L10n.text("Invalid script actions JSON.")).foregroundColor(.red)
            } else if actions.isEmpty {
                Text(L10n.text("Choose a .ui source with named actions.")).foregroundColor(theme.editorColors.muted)
            }
            if let currentBindings {
                ForEach(currentBindings.keys.sorted(), id: \.self) { name in
                    if let binding = currentBindings[name] {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 0)
                                Text("\(binding.script).\(binding.method)")
                                    .foregroundColor(theme.editorColors.muted)
                                    .lineLimit(1)
                            }
                            if !compatibleMethods(for: name, script: binding.script).contains(binding.method) {
                                Text(L10n.text("The action or handler is missing or incompatible.")).foregroundColor(.red)
                            }
                            Button(action: { save(name, binding: nil) }) {
                                Text(L10n.text("Remove binding")).padding(.horizontal, 8).frame(minHeight: actionHeight)
                            }
                            .buttonStyle(EditorFieldButtonStyle(theme: theme))
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                picker(L10n.text("UI action"), id: "Action", prompt: L10n.text("Select action"), options: actions.map(\.name), value: Binding(get: { action }, set: {
                    action = $0
                    script = ""
                    method = ""
                }))
                picker(L10n.text("Script"), id: "Script", prompt: L10n.text("Select script"), options: scriptOptions, value: Binding(get: { script }, set: {
                    script = $0
                    method = ""
                }))
                picker(L10n.text("Handler"), id: "Handler", prompt: L10n.text("Select handler"), options: methods, value: $method)
                Button(action: { save(action, binding: .init(script: script, method: method)) }) {
                    Text(L10n.text("Add binding")).padding(.horizontal, 8).frame(minHeight: actionHeight)
                }
                .buttonStyle(EditorFieldButtonStyle(theme: theme))
                .disabled(action.isEmpty || !scriptOptions.contains(script) || !methods.contains(method))
            }
            .disabled(issue != nil || currentBindings == nil || actions.isEmpty)
        }
        .font(.system(size: 12))
    }

    private var actionHeight: Float {
        #if IOS || VISIONOS || ANDROID
        44
        #else
        28
        #endif
    }

    private func picker(_ label: String, id: String, prompt: String, options: [String], value: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundColor(theme.editorColors.muted).frame(width: 104, alignment: .leading)
            EditorEnumField(
                cases: options,
                selection: value,
                accessibilityID: "AdaEditor.ScriptActions.\(id)",
                labels: ["": prompt],
                localizesValues: false
            )
            .disabled(options.isEmpty)
        }
    }

    private var actionSignatures: [UIActionSignature] {
        let fields = model.uiFields(for: field.typeName)
        guard let selectedPath = fields.first(where: { $0.field.key == "path" })?.value,
            let path = model.uiSceneFiles[selectedPath],
            let source = model.uiSourceContent?(path) ?? (try? String(contentsOfFile: path, encoding: .utf8)) else { return [] }
        return (try? UISceneDocument.decode(source).actions) ?? []
    }

    private var attachedScriptIDs: [String] {
        (model.selectedEntity?.scriptableObjects ?? []).map(\.identifier)
    }

    private func compatibleScripts(for action: String) -> [String] {
        attachedScriptIDs.filter { !compatibleMethods(for: action, script: $0).isEmpty }.sorted()
    }

    private func compatibleMethods(for action: String, script: String) -> [String] {
        guard attachedScriptIDs.contains(script), let action = actionSignatures.first(where: { $0.name == action }),
            let descriptor = model.scriptableObjectCatalog.first(where: { $0.identifier == script }) else { return [] }
        let arity = action.parameters.isEmpty ? 0 : 1
        return descriptor.uiActions.filter { $0.value == arity }.keys.sorted()
    }

    private var mappings: [String: UIScriptActionBinding]? {
        try? JSONDecoder().decode([String: UIScriptActionBinding].self, from: Data((field.value.isEmpty ? "{}" : field.value).utf8))
    }

    private func save(_ name: String, binding: UIScriptActionBinding?) {
        guard var mappings else { return }
        mappings[name] = binding
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(mappings) else { return }
        model.componentFieldBinding(typeName: field.typeName, field: field.field).wrappedValue = String(decoding: data, as: UTF8.self)
    }
}
