@_spi(AdaEngine) import AdaEngine
#if os(Windows)
import Foundation
#endif

struct EditorStudioExtensionInstallation: ViewModifier {
    let viewModel: EditorViewModel

    func body(content: Content) -> some View {
        #if os(Windows)
        let model = viewModel.extensions
        content.fullScreenCover(isPresented: Binding(get: { model.showsInstaller }, set: { if !$0 { model.closeInstaller() } })) {
            EditorStudioExtensionInstallDialog(model: model)
        }
        #else
        content
        #endif
    }
}

#if os(Windows)
private struct EditorStudioExtensionInstallDialog: View {
    let model: EditorStudioExtensionViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.45)
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("Install Extension from File…")).font(.system(size: 16, weight: .semibold))
                    if let manifest = model.candidate?.manifest {
                        Text(manifest.panel.title.localized + " " + manifest.version).font(.system(size: 13, weight: .semibold))
                        Text(L10n.text("Compare the signing key fingerprint with the publisher's release before installing."))
                        Text(manifest.publisherFingerprint).font(.system(size: 11))
                    }
                    if let error = model.error { Text(L10n.tr(error)).foregroundColor(theme.editorColors.danger) }
                    if model.isBusy { Text(L10n.text("Checking extension package…")) }
                    HStack(spacing: 8) {
                        Spacer()
                        Button(L10n.text("Cancel")) { model.closeInstaller() }.disabled(model.isBusy)
                        if model.candidate != nil {
                            Button(L10n.text("Trust Publisher and Install")) { model.install() }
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
                    Text(EditorStudioToolLauncher.symbol(item.manifest.icon)).font(AdaEditorMaterialSymbolFont.font(size: 17))
                    Text(item.manifest.panel.title.localized).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                }
                divider
                let enabled = model.isEnabled(item, project: project)
                if enabled, item.manifest.placement == nil {
                    EditorStudioExtensionToolContent(item: item, model: model, workbench: workbench, project: project, showsTitle: false)
                } else {
                    Text(L10n.text("Access in this project")).font(.system(size: 13, weight: .semibold))
                    Text(L10n.text("Allow this extension to use the open model's rig to generate and preview animation in this project."))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                    if let route = launcherLocation(item), enabled {
                        Text(route).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    }
                }
                if enabled {
                    Button(L10n.text("Disable Extension")) { model.revoke(item, project: project) }
                        .font(.system(size: 12))
                        .accessibilityIdentifier("studio.tools.extension.disable")
                } else {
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
                        title: item.manifest.panel.title.localized,
                        subtitle: launcherLocation(item),
                        icon: EditorStudioToolLauncher.symbol(item.manifest.icon),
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
        switch item.manifest.placement {
        case .menuBar: L10n.tr("Plugins") + " → " + item.manifest.panel.title.localized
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
        VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                HStack(spacing: 7) {
                    Text(EditorStudioToolLauncher.symbol(item.manifest.icon)).font(AdaEditorMaterialSymbolFont.font(size: 18))
                    Text(item.manifest.panel.title.localized).font(.system(size: 14, weight: .semibold))
                }
            }
            if model.isEnabled(item, project: project), let asset = workbench.animationAssetDocument {
                EditorStudioAnimationExtensionPanel(
                    item: item,
                    model: model,
                    workbench: workbench,
                    project: project,
                    workspace: workbench.animationWorkspace(for: asset)
                )
                .font(.system(size: 12))
                .id(item.release + ":" + asset.id)
            } else {
                Text(L10n.text("Open a model in Animator to generate an animation."))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                Spacer()
            }
        }
        .foregroundColor(theme.editorColors.text)
    }
}

private struct EditorStudioAnimationExtensionPanel: View {
    let item: EditorStudioExtensionStore.InventoryItem
    let model: EditorStudioExtensionViewModel
    let workbench: EditorWorkbenchViewModel
    let project: URL
    let workspace: EditorAnimationAssetWorkspace
    @Environment(\.theme) private var theme
    @State private var prompt = ""
    @State private var duration = ""
    @State private var name = ""
    @State private var job: Task<Void, Never>?
    @State private var stage: String?
    @State private var error: String?
    @State private var draft: Draft?

    private struct Draft {
        let clip: AnimationLibraryClip
        let target: EditorAnimationAssetWorkspace.ExtensionTarget
        let selectedAnimation: String
        let graph: AnimationGraph?
        let repeats: Bool
        let playing: Bool
        let time: Double
    }

