#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorSystemExtensionReview: View {
    let item: EditorStudioExtensionStore.InventoryItem
    let model: EditorStudioExtensionViewModel
    let project: URL
    let manifest: EditorSystemManifest
    @Environment(\.theme) private var theme
    @State private var choices: [String: EditorSystemGrant.Selection] = [:]
    @State private var choosing = false
    @State private var showsAccess = false
    @State private var error: String?

    var body: some View {
        let grant = model.systemGrant(item, project: project)
        let selected = model.speechRelease(in: project) == item
        VStack(alignment: .leading, spacing: 8) {
            if let speech = manifest.speech {
                Text(L10n.tr("Offline dictation") + " · " + speech.languages.map { $0.uppercased() }.joined(separator: ", "))
                    .font(.system(size: 13, weight: .semibold))
                Text(L10n.text("Only audio from a recording you start goes to this provider."))
                    .font(.system(size: 12))
                if selected { Text(L10n.text("Selected for dictation")).foregroundColor(theme.editorColors.controlInfo) }
            }
            if grant == nil {
                Text(L10n.text("Access in this project")).font(.system(size: 13, weight: .semibold))
                ScrollView(.vertical, showsIndicators: true) {
                    EditorSystemAccessView(host: nil, manifest: manifest, selections: choices, select: choose)
                        .padding(4)
                }
                .frame(maxHeight: 290)
                .disabled(choosing)
                if let error { Text(L10n.tr(error)).foregroundColor(theme.editorColors.danger) }
                Button(manifest.speech == nil ? L10n.text("Allow and Enable") : L10n.text("Allow and use for dictation")) {
                    model.enable(item, project: project, selecting: choices)
                    if model.isEnabled(item, project: project) { choices = [:] }
                }
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                .disabled(choosing || model.isBusy || manifest.selections != Set(choices.keys))
                .accessibilityIdentifier("studio.tools.extension.enable")
            } else if let grant {
                HStack(spacing: 8) {
                    Text(L10n.text("Access allowed")).foregroundColor(theme.editorColors.controlPositive)
                    Spacer(minLength: 0)
                    Button(showsAccess ? L10n.text("Hide access") : L10n.text("Show access")) { showsAccess.toggle() }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        .accessibilityIdentifier("studio.tools.extension.access")
                }
                if showsAccess {
                    ScrollView(.vertical, showsIndicators: true) {
                        EditorSystemAccessView(host: nil, manifest: manifest, selections: grant.selections).padding(4)
                    }
                    .frame(maxHeight: 240)
                }
                if manifest.speech != nil && !selected {
                    Button(L10n.text("Use for dictation")) { model.enable(item, project: project, selecting: grant.selections) }
                        .accessibilityIdentifier("studio.tools.extension.useForDictation")
                }
            }
        }
        .font(.system(size: 12))
    }

    private func choose(_ slot: String) async {
        guard !choosing, manifest.selections.contains(slot) else {
            return
        }
        choosing = true
        defer { choosing = false }
        let url: URL?
        if manifest.roots?.contains(where: { $0.id == slot && $0.kind == .folder }) == true {
            url = await EditorStudioPluginPicker.pickFolder(title: "Choose a folder for this plugin")
        } else {
            url = await EditorStudioPluginPicker.pick(title: "Choose a file for this plugin", extensions: [])
        }
        guard let url else {
            return
        }
        choices[slot] = try? EditorSystemGrant.selection(url, for: slot, in: manifest)
        error = choices[slot] == nil ? "Plugin access changed. Review access again." : nil
    }
}

struct EditorSystemExtensionMount: View {
    let item: EditorStudioExtensionStore.InventoryItem
    let model: EditorStudioExtensionViewModel
    let workbench: EditorWorkbenchViewModel
    let project: URL
    let showsTitle: Bool
    @Environment(\.theme) private var theme
    @State private var mounted: EditorSystemExtension?
    @State private var loading: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = error ?? mounted?.error {
                Text(L10n.tr(message)).foregroundColor(theme.editorColors.danger)
            } else if let mounted {
                if let panel = mounted.panel {
                    EditorStudioScriptPanelView(panel: panel, showsTitle: showsTitle)
                        .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                } else {
                    Button(L10n.text("Run service")) { mounted.run() }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                }
            } else { Text(L10n.text("Checking extension package…")) }
        }
        .font(.system(size: 12))
        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
        .onAppear { mount() }
        .onDisappear {
            loading?.cancel()
            loading = nil
            mounted?.close()
            mounted = nil
        }
    }

    private func mount() {
        guard loading == nil, mounted == nil else {
            return
        }
        error = nil
        loading = Task {
            defer { if !Task.isCancelled { loading = nil } }
            do {
                let package = try await model.store.toolPackage(for: item)
                try Task.checkCancellation()
                mounted = try EditorSystemExtension(item: item, package: package, model: model, workbench: workbench, project: project)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
#endif
