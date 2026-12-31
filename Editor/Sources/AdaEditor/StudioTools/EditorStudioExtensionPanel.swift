@_spi(AdaEngine) import AdaEngine
#if os(Windows) || os(Linux)
import Foundation
#endif

struct EditorStudioExtensionInstallation: ViewModifier {
    let viewModel: EditorViewModel

    func body(content: Content) -> some View {
        #if os(Windows) || os(Linux)
        let model = viewModel.extensions
        content.fullScreenCover(isPresented: Binding(get: { model.showsInstaller }, set: { if !$0 { model.closeInstaller() } })) {
            EditorStudioExtensionInstallDialog(model: model, catalog: viewModel.workbench.uiCatalog)
        }
        #else
        content
        #endif
    }
}

#if os(Windows) || os(Linux)
private struct EditorStudioExtensionInstallDialog: View {
    let model: EditorStudioExtensionViewModel
    let catalog: UICatalog
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.45)
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("Install Extension from File…")).font(.system(size: 16, weight: .semibold))
                    if let package = model.candidate?.verified {
                        Text(package.schema.name + " " + package.manifest.version).font(.system(size: 13, weight: .semibold))
                        if let system = package.manifest.system {
                            Text(package.manifest.extensionID + " · " + package.manifest.platform.rawValue).font(.system(size: 12))
                            ScrollView(.vertical, showsIndicators: true) {
                                EditorSystemAccessView(host: nil, manifest: system, selections: [:]).padding(4)
                            }
                            .frame(height: min(240, max(64, geometry.size.height - 310)))
                        } else if package.manifest.isSpeech {
                            Text("AdaEngine · " + package.manifest.platform.rawValue)
                            Text(L10n.text("Offline dictation in English, Russian and Ukrainian. Audio stays on this device."))
                        }
                        Text(L10n.text("Compare the signing key fingerprint with the publisher's release before installing."))
                        Text(package.manifest.publisherFingerprint).font(.system(size: 11))
                    }
                    if let error = model.error { Text(L10n.tr(error)).foregroundColor(theme.editorColors.danger) }
                    if model.isBusy { Text(L10n.text("Checking extension package…")) }
                    HStack(spacing: 8) {
                        Spacer()
                        Button(L10n.text("Cancel")) { model.closeInstaller() }.disabled(model.isBusy)
                        if model.candidate != nil {
                            Button(L10n.text("Trust Publisher and Install")) { model.install(catalog: catalog) }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                                .disabled(model.isBusy)
                        }
                    }
                }
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                .font(.system(size: 12))
                .padding(16)
                .frame(width: max(0, min(470, geometry.size.width - 32)))
                .foregroundColor(theme.editorColors.text)
                .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surfaceElevated))
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 8) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .keyboardShortcuts([KeyboardShortcutAction(.escape) { model.closeInstaller() }])
    }
}

struct EditorStudioExtensionPane: View {
    let model: EditorStudioExtensionViewModel
    let workbench: EditorWorkbenchViewModel
    let project: URL
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = model.error { Text(L10n.tr(error)).foregroundColor(theme.editorColors.danger) }
            if let item = model.selectedItem {
                HStack(spacing: 10) {
                    Button(L10n.text("Back")) { model.selectedID = nil }
                        .font(.system(size: 12))
                    Text(EditorStudioToolLauncher.symbol(item.schema.icon)).font(AdaEditorMaterialSymbolFont.font(size: 17))
                    Text(item.schema.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                }
                divider
                let enabled = model.isEnabled(item, project: project)
                if let system = item.manifest.system {
                    EditorSystemExtensionReview(item: item, model: model, project: project, manifest: system)
                        .id(item.release + ":" + project.path)
                    if enabled, system.kind != .speech, item.schema.placement == nil {
                        EditorStudioExtensionToolContent(item: item, model: model, workbench: workbench, project: project, showsTitle: false)
                    }
                } else if item.manifest.isSpeech {
                    Text(L10n.text("Offline dictation in English, Russian and Ukrainian. Audio stays on this device."))
                        .font(.system(size: 12))
                } else if enabled, item.schema.placement == nil {
                    EditorStudioExtensionToolContent(item: item, model: model, workbench: workbench, project: project, showsTitle: false)
                } else {
                    Text(L10n.text("Access in this project")).font(.system(size: 13, weight: .semibold))
                    ForEach(item.schema.permissions, id: \.rawValue) { permission in
                        Text(L10n.tr(permission.studioAccessTitle))
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.muted)
                    }
                    if let route = launcherLocation(item), enabled {
                        Text(route).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    }
                }
                if enabled {
                    Button(L10n.text("Disable Extension")) { model.revoke(item, project: project) }
                        .font(.system(size: 12))
                        .accessibilityIdentifier("studio.tools.extension.disable")
                } else if item.manifest.system == nil {
                    Button(L10n.text("Allow and Enable")) { model.enable(item, project: project) }
                        .font(.system(size: 12))
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("studio.tools.extension.enable")
                }
                divider.padding(.top, 4)
                Button(L10n.text("Uninstall Extension")) { model.uninstall(item, project: project) }
                    .font(.system(size: 12))
                    .disabled(model.isBusy)
            } else {
                ForEach(model.inventory, id: \.id) { item in
                    EditorStudioToolsRow(
                        title: item.schema.name,
                        subtitle: launcherLocation(item),
                        icon: EditorStudioToolLauncher.symbol(item.schema.icon),
                        selected: model.isEnabled(item, project: project)
                    ) { model.selectedID = item.id }
                    .accessibilityIdentifier("studio.tools.extension." + item.id)
                }
            }
        }
        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
    }

    private var divider: some View { RectangleShape().fill(theme.editorColors.border).frame(height: 1) }

    private func launcherLocation(_ item: EditorStudioExtensionViewModel.Item) -> String? {
        switch item.schema.placement {
        case .menuBar: L10n.tr("Plugins") + " → " + item.schema.name
        case .panelLeft: L10n.tr("Left tool strip")
        case .panelRight: L10n.tr("Right tool strip")
        case .workspace: L10n.tr("Workspace tabs")
        case nil: nil
        }
    }
}