    private var limits: EditorStudioExtensionManifest.Panel.Duration { item.manifest.panel.duration ?? .standard }
    private var targetIsOpen: Bool {
        workbench.animationAssetDocument?.id == workspace.document.id && model.isEnabled(item, project: project)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(L10n.text("Model")).foregroundColor(theme.editorColors.muted)
                Spacer(minLength: 0)
                let source = workspace.sourceLibrary?.binding.sourceAsset
                Text(source.map { URL(fileURLWithPath: $0).lastPathComponent } ?? workspace.document.title).lineLimit(2)
            }
            separator
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    if draft != nil {
                        Text(L10n.text("Clip name"))
                        TextField(L10n.tr("Clip name"), text: $name)
                            .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                            .disabled(job != nil)
                        Text(L10n.text("Previewing generated animation")).foregroundColor(theme.editorColors.muted)
                    } else {
                        form
                    }
                }.padding(.vertical, 4)
            }.frame(maxHeight: .infinity, alignment: .topLeading)
            if let stage { Text(stage).foregroundColor(theme.editorColors.muted) }
            if let error { Text(error).foregroundColor(theme.editorColors.danger) }
            separator
            actions
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { if duration.isEmpty { duration = String(format: "%g", limits.initial) } }
        .onDisappear { job?.cancel(); restorePreview() }
        .accessibilityIdentifier("AdaEditor.StudioTools.AnimationExtension")
    }

    private var separator: some View { RectangleShape().fill(theme.editorColors.border).frame(height: 1) }

    private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            let label = item.manifest.panel.descriptionLabel?.localized ?? L10n.tr("Describe the movement")
            Text(label)
            TextEditor(
                item.manifest.panel.descriptionPlaceholder?.localized ?? "",
                text: $prompt,
                showsLineNumbers: false,
                showsScrollIndicators: true,
                wrapsLines: true
            )
                .accessibilityLabel(label)
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
                .accentColor(.white)
                .textEditorColors(.init(
                    background: theme.editorColors.surface,
                    border: theme.editorColors.border,
                    focusedBorder: theme.editorColors.blue,
                    gutter: theme.editorColors.surface,
                    gutterRule: theme.editorColors.border,
                    currentLineBackground: .clear,
                    selection: theme.editorColors.blue.opacity(0.24)
                ))
                .textEditorEditable(job == nil)
                .frame(height: 64)
                .disabled(job != nil)
            HStack(spacing: 6) {
                Text(L10n.text("Duration in seconds"))
                EditorNumericField.bound(
                    "Duration in seconds",
                    text: $duration,
                    rule: .init(minimum: limits.minimum, maximum: limits.maximum, step: 0.1),
                    height: 28
                )
                    .frame(maxWidth: 68)
                    .disabled(job != nil)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if job != nil {
                Button(L10n.text("Cancel")) { job?.cancel() }
            } else if draft != nil {
                Button(L10n.text("Discard")) { restorePreview(); error = nil }
                action("Save Clip…", enabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { save() }
            } else {
                let ready = !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && prompt.utf8.count <= 4096
                    && Double(duration).map { (limits.minimum...limits.maximum).contains($0) } == true
                action(error == nil ? "Generate" : "Retry", enabled: ready && workspace.sourceLibrary != nil) { generate() }
            }
        }
    }

    private func action(_ title: String, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Text(L10n.tr(title)) }
            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
            .disabled(!enabled)
    }

    private func generate() {
        guard job == nil, let seconds = Double(duration), targetIsOpen else {
            return
        }
        let description = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        error = nil
        stage = L10n.tr("Preparing extension…")
        job = Task {
            defer { stage = nil; job = nil }
            do {
                let target = try workspace.extensionTarget()
                let clip = try await EditorStudioExtensionWorker.shared.generate(
                    item: item, prompt: description, duration: seconds, binding: target.binding
                ) { status in await MainActor.run { if let message = item.manifest.panel.messages?[status] { stage = message.localized } } }
                try Task.checkCancellation()
                guard targetIsOpen, try workspace.extensionTarget() == target else { throw EditorStudioExtensionError.unavailable }
                let preview = workspace.preview
                let previous = Draft(
                    clip: clip,
                    target: target,
                    selectedAnimation: preview.selectedAnimation,
                    graph: preview.animationGraph,
                    repeats: preview.animationRepeats,
                    playing: preview.playsAnimation,
                    time: preview.playbackTime
                )
                let result = AnimationLibrary(binding: target.binding, clips: [clip])
                try preview.installAnimationLibraries((workspace.library.map { [$0.library] } ?? []) + [result])
                preview.animationGraph = nil
                preview.selectedAnimation = result.runtimeName(for: clip.id)
                preview.animationRepeats = true
                preview.playsAnimation = true
                preview.seekGraph(to: 0)
                draft = previous
                name = item.manifest.panel.clipName.localized
            } catch is CancellationError {} catch { report(error) }
        }
    }

    private func restorePreview() {
        guard let draft else {
            return
        }
        self.draft = nil
        let preview = workspace.preview
        guard preview.asset.map(ObjectIdentifier.init) == draft.target.asset else {
            return
        }
        workspace.refreshLibrary()
        preview.animationGraph = draft.graph
        preview.selectedAnimation = draft.selectedAnimation
        preview.animationRepeats = draft.repeats
        preview.playsAnimation = draft.playing
        preview.seekGraph(to: draft.time)
    }

    private func save() {
        guard job == nil, let draft, targetIsOpen else {
            return
        }
        job = Task {
            defer { job = nil }
            do {
                guard try await EditorStudioExtensionStore.shared.isActive(item), targetIsOpen else { throw EditorStudioExtensionError.unavailable }
                try Task.checkCancellation()
                var clip = draft.clip
                clip.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                try workspace.saveExtensionClip(clip, target: draft.target)
                self.draft = nil
                error = nil
            } catch is CancellationError {} catch { report(error) }
        }
    }

    private func report(_ value: any Error) {
        if let failure = value as? EditorStudioExtensionError, case .workerFailed(let status) = failure, let message = item.manifest.panel.messages?[status] {
            error = message.localized
        } else {
            error = L10n.tr(value.localizedDescription)
        }
    }
}

extension EditorStudioExtensionManifest.Localized {
    @MainActor var localized: String { value(russian: EditorLocalization.shared.language == .russian) }
}
#endif
