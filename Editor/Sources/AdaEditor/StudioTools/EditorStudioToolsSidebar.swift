import AdaUI
import AdaUtils

struct EditorStudioToolsSidebar: View {
    let host: EditorStudioToolHost
    var viewModel: EditorViewModel?
    var onOpenSettings: () -> Void = {}
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("Studio Tools")).font(.system(size: 14, weight: .semibold))
                Spacer()
                EditorSceneToolbarButton(
                    title: "Reload Studio Tools",
                    symbol: "\u{E5D5}",
                    identifier: "studio.tools.reload",
                    restingFill: theme.editorColors.surface,
                    size: actionSize
                ) {
                    host.reload()
                    #if os(Windows) || os(Linux)
                    if let viewModel { Task { await viewModel.extensions.reload() } }
                    #endif
                }
                EditorSceneToolbarButton(
                    title: "Studio Tools settings",
                    symbol: "\u{E8B8}",
                    identifier: "studio.tools.settings",
                    restingFill: theme.editorColors.surface,
                    size: actionSize,
                    action: onOpenSettings
                )
            }
            RectangleShape().fill(theme.editorColors.border).frame(height: 1)
            #if os(Windows) || os(Linux)
            if let viewModel, let project = viewModel.projectURL {
                EditorStudioExtensionPane(model: viewModel.extensions, workbench: viewModel.workbench, project: project)
            }
            #endif
            if showsProjectTools { projectTools }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.editorColors.surfaceElevated)
        .foregroundColor(theme.editorColors.text)
        .accessibilityIdentifier("studio.tools.sidebar")
        .onAppear { host.reviewAvailableTools() }
    }

    private var showsProjectTools: Bool {
        #if os(Windows) || os(Linux)
        viewModel?.extensions.selectedItem == nil
        #else
        true
        #endif
    }

    @ViewBuilder private var projectTools: some View {
        if let error = host.error {
            Text(error).foregroundColor(Color(red: 0.9, green: 0.3, blue: 0.2)).font(.system(size: 11))
        }
        if !host.reviewCandidateIDs.isEmpty {
            Button(L10n.text("Review Tool Access")) { host.reviewAvailableTools() }
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                .accessibilityIdentifier("studio.tools.review-access")
        }
        ForEach(host.legacyLibraryIDs, id: \.self) { id in
            EditorStudioToolsRow(title: host.workbenchTitle(id), icon: "\u{E869}") {
                host.openPluginWorkbench(id)
            }
            .accessibilityIdentifier("studio.plugin-workbench.open." + id)
        }
        if let panel = host.legacyPanels.first(where: { $0.id == host.selectedPanelID }) ?? host.legacyPanels.first {
            if host.legacyPanels.count > 1 {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(host.legacyPanels, id: \.id) { item in
                            Button(item.title) { host.selectedPanelID = item.id }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: panel.id == item.id))
                        }
                    }
                }
                .frame(height: 32)
            }
            EditorStudioScriptPanelView(panel: panel)
        } else if host.activePluginLibrary == nil, !hasInstalledExtensions {
            Text(host.definitions.isEmpty ? L10n.text("Add a .ada tool and its .ui under Tools/ in this project.") : L10n.text("Tool access is managed in Project Settings."))
                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            Spacer()
        }
    }

    private var actionSize: Float { EditorStudioToolsPlatform.usesTouchLayout ? 44 : 26 }

    private var hasInstalledExtensions: Bool {
        #if os(Windows) || os(Linux)
        viewModel?.extensions.inventory.isEmpty == false
        #else
        false
        #endif
    }
}

struct EditorStudioToolsRow: View {
    let title: String
    var subtitle: String?
    let icon: String
    var selected = false
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Text(icon).font(AdaEditorMaterialSymbolFont.font(size: 18)).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundColor(theme.editorColors.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Text("\u{E5CC}").font(AdaEditorMaterialSymbolFont.font(size: 16))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: EditorStudioToolsPlatform.usesTouchLayout ? 44 : 32, alignment: .leading)
        }
        .buttonStyle(EditorStudioCollectionCardStyle(theme: theme, selected: selected))
        .accessibilityLabel(title)
    }
}

struct EditorStudioScriptPanelView: View {
    let panel: EditorStudioToolPanel
    var showsTitle = true
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if showsTitle { Text(panel.title).font(.system(size: 14, weight: .semibold)) }
            if let error = panel.error {
                Text(error).foregroundColor(theme.editorColors.danger).font(.system(size: 11))
            }
            if panel.runtime.schema.apiVersion == 5 {
                scene
                    .font(.system(size: 12))
                    .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
            } else {
                scene
            }
        }
    }

    private var scene: some View {
        UISceneView(session: panel.session)
            .id(panel.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