struct EditorStudioExtensionToolContent: View {
    let item: EditorStudioExtensionViewModel.Item
    let model: EditorStudioExtensionViewModel
    let workbench: EditorWorkbenchViewModel
    let project: URL
    var showsTitle = true
    @Environment(\.theme) private var theme

    var body: some View {
        if item.manifest.system != nil, model.isEnabled(item, project: project) {
            EditorSystemExtensionMount(item: item, model: model, workbench: workbench, project: project, showsTitle: showsTitle)
                .id(item.release + ":" + project.path + ":" + (model.systemGrant(item, project: project)?.generation.uuidString ?? ""))
        } else if model.isEnabled(item, project: project), let asset = workbench.animationAssetDocument {
            EditorStudioExtensionPanelMount(
                item: item,
                model: model,
                workbench: workbench,
                project: project,
                workspace: workbench.animationWorkspace(for: asset),
                showsTitle: showsTitle
            )
            .id(item.release + ":" + asset.id)
        } else {
            Text(L10n.text("Open a model in Animator to generate an animation."))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
        }
    }
}

private struct EditorStudioExtensionPanelMount: View {
    let item: EditorStudioExtensionViewModel.Item
    let model: EditorStudioExtensionViewModel
    let workbench: EditorWorkbenchViewModel
    let project: URL
    let workspace: EditorAnimationAssetWorkspace
    let showsTitle: Bool
    @Environment(\.theme) private var theme
    @State private var session: EditorStudioExtensionSession?
    @State private var loading: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let session {
                EditorStudioScriptPanelView(panel: session.panel, showsTitle: showsTitle)
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                    .textEditorColors(.init(
                        background: theme.editorColors.surface,
                        border: theme.editorColors.border,
                        focusedBorder: theme.editorColors.blue,
                        gutter: theme.editorColors.surface,
                        gutterRule: theme.editorColors.border,
                        currentLineBackground: .clear,
                        selection: theme.editorColors.blue.opacity(0.24)
                    ))
                    .accentColor(.white)
            } else if let error {
                Text(L10n.tr(error)).foregroundColor(theme.editorColors.danger)
            } else {
                Text(L10n.text("Checking extension package…"))
            }
        }
        .font(.system(size: 12))
        .foregroundColor(theme.editorColors.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { mount() }
        .onChange(of: EditorLocalization.shared.language) { _, _ in session?.updateContext() }
        .onDisappear {
            loading?.cancel()
            loading = nil
            session?.close()
            session = nil
        }
    }

    private func mount() {
        guard loading == nil, session == nil else {
            return
        }
        error = nil
        loading = Task {
            do {
                let package = try await EditorStudioExtensionStore.shared.toolPackage(for: item)
                try Task.checkCancellation()
                session = try EditorStudioExtensionSession(
                    package: package,
                    item: item,
                    model: model,
                    workbench: workbench,
                    project: project,
                    workspace: workspace
                )
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
            loading = nil
        }
    }
}
#endif
