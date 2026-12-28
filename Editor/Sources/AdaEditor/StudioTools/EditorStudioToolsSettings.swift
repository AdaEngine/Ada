import AdaUI
import AdaUtils

struct EditorStudioToolsSettings: View {
    let host: EditorStudioToolHost
    let configureSteamworks: (() -> Void)?
    @State private var pendingRemoval: String?
    @State private var confirmsSteamworksRemoval = false
    @State private var installTask: Task<Void, Never>?
    @Environment(\.theme) private var theme

    init(host: EditorStudioToolHost, configureSteamworks: (() -> Void)? = nil) {
        self.host = host
        self.configureSteamworks = configureSteamworks
    }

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
            if host.definitions.isEmpty && host.steamworksAddon == nil {
                Text(L10n.text("No tools found. Add tool folders under Tools/ in this project.")).font(.system(size: 12))
            }
            if let addon = host.steamworksAddon {
                steamworksRow(addon)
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
                            Button(L10n.text("Enable…")) { host.enable(definition.schema.id, presentation: .settings) }
                                .disabled(host.unavailabilityReason(definition) != nil)
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                                .accessibilityIdentifier("studio.tools.enable." + definition.schema.id)
                        }
                    }
                    Text("\(definition.schema.id) · \(definition.schema.version)")
                        .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    Text(host.isAuthorized(definition) ? L10n.text("Access allowed") : L10n.text("Access not allowed"))
                        .font(.system(size: 12))
                    ForEach(definition.schema.permissions, id: \.rawValue) { permission in
                        Text(L10n.tr(permission.studioAccessTitle)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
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

    private func steamworksRow(_ addon: EditorSteamworksAddon.Receipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("Steamworks")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(host.steamworksAddonEnabled ? L10n.text("Installed · enabled") : L10n.text("Installed · disabled"))
                    .font(.system(size: 11))
                    .foregroundColor(host.steamworksAddonEnabled ? theme.editorColors.controlPositive : theme.editorColors.muted)
            }
            Text(L10n.text("Version \(addon.version) · Windows x64"))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            if configureSteamworks != nil {
                Text(L10n.text("Open Steamworks in Project Settings to enable it for this game."))
                    .font(.system(size: 12))
            }
            if confirmsSteamworksRemoval {
                Text(L10n.text("Remove this plugin from the project?"))
                HStack {
                    Button(L10n.text("Remove Plugin")) {
                        host.uninstallSteamworksAddon()
                        confirmsSteamworksRemoval = false
                    }
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    Button(L10n.text("Cancel")) { confirmsSteamworksRemoval = false }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                }
            } else {
                HStack {
                    if let configureSteamworks {
                        Button(L10n.text("Open Steamworks Settings"), action: configureSteamworks)
                            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    }
                    Button(L10n.text("Uninstall Plugin")) { confirmsSteamworksRemoval = true }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        .accessibilityIdentifier("studio.tools.uninstall.steamworks")
                }
            }
        }
        .padding(16)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .accessibilityIdentifier("studio.tools.addon.steamworks")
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
