@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorImageProviderSettings: View {
    @Environment(\.theme) private var theme
    @State private var config = AdaProjectImageGeneration()
    @State private var errorMessage = ""
    @State private var isLoaded = false
    @State private var needsConfirmation = false
    let projectURL: URL
    let agentProvider: EditorImageProvider?
    let hasCodex: Bool
    let hasAPIKey: Bool
    var connectCodex: ((EditorImageProvider) -> Void)?
    var setAPIKey: (() -> Void)?
    var connectCodexTitle = "Connect Codex"
    var connectCodexHint = "Connect Codex to generate images."
    var imageKeyTitle: String?
    var hasFollowedCodex: Bool?
    var followedCodexHint: String?

    private var selection: EditorImageProvider { EditorImageProvider(setting: config.provider) ?? .openAI }
    private var effectiveProvider: EditorImageProvider? { selection == .followAgent ? agentProvider : selection }
    private var hasEffectiveCodex: Bool { selection == .followAgent ? hasFollowedCodex ?? hasCodex : hasCodex }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(L10n.text("Enable image generation"), isOn: Binding(get: { config.enabled }, set: { enabled in
                save { $0.enabled = enabled }
            }))
            .accessibilityIdentifier("AdaEditor.ImageGeneration.Enabled")

            Text(L10n.text("Provider"))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
            EditorEnumField(
                cases: EditorImageProvider.allCases.map(\.rawValue),
                selection: Binding(get: { selection.rawValue }, set: { provider in save { $0.provider = provider } }),
                accessibilityID: "AdaEditor.ImageGeneration.Provider",
                labels: Dictionary(uniqueKeysWithValues: EditorImageProvider.allCases.map { ($0.rawValue, $0.title) })
            )

            Text(L10n.tr(status))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
                .accessibilityIdentifier("AdaEditor.ImageGeneration.ProviderStatus")
            if needsConfirmation {
                setupButton("Confirm image provider") { save { _ in } }
            }
            if effectiveProvider == .codex, !hasEffectiveCodex, let connectCodex {
                setupButton(connectCodexTitle) { connectCodex(selection) }
            }
            if effectiveProvider == .openAI, let setAPIKey {
                setupButton(imageKeyTitle ?? (hasAPIKey ? "Change image API key" : "Set image API key"), action: setAPIKey)
            }
            if !errorMessage.isEmpty {
                Text(errorMessage).font(.system(size: 12)).foregroundColor(theme.editorColors.text)
            }
        }
        .disabled(!isLoaded)
        .onAppear {
            do {
                config = try ProjectSystem.loadProject(at: projectURL).ai.imageGeneration
                needsConfirmation = EditorImageProviderAuthorization.requiresConfirmation(config, projectURL: projectURL)
                isLoaded = true
                errorMessage = ""
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var status: String {
        switch effectiveProvider {
        case .codex:
            if hasEffectiveCodex {
                return "Uses your connected Codex account."
            }
            return selection == .followAgent ? followedCodexHint ?? connectCodexHint : connectCodexHint
        case .openAI:
            return hasAPIKey ? "Uses your OpenAI API key." : "Set an image API key or OPENAI_API_KEY."
        case .followAgent, nil:
            return "Uses the provider of the current agent turn. Choose a provider explicitly for other agents."
        }
    }

    private func setupButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10)
                .frame(minHeight: Self.buttonHeight)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
    }

    private static var buttonHeight: Float {
        #if os(iOS) || os(visionOS) || os(Android)
            44
        #else
            30
        #endif
    }

    private func save(_ update: (inout AdaProjectImageGeneration) -> Void) {
        do {
            var project = try ProjectSystem.loadProject(at: projectURL)
            var visibleSettings = config
            update(&visibleSettings)
            project.ai.imageGeneration.provider = visibleSettings.provider
            project.ai.imageGeneration.enabled = visibleSettings.enabled
            try ProjectSystem.saveProject(project, at: projectURL)
            EditorImageProviderAuthorization.record(project.ai.imageGeneration, projectURL: projectURL)
            config = project.ai.imageGeneration
            needsConfirmation = false
            errorMessage = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#if os(macOS) || os(Windows) || os(Linux)
    struct EditorDesktopImageProviderSettings: View {
        @State private var hasAPIKey = false
        @State private var copiedSignIn = false
        let projectURL: URL
        let agent: EditorAgentViewModel

        private var codexHome: URL? {
            EditorImageRouting.codexHome(for: agent.settings.configuration.target, projectURL: projectURL)
        }

        var body: some View {
            EditorImageProviderSettings(
                projectURL: projectURL,
                agentProvider: EditorAgentAuthoringMCPTools.desktopAgentProvider(agent),
                hasCodex: EditorCodexImageAccount.CLIAuth.load() != nil,
                hasAPIKey: hasAPIKey,
                connectCodex: { provider in
                    copiedSignIn = EditorPlatformFileActions.copyToClipboard(Self.signInCommand(codexHome: provider == .followAgent ? codexHome : nil))
                },
                setAPIKey: {
                    if let url = URL(string: "https://platform.openai.com/api-keys") {
                        _ = EditorPlatformFileActions.openInDefaultApplication(url)
                    }
                },
                connectCodexTitle: copiedSignIn ? "Codex sign-in command copied" : "Copy Codex sign-in command",
                connectCodexHint: "Sign in to the local Codex CLI to generate images.",
                imageKeyTitle: "Open OpenAI API keys",
                hasFollowedCodex: codexHome.map { EditorCodexImageAccount.CLIAuth.load(codexHome: $0) != nil },
                followedCodexHint: codexHome.map { _ in "Sign in with the Codex home configured for this agent." }
            )
            .onAppear {
                Task { @MainActor in
                    hasAPIKey = (try? await EditorOpenAIImageCredentialStore().apiKey()) != nil
                }
            }
        }

        private static func signInCommand(codexHome: URL?) -> String {
            guard let codexHome else {
                return "codex login"
            }
            #if os(Windows)
                return "$env:CODEX_HOME = '\(codexHome.path.replacingOccurrences(of: "'", with: "''"))'; codex login"
            #else
                return "CODEX_HOME='\(codexHome.path.replacingOccurrences(of: "'", with: "'\\''"))' codex login"
            #endif
        }
    }
#endif
