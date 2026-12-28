@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore

extension AdaScriptContractMode {
    var settingsName: String {
        switch self {
        case .auto: "Auto"
        case .project: "Whole project"
        case .off: "Off"
        }
    }

    var settingsHelp: String {
        switch self {
        case .auto: "The agent adds @contracts to new gameplay rule files. The compiler checks only marked files."
        case .project: "The compiler checks contracts in all files. The agent adds conditions to new gameplay rules."
        case .off: "Contract checks are off. The agent leaves existing annotations in place and adds no new ones."
        }
    }
}

struct EditorRuntimeProjectSettingsView: View {
    let projectName: String
    let viewModel: EditorSettingsWindowViewModel

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            entrySettings
            typeCheckingSettings
            profileSettings
            pluginSettings
            #if os(Windows) && arch(x86_64)
            if let editor = viewModel.editorViewModel, let project = editor.projectURL,
               editor.projectBuildSystem?.isAdaScript == true {
                EditorNativeExtensionsSettingsView(
                    editor: editor,
                    project: project,
                    steamSDK: viewModel.steamworksSDKFolder,
                    steamConfigurationSaved: viewModel.runtimeSettings.plugins.settings.steamworks.appID
                ) { [weak viewModel] review in
                    viewModel?.nativeExtensionReview = review
                }
                .id(project)
            }
            #endif
            if viewModel.hasSteamworksAddon {
                steamworksSettings
            }
            if viewModel.isRuntimePluginEnabled(.physics2D) {
                physicsSettings
            }
            if viewModel.isRuntimePluginEnabled(.physics3D) {
                physics3DSettings
            }
            if viewModel.isRuntimePluginEnabled(.audio) {
                audioSettings
            }
            renderingSettings
            assetSettings
            windowSettings
            resolvedRuntimeSettings
        }
        .onChange(of: viewModel.hasSteamworksAddon) { _, _ in viewModel.refreshSteamworksSettings() }
    }

    private var steamworksSettings: some View {
        settingsGroup(EditorSettingsPage.steamworks) {
            if viewModel.hasLegacySteamworksAddon {
                Toggle(L10n.text("Enable Steamworks"), isOn: viewModel.steamworksEnabledBinding)
                    .toggleStyle(SwitchToggleStyle(rowHeight: 32))
                    .accessibilityIdentifier("AdaEditor.Settings.Steamworks.Enabled")
            }
            settingsField(
                "1234567",
                detail: "Steam App ID",
                text: viewModel.runtimeTextBinding(\.steamworksAppID)
            )
            .accessibilityIdentifier("AdaEditor.Settings.Steamworks.AppID")
            Text(L10n.text("Steamworks SDK"))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            steamworksSDKRow
            Text(L10n.tr(viewModel.steamworksSetupStatus))
                .font(.system(size: 12))
                .foregroundColor(viewModel.steamworksSetupReady ? theme.editorColors.controlPositive : theme.editorColors.controlWarning)
                .accessibilityIdentifier("AdaEditor.Settings.Steamworks.Status")
        }
    }

    private var steamworksSDKRow: some View {
        let path = viewModel.steamworksSDKFolder?.path
        let display = path ?? L10n.tr("Folder with the unpacked SDK")
        return HStack(spacing: 8) {
            Text(display)
                .font(.system(size: 12))
                .foregroundColor(path == nil ? theme.editorColors.muted : theme.editorColors.text)
                .lineBreakMode(.byCharWrapping)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
                .overlay { RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border, lineWidth: 1) }
                .accessibilityLabel(display)
                .accessibilityIdentifier("AdaEditor.Settings.Steamworks.SDK.Path")
            Button(L10n.text("Choose Folder…")) {
                Task { await viewModel.selectSteamworksSDK() }
            }
            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("AdaEditor.Settings.Steamworks.SDK")
        }
    }

    private var physics3DSettings: some View {
        settingsGroup("PHYSICS 3D") {
            HStack(spacing: 10) {
                numericField("Gravity X", text: viewModel.runtimeTextBinding(\.physics3DGravityX))
                numericField("Gravity Y", text: viewModel.runtimeTextBinding(\.physics3DGravityY))
                numericField("Gravity Z", text: viewModel.runtimeTextBinding(\.physics3DGravityZ))
            }
            numericField(
                "Sub-steps per fixed update (1-16).",
                text: viewModel.runtimeTextBinding(\.physics3DSubStepCount),
                rule: .init(kind: .integer, minimum: 1, maximum: 16)
            )
        }
    }

    private var audioSettings: some View {
        settingsGroup("AUDIO") {
            numericField("Master volume, 0 to 1.", text: viewModel.runtimeTextBinding(\.audioMasterVolume), rule: .init(minimum: 0, maximum: 1))
        }
    }

    private var renderingSettings: some View {
        settingsGroup("RENDERING") {
            HStack(spacing: 8) {
                selectionButton("Platform Default", selected: viewModel.runtimeDraft.upscaling == nil) {
                    viewModel.selectUpscaling(nil)
                }
                selectionButton("Native Resolution", selected: viewModel.runtimeDraft.upscaling == .disabled) {
                    viewModel.selectUpscaling(.disabled)
                }
                selectionButton("Spatial Upscaling", selected: viewModel.runtimeDraft.upscaling == .spatial) {
                    viewModel.selectUpscaling(.spatial)
                }
            }
            numericField("Render scale for spatial upscaling, 0.5 to 1.", text: viewModel.runtimeTextBinding(\.renderScale), rule: .init(minimum: 0.5, maximum: 1))
            Text(L10n.text("Applies to exported players. Play inside Ada Studio keeps the editor's own render settings."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(2)
        }
    }

    private var assetSettings: some View {
        settingsGroup("ASSETS") {
            settingsField(
                "Assets/Textures/hero.png",
                detail: "Assets loaded before the first frame, comma-separated project-relative paths. Empty preloads everything in exported native players.",
                text: viewModel.runtimeTextBinding(\.preloadPaths)
            )
        }
    }

    private var resolvedRuntimeSettings: some View {
        settingsGroup("RESOLVED RUNTIME") {
            Text(viewModel.resolvedRuntimeManifestText)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .accessibilityIdentifier("AdaEditor.Settings.ResolvedRuntime")
        }
    }

    private var typeCheckingSettings: some View {
        settingsGroup("TYPE CHECKING") {
            HStack(spacing: 8) {
                selectionButton(
                    "Dynamic",
                    selected: viewModel.adaScriptTypeChecking == .dynamic
                ) {
                    viewModel.selectTypeChecking(.dynamic)
                }
                selectionButton(
                    "Strict",
                    selected: viewModel.adaScriptTypeChecking == .strict
                ) {
                    viewModel.selectTypeChecking(.strict)
                }
            }
            Text(L10n.text("Dynamic preserves AdaScript runtime typing. Strict checks annotated values across the project; @strict enables it for one file."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(2)
            contractSettings
        }
    }

    private var contractSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("ADASCRIPT CONTRACTS"))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.controlInfo)
            Divider()
            HStack(spacing: 8) {
                ForEach(AdaScriptContractMode.allCases, id: \.self) { mode in
                    selectionButton(mode.settingsName, selected: viewModel.adaScriptContracts == mode) {
                        viewModel.adaScriptContracts = mode
                        viewModel.runtimeSettingsStatusMessage = ""
                    }
                    .accessibilityIdentifier("AdaEditor.Contracts." + mode.rawValue)
                }
            }
            Text(L10n.tr(viewModel.adaScriptContracts.settingsHelp))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
        }
    }

    private var entrySettings: some View {
        settingsGroup(EditorSettingsPage.runtimeEntry) {
            settingsField("Game", detail: "AdaScript module name.", text: viewModel.runtimeTextBinding(\.moduleName))
                .accessibilityIdentifier("AdaEditor.Settings.RuntimeEntry.View")
            settingsField(
                "game.bootstrap",
                detail: "Optional @system id using the startup scheduler.",
                text: viewModel.runtimeTextBinding(\.startupSystem)
            )
        }
    }

    private var profileSettings: some View {
        settingsGroup("RUNTIME PROFILE") {
            HStack(spacing: 8) {
                ForEach(AdaProjectRuntimePluginPreset.allCases, id: \.self) { preset in
                    selectionButton(
                        preset.displayName,
                        selected: viewModel.runtimeSettings.plugins.preset == preset
                    ) {
                        viewModel.selectRuntimePreset(preset)
                    }
                }
            }
        }
    }

    private var pluginSettings: some View {
        settingsGroup("FEATURE PLUGINS") {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(EditorAdaScriptRuntimePluginCatalog.settingsSections) { section in
                    pluginSection(section)
                }
            }
        }
    }

    private func pluginSection(_ section: EditorAdaScriptRuntimePluginSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title.uppercased())
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("AdaEditor.Settings.PluginSection.\(section.id)")
            if !section.plugins.isEmpty {
                pluginRows(section.plugins)
            }
            ForEach(section.sections) { child in
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr(child.title))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.text)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityIdentifier("AdaEditor.Settings.PluginSection.\(section.id).\(child.id)")
                    pluginRows(child.plugins)
                }
                .padding(.leading, 16)
            }
        }
    }

    private func pluginRows(_ pluginIDs: [AdaProjectRuntimePluginID]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(pluginIDs, id: \.self) { pluginID in
                if let descriptor = EditorAdaScriptRuntimePluginCatalog.descriptorByID[pluginID] {
                    pluginRow(descriptor)
                }
            }
        }
    }

    private func pluginRow(_ descriptor: EditorAdaScriptRuntimePluginDescriptor) -> some View {
        let isEnabled = viewModel.isRuntimePluginEnabled(descriptor.id)
        return settingsRow(title: descriptor.displayName, detail: descriptor.id.rawValue) {
            selectionButton(isEnabled ? "Enabled" : "Disabled", selected: isEnabled) {
                viewModel.toggleRuntimePlugin(descriptor.id)
            }
        }
    }

    private var physicsSettings: some View {
        settingsGroup("PHYSICS 2D") {
            HStack(spacing: 10) {
                numericField("Gravity X", text: viewModel.runtimeTextBinding(\.gravityX))
                numericField("Gravity Y", text: viewModel.runtimeTextBinding(\.gravityY))
            }
        }
    }

    private var windowSettings: some View {
        settingsGroup("DISPLAY") {
            settingsField(
                projectName,
                detail: "Window title. Empty uses the project name.",
                text: viewModel.runtimeTextBinding(\.windowTitle)
            )
            HStack(spacing: 10) {
                numericField("Width", text: viewModel.runtimeTextBinding(\.windowWidth))
                numericField("Height", text: viewModel.runtimeTextBinding(\.windowHeight))
            }
            selectionButton(
                viewModel.runtimeDraft.windowIsResizable ? "Resizable" : "Fixed Size",
                selected: viewModel.runtimeDraft.windowIsResizable,
                action: viewModel.toggleRuntimeWindowResizable
            )
        }
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        if viewModel.showsPage(title) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.tr(title))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.blue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("AdaEditor.Settings.Group.\(title)")
                Divider()
                content()
            }
        }
    }

    private func settingsRow<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder control: @escaping () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr(title))
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(L10n.tr(detail))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
            }
            Spacer()
            control()
        }
        .padding(.vertical, 8)
    }

    private func numericField(_ title: String, text: Binding<String>, rule: EditorNumericField.Rule = .init()) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr(title)).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            EditorNumericField.bound(title, text: text, rule: rule, context: { projectName })
        }
    }

    private func settingsField(_ placeholder: String, detail: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr(detail))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            TextField(L10n.tr(placeholder), text: text)
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34, maxHeight: 34)
                .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface))
                .overlay {
                    RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border, lineWidth: 1)
                }
                .textFieldStyle(PlainTextFieldStyle())
        }
    }

    private func selectionButton(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 11))
                .foregroundColor(selected ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    RoundedRectangleShape(cornerRadius: 6)
                        .fill(selected ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.surface)
                )
        }
        .buttonStyle(DefaultButtonStyle())
    }
}
