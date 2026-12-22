#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
#if canImport(UIKit)
import UIKit
#endif
import Foundation

struct MobileEditorAgentSettingsScreen: View {
    @Environment(\.theme) private var theme
    let modelStore: MobileEditorProviderModelStore
    let projectURL: URL?
    let showModelPicker: () -> Void

    private var apiURL: String {
        get { modelStore.apiURL }
        nonmutating set { modelStore.apiURL = newValue }
    }
    private var apiKey: String {
        get { modelStore.apiKey }
        nonmutating set { modelStore.apiKey = newValue }
    }
    @State private var statusMessage = ""
    @State private var imageAPIKey = ""
    @State private var deviceCode: MobileCodexDeviceCode?
    @State private var isCodeCopied = false
    @State private var isAuthorizing = false
    @State private var authorizationBrowser = MobileCodexAuthorizationBrowser()
    @State private var authorizationTask: Task<Void, Never>?
    @State private var sloppyInvites = EditorAgentCatalogViewModel()

    var body: some View {
        MobileEditorPageScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(L10n.text("Connect an account, then choose a model for your projects."))
                    .font(MobileEditorFont.font(size: 13))
                    .foregroundColor(theme.editorColors.muted)

                modelSelection
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("Ada AI · Coder Next")).font(MobileEditorFont.navigationFont(size: 20)).foregroundColor(theme.editorColors.text)
                        EditorAICreditsDetails()
                        if modelStore.selectedProvider == .ada, !modelStore.errorMessage.isEmpty {
                            Text(L10n.tr(modelStore.errorMessage)).font(MobileEditorFont.font(size: 13)).foregroundColor(theme.editorColors.text).lineLimit(4)
                                .accessibilityIdentifier("AdaEditor.Mobile.CloudAIError")
                        }
                        MobileEditorPrimaryButton(title: "Use Ada AI") { _ = modelStore.useCloudAI() }
                            .accessibilityIdentifier("AdaEditor.Mobile.UseCloudAI")
                        if EditorCloudAccount.shared.accountID == nil {
                            MobileEditorPrimaryButton(title: "Sign in to Ada Cloud") {
                                EditorCloudAccount.shared.perform { try await EditorCloudAccount.shared.signInOnWebsite() }
                            }
                        } else if !EditorCloudAccount.shared.pro, EditorCloudAccount.shared.billingAvailable {
                            MobileEditorPrimaryButton(title: "Subscribe to Cloud Pro") {
                                EditorCloudAccount.shared.perform { try await EditorCloudAccount.shared.buyPro() }
                            }
                        }
                        if !EditorCloudAccount.shared.status.isEmpty {
                            Text(L10n.tr(EditorCloudAccount.shared.status)).font(MobileEditorFont.font(size: 12)).foregroundColor(theme.editorColors.muted).lineLimit(3)
                        }
                    }.padding(17)
                }
                MobileEditorCard {
                    EditorSloppyInviteSettingsView(catalog: sloppyInvites)
                        .padding(17)
                }
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        MobileChatGPTPlanSettings {
                            switchProvider(to: .chatGPTPlan)
                            showModelPicker()
                        }
                        Text(L10n.text("Codex authorization"))
                            .font(MobileEditorFont.navigationFont(size: 20))
                            .foregroundColor(theme.editorColors.text)
                        Text(MobileCodexCredentialStore.load() == nil ? "Sign in with your ChatGPT account to use Codex." : "Codex is connected on this device.")
                            .font(MobileEditorFont.font(size: 13))
                            .foregroundColor(theme.editorColors.muted)
                        if let deviceCode {
                            HStack(spacing: 10) {
                                Text(deviceCode.userCode)
                                    .font(MobileEditorFont.font(size: 32))
                                    .foregroundColor(theme.editorColors.blue)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityIdentifier("AdaEditor.Mobile.CodexDeviceCode")
                                Button {
                                    MobileEditorPlatform.copy(deviceCode.userCode)
                                    isCodeCopied = true
                                } label: {
                                    Text(isCodeCopied ? L10n.text("Copied") : L10n.text("Copy"))
                                        .font(MobileEditorFont.font(size: 13))
                                        .foregroundColor(theme.editorColors.blue)
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .background(RoundedRectangleShape(cornerRadius: 10).fill(theme.editorColors.blue.opacity(0.12)))
                                        .overlay {
                                            RoundedRectangleShape(cornerRadius: 10)
                                                .stroke(theme.editorColors.blue.opacity(0.35), lineWidth: 1)
                                                .allowsHitTesting(false)
                                        }
                                }
                                .buttonStyle(DefaultButtonStyle())
                                .accessibilityIdentifier("AdaEditor.Mobile.CopyCodexDeviceCode")
                            }
                            .padding(.vertical, 8)
                            Text(L10n.text("Paste this code in the sign-in window to finish signing in."))
                                .font(MobileEditorFont.font(size: 12))
                                .foregroundColor(theme.editorColors.muted)
                        }
                        MobileEditorPrimaryButton(
                            title: isAuthorizing ? "Waiting for Codex…" : (MobileCodexCredentialStore.load() == nil ? "Authorize Codex" : "Reconnect Codex"),
                            action: authorizeCodex
                        )
                        .disabled(isAuthorizing)
                        .accessibilityIdentifier("AdaEditor.Mobile.AuthorizeCodex")
                        if !statusMessage.isEmpty {
                            Text(statusMessage)
                                .font(MobileEditorFont.font(size: 12))
                                .foregroundColor(theme.editorColors.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("AdaEditor.Mobile.CodexAuthorizationStatus")
                        }
                        if MobileCodexCredentialStore.load() != nil {
                            Button(L10n.text("Disconnect Codex"), action: disconnectCodex)
                                .foregroundColor(theme.editorColors.muted)
                                .frame(minHeight: 44)
                                .disabled(isAuthorizing)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(17)
                }

                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L10n.text("OpenAI compatible API"))
                            .font(MobileEditorFont.navigationFont(size: 20))
                            .foregroundColor(theme.editorColors.text)
                        settingsField("API URL", placeholder: MobileSloppyCredentials.defaultAPIURL, text: Binding(get: { apiURL }, set: { apiURL = $0 }))
                        apiKeyButton(isConfigured: !apiKey.isEmpty, emptyTitle: "Set API key", action: updateAPIKey)

                        MobileEditorPrimaryButton(title: "Choose API model") {
                            switchProvider(to: .api)
                            showModelPicker()
                        }
                        .disabled(apiKey.isEmpty)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(17)
                }

                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("Image generation"))
                            .font(MobileEditorFont.navigationFont(size: 20))
                            .foregroundColor(theme.editorColors.text)
                        if let projectURL {
                            EditorImageProviderSettings(
                                projectURL: projectURL,
                                agentProvider: imageAgentProvider,
                                hasCodex: MobileCodexCredentialStore.load() != nil,
                                hasAPIKey: !imageAPIKey.isEmpty || (!apiKey.isEmpty && URL(string: apiURL)?.host == "api.openai.com"),
                                connectCodex: { _ in authorizeCodex() },
                                setAPIKey: updateImageAPIKey
                            )
                        } else {
                            Text(L10n.text("Open a project to select its image provider."))
                                .font(MobileEditorFont.font(size: 12))
                                .foregroundColor(theme.editorColors.muted)
                            apiKeyButton(isConfigured: !imageAPIKey.isEmpty, emptyTitle: "Set image API key", action: updateImageAPIKey)
                                .accessibilityIdentifier("AdaEditor.Mobile.ImageAPIKey")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(17)
                }

                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(MobileEditorFont.font(size: 13))
                        .foregroundColor(theme.editorColors.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("AdaEditor.Mobile.AgentSettingsStatus")
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .background(theme.editorColors.background)
        .onAppear {
            reloadModels()
            Task { @MainActor in
                do {
                    imageAPIKey = try await EditorOpenAIImageCredentialStore().apiKey()
                } catch EditorImageCredentialError.missingAPIKey {
                    imageAPIKey = ""
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
        .onDisappear {
            modelStore.cancel()
            authorizationTask?.cancel()
            authorizationBrowser.dismiss()
        }
    }

    private var imageAgentProvider: EditorImageProvider? {
        switch modelStore.selectedProvider {
        case .codex: .codex
        case .api: URL(string: apiURL)?.host == "api.openai.com" ? .openAI : nil
        case .ada, .chatGPTPlan: nil
        }
    }

    private func apiKeyButton(isConfigured: Bool, emptyTitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(isConfigured ? "API key saved securely" : emptyTitle)
                    .foregroundColor(theme.editorColors.text)
                Spacer()
                Text(isConfigured ? "Change" : L10n.text("Add"))
                    .foregroundColor(theme.editorColors.blue)
            }
            .font(MobileEditorFont.font(size: 14))
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangleShape(cornerRadius: 10).fill(theme.editorColors.background))
            .overlay {
                RoundedRectangleShape(cornerRadius: 10)
                    .stroke(theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(DefaultButtonStyle())
    }

    private func settingsField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr(title))
                .font(MobileEditorFont.font(size: 11))
                .foregroundColor(theme.editorColors.muted)
            TextField(L10n.tr(placeholder), text: text)
                .textFieldStyle(PlainTextFieldStyle())
                .font(MobileEditorFont.font(size: 14))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 14)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                .background(RoundedRectangleShape(cornerRadius: 12).fill(theme.editorColors.background))
                .overlay {
                    RoundedRectangleShape(cornerRadius: 12)
                        .stroke(theme.editorColors.border.opacity(0.9), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
    }

    private var modelSelection: some View {
        Button {
            modelStore.beginSelection()
            showModelPicker()
        } label: {
            MobileEditorCard {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(L10n.text("MODEL · \(modelStore.selectedProviderTitle)"))
                            .font(MobileEditorFont.font(size: 11))
                            .foregroundColor(theme.editorColors.muted)
                        Text(modelStore.selectedModelID.isEmpty ? "Choose a model" : modelStore.selectedTitle)
                            .font(MobileEditorFont.navigationFont(size: 20))
                            .foregroundColor(theme.editorColors.text)
                            .lineLimit(1)
                        Text(modelStore.isLoading ? "Loading available models…" : "Search and select in the model picker")
                            .font(MobileEditorFont.font(size: 12))
                            .foregroundColor(theme.editorColors.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\u{E5CC}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 24))
                        .foregroundColor(theme.editorColors.blue)
                }
                .padding(18)
            }
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Mobile.ChooseModel")
    }

    private func switchProvider(to selected: MobileAgentProvider) {
        modelStore.switchProvider(to: selected)
    }

    private func saveProvider() {
        if !modelStore.save() { statusMessage = modelStore.errorMessage }
    }

    private func reloadModels() {
        modelStore.reload()
    }

    private func updateAPIKey() {
        MobileSloppyAPIKeyPrompt.present(currentValue: apiKey) { value in
            apiKey = value
            switchProvider(to: .api)
            saveProvider()
            reloadModels()
        }
    }

    private func updateImageAPIKey() {
        MobileSloppyAPIKeyPrompt.present(currentValue: imageAPIKey) { key in
            Task { @MainActor in
                do {
                    try await EditorOpenAIImageCredentialStore().save(key)
                    imageAPIKey = key
                    statusMessage = key.isEmpty ? "Image API key removed" : "Image API key saved securely"
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func authorizeCodex() {
        guard !isAuthorizing else {
            return
        }
        isAuthorizing = true
        deviceCode = nil
        isCodeCopied = false
        statusMessage = "Starting Codex authorization…"
        authorizationTask = Task { @MainActor in
            defer {
                authorizationBrowser.dismiss()
                authorizationTask = nil
                isAuthorizing = false
            }
            do {
                let code = try await MobileCodexOAuth.start()
                try Task.checkCancellation()
                deviceCode = code
                guard authorizationBrowser.present(url: code.verificationURL, onDismiss: {
                    authorizationTask?.cancel()
                }) else {
                    statusMessage = "Could not show the sign-in window. Try again."
                    deviceCode = nil
                    return
                }
                MobileEditorPlatform.copy(code.userCode)
                isCodeCopied = true
                statusMessage = "Code copied. Paste it in the sign-in window. Ada Studio will finish automatically."
                let interval = max(1, code.interval)
                for _ in 0..<max(1, code.expiresIn / interval) {
                    try await Task.sleep(for: .seconds(interval))
                    if try await MobileCodexOAuth.poll(code) {
                        switchProvider(to: .codex)
                        saveProvider()
                        reloadModels()
                        statusMessage = "Codex connected. Open the model picker to choose a model."
                        deviceCode = nil
                        isCodeCopied = false
                        return
                    }
                }
                statusMessage = "Codex authorization expired. Try again."
                deviceCode = nil
                isCodeCopied = false
            } catch {
                statusMessage = Task.isCancelled
                    ? "Codex authorization cancelled."
                    : "Could not complete Codex sign-in: \(error.localizedDescription)"
                deviceCode = nil
                isCodeCopied = false
            }
        }
    }

    private func disconnectCodex() {
        authorizationTask?.cancel()
        authorizationBrowser.dismiss()
        do {
            try MobileCodexCredentialStore.delete()
            switchProvider(to: .api)
            saveProvider()
            reloadModels()
            statusMessage = "Codex disconnected."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
#endif
