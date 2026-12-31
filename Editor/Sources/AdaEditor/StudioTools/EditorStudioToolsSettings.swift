import AdaUI
import AdaUtils

struct EditorStudioToolsSettings: View {
    let host: EditorStudioToolHost
    @State private var pendingRemoval: String?
    @State private var installTask: Task<Void, Never>?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if EditorStudioToolsPlatform.current != nil {
                Button(L10n.text("Install Plugin ZIP"), action: install)
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                    .disabled(installTask != nil)
                    .accessibilityIdentifier("studio.tools.install-zip")
            }
            Text(L10n.text("Access applies only to this project on this computer. Revoking it stops the tool and closes its panels."))
                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            if let error = host.error {
                Text(L10n.tr(error)).font(.system(size: 12)).foregroundColor(Color(red: 0.9, green: 0.3, blue: 0.2))
            }
            if host.definitions.isEmpty {
                Text(L10n.text("No tools found. Add tool folders under Tools/ in this project.")).font(.system(size: 12))
            }
            ForEach(host.definitions, id: \.schema.id) { definition in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(definition.schema.name).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        if host.isAuthorized(definition) {
                            Button(L10n.text("Revoke Access")) { host.disable(definition.schema.id) }
                                .font(.system(size: 12))
                                .foregroundColor(Color(red: 232 / 255, green: 96 / 255, blue: 96 / 255))
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                                .accessibilityIdentifier("studio.tools.revoke." + definition.schema.id)
                        } else {
                            Button(host.accessSuspended(definition) ? L10n.text("Review Access…") : L10n.text("Enable…")) {
                                host.enable(definition.schema.id, presentation: .settings)
                            }
                                .disabled(host.unavailabilityReason(definition) != nil)
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                                .accessibilityIdentifier("studio.tools.enable." + definition.schema.id)
                        }
                    }
                    Text("\(definition.schema.id) · \(definition.schema.version)")
                        .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    if host.accessSuspended(definition) {
                        Text(L10n.text("Access suspended")).font(.system(size: 13, weight: .semibold)).foregroundColor(theme.editorColors.controlWarning)
                        Text(L10n.text("Plugin access changed. Review access again.")).font(.system(size: 12))
                    } else {
                        Text(host.isAuthorized(definition) ? L10n.text("Access allowed") : L10n.text("Access not allowed"))
                            .font(.system(size: 12)).foregroundColor(host.isAuthorized(definition) ? theme.editorColors.controlPositive : theme.editorColors.muted)
                    }
                    if let system = definition.manifest?.system {
                        EditorSystemAccessView(host: host, manifest: system, selections: host.systemGrant(definition.schema.id)?.selections ?? [:])
                        if system.kind == .service && host.enabledIDs.contains(definition.schema.id) {
                            Button(L10n.text("Run Plugin")) { host.runService(definition) }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                                .accessibilityIdentifier("studio.tools.run." + definition.schema.id)
                        }
                    } else {
                        ForEach(definition.schema.permissions, id: \.rawValue) { permission in
                            Text(L10n.tr(permission.studioAccessTitle)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                        }
                    }
                    if let manifest = definition.manifest {
                        if host.enabledIDs.contains(definition.schema.id), !manifest.actions.isEmpty {
                            Toggle(L10n.text("Allow Ada AI to use this plugin"), isOn: Binding(
                                get: { host.pluginAIIDs.contains(definition.schema.id) },
                                set: { host.setPluginAI(definition.schema.id, allowed: $0) }
                            ))
                            .toggleStyle(SwitchToggleStyle(rowHeight: EditorStudioToolsPlatform.usesTouchLayout ? 44 : 32))
                            Text(L10n.text("Enabled actions can send their results to the selected AI provider."))
                                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                            ForEach(manifest.actions, id: \.id) { action in
                                Text(EditorLocalization.shared.language == .russian ? action.title.ru : action.title.en).font(.system(size: 12))
                            }
                        }
                        if pendingRemoval == definition.schema.id {
                            Text(L10n.text("Remove this plugin from the project?"))
                            HStack {
                                Button(L10n.text("Remove Plugin")) {
                                    host.uninstallPlugin(definition)
                                    pendingRemoval = nil
                                }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                                Button(L10n.text("Cancel")) { pendingRemoval = nil }
                                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                            }
                        } else if EditorStudioPluginInstaller.isManaged(definition) {
                            Button(L10n.text("Uninstall Plugin")) { pendingRemoval = definition.schema.id }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        }
                    }
                    if let reason = host.unavailabilityReason(definition) {
                        Text(reason).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    }
                }
                .padding(16)
                .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
            }
        }
        .onDisappear {
            installTask?.cancel()
            installTask = nil
        }
        .accessibilityIdentifier("studio.tools.project-settings")
    }

    private func install() {
        guard installTask == nil else {
            return
        }
        let generation = host.projectGeneration
        installTask = Task {
            defer { if !Task.isCancelled { installTask = nil } }
            guard let url = await EditorStudioPluginPicker.pick(title: "Install Plugin ZIP", extensions: ["zip"]), !Task.isCancelled else {
                return
            }
            do {
                try await EditorStudioPluginPicker.withReadableFile(url, limit: EditorStudioPluginInstaller.archiveLimit) { file in
                    host.installPlugin(file, generation: generation)
                }
            } catch is CancellationError {
                return
            } catch {
                if host.projectGeneration == generation {
                    host.error = EditorStudioPluginManifest.Failure.archive.localizedDescription
                }
            }
        }
    }
}
