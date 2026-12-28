#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
import Foundation
import Protocols
#if canImport(UIKit)
import UIKit
#endif
#if canImport(SloppyRuntime)
import SloppyRuntime
#else
#error("Ada Studio Mobile requires the SloppyRuntimePortable package. Set SLOPPY_RUNTIME_LOCAL_PATH to its checkout.")
#endif

private enum MobileEditorDestination: Hashable {
    case workspace(UUID)
    case settings
    case activity
    case agentSettings
    case providers
    case agentSkills
    case agentSkill(String)
    case projectSettings(UUID)
    case sessions(UUID)
    case session(UUID, String)
}

private struct MobileEditorFilePresentation: Hashable {
    let project: MobileEditorProject
    let relativePath: String
}

private struct MobileConversationID: Equatable {
    let project: UUID
    let session: String
}

private struct MobilePendingPermission {
    let owner: MobileConversationID
    let request: EditorAgentPermissionRequest
}

private struct MobilePlayFeedback {
    let text: String
    let image: URL
}

private struct MobileEditorPlaySession {
    let projectID: UUID
    let runtime: EditorAdaScriptProjectRuntimeSession
    let capture: EditorProjectPreviewCapture
}

struct MobileEditorRootView: View {
    @Environment(\.theme) private var theme
    @Environment(\.navigationBarControlsAxis) private var navigationBarControlsAxis
    @State private var navigationPath: NavigationPath = NavigationPath()
    @State private var projects: [MobileEditorProject] = MobileAdaScriptProjectService.loadProjects()
    @State private var workspaceTab: MobileEditorWorkspaceTab = .build
    @State private var workspace = MobileEditorWorkspaceSession()
    @State private var unsavedWorkspaces: [UUID: MobileEditorWorkspaceSession] = [:]
    @State private var isSearchingProjects = false
    @State private var promptDraft = MobileEditorPromptDraft()
    @State private var pendingPromptAttachments: [URL] = []
    @State private var didPrepareImageQA = false
    @State private var didPrepareBackgroundQA = false
    @State private var didPrepareVoiceLayoutQA = false
    @State private var cloudAgent: EditorCloudAgentService?
    @State private var cloudPermission: MobilePendingPermission?
    @State private var cloudAdmitting = false
    @State private var sloppyRuntime = SloppyRuntimeHost()
    @State private var chatState = MobileEditorChatState()
    @State private var agentOperation: MobileEditorAgentOperation?
    private var chatEvents: [EditorAgentEvent] {
        get { chatState.events }
        nonmutating set { chatState.events = newValue }
    }
    private var activeChatProjectID: UUID? {
        get { chatState.activeProjectID }
        nonmutating set { chatState.activeProjectID = newValue }
    }
    private var agentStatus: String? {
        get { chatState.status }
        nonmutating set { chatState.status = newValue }
    }
    private var conversationID: MobileConversationID? {
        activeChatProjectID.map { MobileConversationID(project: $0, session: chatState.sessionID(for: $0)) }
    }

    private func isWorkspaceVisible(_ id: UUID) -> Bool {
        var path = NavigationPath()
        path.append(MobileEditorDestination.workspace(id))
        return navigationPath == path && presentedFile == nil && publicationProject == nil && presentedPlayProject == nil
    }

    private var isAgentRunning: Bool { chatState.runningProjectID != nil }
    private var runningProjectID: UUID? { chatState.runningProjectID }
    private var agentActivityState: EditorAgentActivityState { chatState.activity }
    private var agentActivityID: String? { chatState.activityID }
    @State private var playSession: MobileEditorPlaySession?
    @State private var playPreparation = MobileEditorPlayPreparation()
    @State private var presentedPlayProject: MobileEditorProject?
    @State private var providerModels = MobileEditorProviderModelStore()
    @State private var harness = MobileAgentHarnessStore()
    @State private var isModelPickerPresented = false
    @State private var presentedFile: MobileEditorFilePresentation?
    @State private var isPromptPresented = false
    @State private var isVoicePresented = false
    @State private var publicationProject: MobileEditorProject?

    private let logo = ProjectOpeningAssets.loadAdaEngineLogo()
    private let notificationProjectID: UUID?
    private let onClose: (() -> Void)?

    init(notificationProjectID: UUID? = nil, onClose: (() -> Void)? = nil) {
        self.notificationProjectID = notificationProjectID
        self.onClose = onClose
    }

    private var navigationControlsLayout: AnyLayout {
        navigationBarControlsAxis == .vertical
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    private var homeContent: some View {
        MobileEditorHomeTabs(
            studio: studioNavigation,
            showsTabBar: navigationPath.isEmpty,
            server: URL(string: EditorCloudAccount.shared.server)
        )
        .mobileEditorSafeAreaContent(.bottom)
        .background(Color.black.ignoresSafeArea())
        .overlay {
            if let pending = cloudPermission, pending.owner == conversationID, isWorkspaceVisible(pending.owner.project) {
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("Allow project change?")).font(MobileEditorFont.navigationFont(size: 20)).foregroundColor(
                            theme.editorColors.text
                        )
                        Text(pending.request.summary).font(MobileEditorFont.font(size: 13)).foregroundColor(theme.editorColors.muted).lineLimit(4)
                        VStack(spacing: 8) {
                            MobileEditorPrimaryButton(title: "Allow once") { resolveCloudPermission(pending, choice: "allow") }
                            MobileEditorPrimaryButton(title: "Decline") { resolveCloudPermission(pending, choice: "deny") }
                        }
                    }.padding(17)
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .accessibilityIdentifier("AdaEditor.Mobile.CloudPermission")
            }
        }
    }

    private var sessionContent: some View {
        homeContent.onAppear {
            #if os(Android)
            AndroidStudioHost.refreshInsets()
            AndroidRuntime.backRequested = {
                if isPromptPresented {
                    isPromptPresented = false
                } else if isVoicePresented {
                    isVoicePresented = false
                } else if isModelPickerPresented {
                    isModelPickerPresented = false
                } else if presentedFile != nil {
                    presentedFile = nil
                } else if presentedPlayProject != nil {
                    presentedPlayProject = nil
                } else if publicationProject != nil {
                    publicationProject = nil
                } else if !navigationPath.isEmpty {
                    navigationPath.removeLast()
                } else {
                    return false
                }
                return true
            }
            #endif
            installMobileNotifications()
            openPendingNotificationProject(notificationProjectID)
            #if DEBUG && targetEnvironment(simulator)
            if !didPrepareVoiceLayoutQA, CommandLine.arguments.contains("--mobile-voice-layout-qa"), let project = projects.first {
                didPrepareVoiceLayoutQA = true
                openProject(project, preferConversation: true)
                Task { @MainActor in
                    await Task.yield()
                    isVoicePresented = true
                }
            }
            if CommandLine.arguments.contains("--mobile-session-restart-qa") {
                do {
                    let project = try MobileEditorSessionRestartQA.prepare()
                    if !projects.contains(where: { $0.id == project.id }) {
                        projects.insert(project, at: 0)
                        try MobileAdaScriptProjectService.saveProjects(projects)
                    }
                } catch { agentStatus = error.localizedDescription }
            }
            prepareImagePasteQA()
            if !didPrepareBackgroundQA, CommandLine.arguments.contains("--mobile-background-agent-qa") {
                didPrepareBackgroundQA = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    MobileEditorBackgroundAgentQA.start()
                    navigationPath.append(MobileEditorDestination.activity)
                }
            }
            #endif
        }
        .onChange(of: notificationProjectID) { _, id in openPendingNotificationProject(id) }
        .onChange(of: navigationPath.isEmpty) { _, isHome in
            if isHome { playPreparation.cancel() }
        }
        .onChange(of: workspaceTab) { _, tab in
            if tab != .build { playPreparation.cancelPreview() }
        }
        .onDisappear { playPreparation.cancel() }
        .onChange(of: mobilePlanIdentity) { _, identity in
            if providerModels.selectedProvider == .chatGPTPlan, let id = activeChatProjectID {
                chatState.selectProvider(.chatGPTPlan, for: id, planIdentity: identity)
            }
        }
    }

    private var composerPresentations: some View {
        sessionContent.fullScreenCover(isPresented: $isPromptPresented, transition: .opacity) {
            MobileEditorPromptPanel(
                text: promptDraft.binding,
                attachmentURLs: pendingPromptAttachments,
                removeAttachment: { url in pendingPromptAttachments.removeAll { $0 == url } },
                pasteImages: pasteAgentImages,
                isAgentRunning: isAgentRunning,
                usesChatGPTPlan: providerModels.selectedProvider == .chatGPTPlan,
                pickFiles: pickAgentFiles,
                pickPhotos: pickAgentPhotos,
                submit: {
                    isPromptPresented = false
                    if let id = activeChatProjectID { submitPrompt(for: id) }
                },
                openVoice: {
                    isPromptPresented = false
                    Task { @MainActor in
                        await Task.yield()
                        isVoicePresented = true
                    }
                }
            )
            .mobileEditorSafeAreaContent()
        }
        .fullScreenCover(isPresented: $isVoicePresented, transition: .opacity) {
            MobileEditorVoicePanel(
                text: promptDraft.binding,
                events: chatEvents,
                isAgentRunning: isAgentRunning,
                agentStatus: agentStatus,
                agentActivity: agentActivityState,
                submit: {
                    guard let id = activeChatProjectID else {
                        return false
                    }
                    submitPrompt(for: id)
                    return isAgentRunning || cloudAdmitting
                },
                openKeyboard: {
                    isVoicePresented = false
                    Task { @MainActor in
                        await Task.yield()
                        isPromptPresented = true
                    }
                }
            )
            .mobileEditorSafeAreaContent()
        }
    }

    private var playPresentation: some View {
        composerPresentations.fullScreenCover(item: $presentedPlayProject) { project in
            MobileEditorPlayScreen(
                project: project,
                runtimeSession: playSession?.projectID == project.id ? playSession?.runtime : nil,
                capture: playSession?.projectID == project.id ? playSession?.capture : nil,
                message: agentStatus,
                isAgentRunning: isAgentRunning,
                submitFeedback: { image, markup, text in
                    try await submitGameFeedback(image: image, markup: markup, text: text, for: project.id)
                }
            )
        }
    }

    var body: some View {
        playPresentation.fullScreenCover(isPresented: $isModelPickerPresented) {
            MobileEditorModelPickerScreen(modelStore: providerModels)
                .mobileEditorSafeAreaContent()
        }
        .fullScreenCover(item: $publicationProject) { project in
            if let root = try? MobileAdaScriptProjectService.projectURL(for: project.id) {
                MobileEditorPublishScreen(projectURL: root, title: project.title, close: { publicationProject = nil })
                    .mobileEditorSafeAreaContent()
            }
        }
        .disabled(presentedFile != nil)
        .allowsHitTesting(presentedFile == nil)
        .overlay {
            if let request = presentedFile {
                MobileEditorFileCover(project: request.project, relativePath: request.relativePath, close: { presentedFile = nil })
                    .id(request)
                    .mobileEditorSafeAreaContent()
            }
        }
        .environment(\.theme, Theme.mobileStudio)
    }

    private var studioNavigation: some View {
        NavigationStack(path: $navigationPath) {
            MobileEditorProjectsScreen(
                projects: projects,
                projectDirectory: { try? MobileAdaScriptProjectService.projectURL(for: $0) },
                searching: $isSearchingProjects,
                create: createProject,
                open: { openProject($0) }
            )
                .navigationTitle(L10n.text("Ada Studio"))
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 24))
                .navigationTitlePosition(.leading)
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
                .navigationBarLeadingItems {
                    if let onClose {
                        Button(action: onClose) {
                            Text(L10n.text("Close"))
                                .font(.system(size: 14))
                                .foregroundColor(theme.editorColors.text)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(EditorFieldButtonStyle(theme: theme))
                        .disabled(isAgentRunning || cloudAdmitting)
                        .accessibilityIdentifier("AdaEditor.Mobile.CloseAgent")
                    } else if let logo {
                        logo
                            .resizable()
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                    }
                }
                .navigationBarTrailingItems {
                    navigationControlsLayout {
                        Button { isSearchingProjects.toggle() } label: {
                            Text(isSearchingProjects ? "\u{E5CD}" : "\u{E8B6}")
                                .font(AdaEditorMaterialSymbolFont.font(size: 23))
                                .foregroundColor(theme.editorColors.text)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(isSearchingProjects ? L10n.text("Close search") : L10n.text("Search projects"))
                        .accessibilityIdentifier("AdaEditor.Mobile.ProjectSearch.Toggle")
                        Button {
                            navigationPath.append(MobileEditorDestination.activity)
                        } label: {
                            Text("\u{E7F4}")
                                .foregroundColor(theme.editorColors.text)
                                .frame(width: 44, height: 44)
                                .font(AdaEditorMaterialSymbolFont.font(size: 24))
                        }
                        .accessibilityLabel(L10n.text("Activity"))
                        .accessibilityIdentifier("AdaEditor.Mobile.ActivityButton")
                        Button {
                            navigationPath.append(MobileEditorDestination.settings)
                        } label: {
                            Text("\u{E8B8}")
                                .foregroundColor(theme.editorColors.text)
                                .frame(width: 44, height: 44)
                                .environment(\.font, AdaEditorMaterialSymbolFont.font(size: 24))
                        }
                        .accessibilityLabel(L10n.text("Settings"))
                        .accessibilityIdentifier("AdaEditor.Mobile.Settings")
                    }
                }
                .navigate(for: MobileEditorDestination.self, destination: destination)
        }
    }

    @ViewBuilder
    private func destination(_ route: MobileEditorDestination) -> some View {
        switch route {
        case .workspace(let id):
            if let project = projects.first(where: { $0.id == id }) {
                MobileEditorWorkspaceView(
                    selection: $workspaceTab,
                    workspace: workspace,
                    promptDraft: promptDraft.binding,
                    isComposerPresented: isPromptPresented || isVoicePresented,
                    pendingAttachments: pendingPromptAttachments,
                    chatEvents: chatEvents,
                    sessionID: chatState.sessionID(for: id),
                    a2uiPresentation: mobileA2UIPresentation(for: project),
                    previousSession: chatState.previousSession,
                    resumePreviousSession: { Task { @MainActor in await resumePreviousSession(for: id) } },
                    agentStatus: chatState.interfaces.persistenceError ?? agentStatus,
                    agentActivityState: agentActivityState,
                    agentActivityID: agentActivityID,
                    preparePlay: { requestPlay(for: id) },
                    onOpenFile: { [owner = conversationID] relativePath in
                        guard owner?.project == id, conversationID == owner else {
                            return
                        }
                        if SceneDocumentFormat.isSceneFile(URL(fileURLWithPath: relativePath)) {
                            workspaceTab = workspace.openScene(relativePath: relativePath) ? .scene : .build
                        } else {
                            presentedFile = MobileEditorFilePresentation(project: project, relativePath: relativePath)
                        }
                    },
                    openPrompt: { isPromptPresented = true },
                    openVoice: { isVoicePresented = true },
                    embeddedRuntime: presentedPlayProject == nil && playSession?.projectID == id ? playSession?.runtime : nil,
                    prepareEmbeddedPlay: { requestPlay(for: id, presentsFullscreen: false) },
                    topAccessory: AnyView(creditsBadge),
                    inlineComposer: AnyView(inlineComposer(for: id))
                )
                .id(project.id)
                .navigationBarContentExtendsIntoSideControls()
                .navigationBarContentExtendsUnderNavigationBar()
                .navigationTitle(project.title)
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationTitlePosition(.center)
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
                .navigationBarTrailingItems {
                    workspaceControls(for: id)
                }
            } else {
                Text(L10n.text("Project unavailable"))
                    .navigationTitle(L10n.text("Project"))
                    .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
            }
        case .settings:
            MobileEditorSettingsScreen(agentStatus: agentStatus, configureAgent: configureAgent)
                .navigationTitle(L10n.text("Settings"))
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationTitlePosition(.center)
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
        case .activity:
            MobileEditorActivityScreen()
                .navigationTitle(L10n.text("Activity"))
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
        case .agentSettings:
            MobileEditorHarnessScreen(
                store: harness,
                isBusy: isAgentRunning,
                showProviders: { navigationPath.append(MobileEditorDestination.providers) },
                showSkills: { navigationPath.append(MobileEditorDestination.agentSkills) }
            )
            .navigationTitle(L10n.text("Agent"))
            .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
            .navigationTitlePosition(.center)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarColor(.black)
        case .providers:
            MobileEditorAgentSettingsScreen(
                modelStore: providerModels,
                projectURL: activeChatProjectID.flatMap { try? MobileAdaScriptProjectService.projectURL(for: $0) }
            ) {
                isModelPickerPresented = true
            }
            .navigationTitle(L10n.text("Providers"))
            .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
            .navigationTitlePosition(.center)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarColor(.black)
        case .agentSkills:
            MobileEditorSkillsScreen(store: harness, isBusy: isAgentRunning) {
                navigationPath.append(MobileEditorDestination.agentSkill($0))
            }
            .navigationTitle(L10n.text("Skills"))
            .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarColor(.black)
        case .agentSkill(let id):
            if let skill = (MobileAgentHarnessSkill.builtIns + harness.settings.installedSkills).first(where: { $0.id == id }) {
                MobileEditorSkillDetailScreen(skill: skill)
                    .navigationTitle(skill.name)
                    .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarColor(.black)
            }
        case .projectSettings(let id):
            if let project = projects.first(where: { $0.id == id }) {
                MobileEditorProjectSettingsScreen(
                    project: project,
                    isBusy: runningProjectID == id,
                    rename: { title in
                        guard runningProjectID != id else {
                            return
                        }
                        projects = try MobileAdaScriptProjectService.renameProject(id: id, to: title)
                    },
                    delete: {
                        guard runningProjectID != id else {
                            return
                        }
                        projects = try MobileAdaScriptProjectService.deleteProject(id: id)
                        chatEvents = []
                        activeChatProjectID = nil
                        unsavedWorkspaces[id] = nil
                        workspace = MobileEditorWorkspaceSession()
                        playSession?.capture.stop()
                        playSession = nil
                        navigationPath = NavigationPath()
                    },
                    showSessions: { navigationPath.append(MobileEditorDestination.sessions(id)) },
                    showPublication: { publicationProject = project }
                )
                .navigationTitle(L10n.text("Project settings"))
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
            }
        case .sessions(let id):
            if let directory = try? MobileAdaScriptProjectService.projectURL(for: id) {
                MobileEditorSessionsScreen(
                    workspaceURL: directory,
                    provider: providerModels.selectedProvider,
                    planIdentity: mobilePlanIdentity
                ) { sessionID in
                    navigationPath.append(MobileEditorDestination.session(id, sessionID))
                }
                .navigationTitle(L10n.text("Previous sessions"))
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
            }
        case let .session(id, sessionID):
            if let directory = try? MobileAdaScriptProjectService.projectURL(for: id) {
                MobileEditorSessionDetailScreen(workspaceURL: directory, sessionID: sessionID, planIdentity: mobilePlanIdentity)
                    .navigationTitle(L10n.text("Conversation"))
                    .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarColor(.black)
            }
        }
    }

    private func workspaceControls(for id: UUID) -> some View {
        navigationControlsLayout {
            if navigationBarControlsAxis == .vertical {
                creditsBadge
            }
            if runningProjectID == id, !isVoicePresented {
                Button {
                    agentOperation?.cancel()
                } label: {
                    Text("\u{E047}")
                        .foregroundColor(theme.editorColors.text)
                        .frame(width: 44, height: 44)
                        .font(AdaEditorMaterialSymbolFont.font(size: 24))
                }
                .accessibilityLabel(L10n.text("Stop"))
                .accessibilityIdentifier("AdaEditor.Mobile.StopAgent")
            }
            if !isPromptPresented, !isVoicePresented {
                Button {
                    navigationPath.append(MobileEditorDestination.projectSettings(id))
                } label: {
                    Text("\u{E5D4}")
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .environment(\.font, AdaEditorMaterialSymbolFont.font(size: 25))
                }
                .accessibilityLabel(L10n.text("Project settings"))
                .accessibilityIdentifier("AdaEditor.Mobile.WorkspaceSettings")
            }
            if !isPromptPresented, !isVoicePresented {
                MobileEditorLocalDestination(compact: true)
            }
            if navigationBarControlsAxis == .vertical, !isPromptPresented, !isVoicePresented {
                Button {
                    requestPlay(for: id)
                } label: {
                    Text("\u{E037}")
                        .foregroundColor(theme.editorColors.text)
                        .font(AdaEditorMaterialSymbolFont.font(size: 24))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(L10n.text("Play"))
                .accessibilityIdentifier("AdaEditor.Mobile.WorkspacePlay")
            }
        }
    }

    private func inlineComposer(for id: UUID) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if providerModels.selectedProvider == .chatGPTPlan {
                MobileChatGPTPlanUsage()
            }
            MobileEditorInlineComposer(
                text: promptDraft.binding,
                attachmentURLs: pendingPromptAttachments,
                isWorking: isAgentRunning,
                removeAttachment: { url in pendingPromptAttachments.removeAll { $0 == url } },
                pasteImages: pasteAgentImages,
                addAttachment: {
                    MobileEditorPlatform.pickAttachmentSource(pickFiles: pickAgentFiles, pickPhotos: pickAgentPhotos)
                },
                submit: { submitPrompt(for: id) },
                voice: { isVoicePresented = true }
            )
        }
    }

    private var creditsBadge: some View {
        EditorAICreditsBadge(
            compact: true,
            onOpen: {
                navigationPath.append(MobileEditorDestination.settings)
            }
        )
    }

    private func createProject() {
        let project = MobileEditorProject(
            id: UUID(),
            title: L10n.text("New Game \(projects.count + 1)"),
            prompt: nil
        )
        do {
            _ = try MobileAdaScriptProjectService.prepare(project)
            projects.insert(project, at: 0)
            try MobileAdaScriptProjectService.saveProjects(projects)
        } catch {
            agentStatus = error.localizedDescription
            return
        }
        openProject(project)
    }

    private func openProject(_ project: MobileEditorProject, preferConversation: Bool = false) {
        playPreparation.cancel()
        let continuing = activeChatProjectID == project.id
        if let previous = activeChatProjectID, !continuing, !workspace.saveIfNeeded() {
            unsavedWorkspaces[previous] = workspace
        }
        let session: MobileEditorWorkspaceSession
        if continuing && (preferConversation || !workspace.saveIfNeeded()) {
            session = workspace
            session.refreshAfterAgentEdit()
        } else if let unsaved = unsavedWorkspaces.removeValue(forKey: project.id) {
            session = unsaved
        } else {
            session = MobileEditorWorkspaceSession()
            do {
                session.openProject(at: try MobileAdaScriptProjectService.projectURL(for: project.id))
            } catch {
                agentStatus = error.localizedDescription
            }
        }
        let hasScene = session.workbench?.activeSceneDocument != nil
        session.showsGame = false
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            var updated = projects
            updated[index].lastOpenedAt = Date()
            do {
                try MobileAdaScriptProjectService.saveProjects(updated)
                projects = updated
            } catch {
                agentStatus = error.localizedDescription
            }
        }
        withAnimation(.easeInOut(duration: 0.28)) {
            workspace = session
            workspaceTab = hasScene && !preferConversation ? .scene : .build
            if !continuing {
                promptDraft = MobileEditorPromptDraft()
                pendingPromptAttachments = []
            }
            chatState.open(project.id)
            if providerModels.selectedProvider == .chatGPTPlan {
                chatState.selectProvider(.chatGPTPlan, for: project.id, planIdentity: mobilePlanIdentity)
            }
            playSession?.capture.stop()
            playSession = nil
            prepareMobileA2UI(for: project.id)
            navigationPath.append(MobileEditorDestination.workspace(project.id))
        }
        Task { @MainActor in await findPreviousSession(for: project.id) }
    }

    private func requestPlay(for id: UUID, presentsFullscreen: Bool = true) {
        Task { @MainActor in
            await preparePlay(for: id, presentsFullscreen: presentsFullscreen)
        }
    }

    @discardableResult
    private func preparePlay(for id: UUID, presentsFullscreen: Bool = true) async -> Bool {
        let session = workspace
        func isCurrent() -> Bool {
            !Task.isCancelled && activeChatProjectID == id && workspace === session && isWorkspaceVisible(id)
                && (presentsFullscreen || workspaceTab == .build) && MobileEditorPlatform.isForeground
        }
        guard isCurrent() else {
            return false
        }
        playPreparation.cancel()
        if !presentsFullscreen, workspace.showsGame, playSession?.projectID == id {
            return true
        }
        guard let project = projects.first(where: { $0.id == id }) else {
            return false
        }
        guard workspace.saveIfNeeded() else {
            workspace.showsGame = false
            workspaceTab = .scene
            return false
        }
        let preparedScene = workspace.workbench?.activeSceneDocument
        do {
            let directory = try MobileAdaScriptProjectService.projectURL(for: project.id)
            let artifact = try await playPreparation.run(preview: !presentsFullscreen) {
                try await MobileAdaScriptProjectService.build(at: directory)
            }
            guard isCurrent(), workspace.matchesPlaySource(preparedScene) else {
                return false
            }
            let capture = EditorProjectPreviewCapture(projectURL: directory)
            let runtime = try EditorAdaScriptProjectRuntimeSession(artifact: artifact, previewCapture: capture, mobileControls: true)
            playSession?.capture.stop()
            withTransaction(Transaction()) {
                playSession = MobileEditorPlaySession(projectID: id, runtime: runtime, capture: capture)
                workspace.showsGame = !presentsFullscreen
                if presentsFullscreen {
                    presentedPlayProject = project
                }
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard isCurrent(), workspace.matchesPlaySource(preparedScene) else {
                return false
            }
            withTransaction(Transaction()) {
                playSession?.capture.stop()
                playSession = nil
                workspace.showsGame = false
                workspaceTab = .build
                agentStatus = error.localizedDescription
            }
            return false
        }
    }

    private func submitGameFeedback(image: Image, markup: EditorGameScreenshotMarkup, text: String, for id: UUID) async throws {
        guard let owner = conversationID, owner.project == id, !isAgentRunning, !cloudAdmitting else {
            throw EditorAgentServiceError.sessionUnavailable
        }
        let data = try await markup.pngData(for: image)
        guard conversationID == owner, presentedPlayProject?.id == id, !isAgentRunning, !cloudAdmitting else {
            throw EditorAgentServiceError.sessionUnavailable
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("game-feedback-\(UUID().uuidString).png")
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        // The screenshot is a separate submission. Keep unsent text and picked files in the composer.
        submitPrompt(for: id, feedback: MobilePlayFeedback(text: text, image: url))
        guard runningProjectID == id else {
            throw EditorAgentServiceError.providerFailure(agentStatus ?? L10n.text("Unable to send feedback"))
        }
        workspaceTab = .build
        presentedPlayProject = nil
    }

    private func resolveCloudPermission(_ pending: MobilePendingPermission, choice: String) {
        guard pending.owner == conversationID, cloudPermission?.request.id == pending.request.id,
              cloudPermission?.owner == pending.owner, let service = cloudAgent else {
            return
        }
        chatState.resolvePermission(pending.request.id, choice: choice, for: pending.owner.project, sessionID: pending.owner.session)
        cloudPermission = nil
        Task { await service.resolvePermission(requestID: pending.request.id, optionID: choice) }
    }

    private func submitPrompt(
        for id: UUID,
        a2uiSubmission: EditorAgentA2UISubmission? = nil,
        cloudAdmitted: EditorCloudAIConnection? = nil,
        feedback: MobilePlayFeedback? = nil
    ) {
        var started = false
        var deferredAdmission = false
        defer {
            if !started, !deferredAdmission, let a2uiSubmission {
                chatState.interfaces.controller.sessions[a2uiSubmission.sessionID]?.rejectSubmission(
                    agentStatus ?? "The agent could not start. Check its connection settings.",
                    surfaceID: a2uiSubmission.surfaceID
                )
            }
        }
        let value = feedback?.text ?? a2uiSubmission?.summary ?? promptDraft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = feedback.map { [$0.image] } ?? (a2uiSubmission == nil ? pendingPromptAttachments : [])
        guard activeChatProjectID == id, !value.isEmpty || !attachments.isEmpty, !isAgentRunning,
            let index = projects.firstIndex(where: { $0.id == id })
        else {
            return
        }
        let credentials =
            MobileSloppyCredentialStore.load() ?? MobileSloppyCredentials(model: MobileEditorProviderModelStore.cloudModel.id, provider: .ada)
        let codexCredentials = MobileCodexCredentialStore.load()
        let usesPlan = credentials.provider == .chatGPTPlan
        let usesCloud = credentials.provider?.usesCloudTransport == true
        let usesCodex = credentials.provider.map { $0 == .codex } ?? (codexCredentials != nil)
        guard usesCloud || (usesCodex ? codexCredentials != nil : !credentials.apiKey.isEmpty),
            !credentials.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            agentStatus = nil
            configureAgent()
            return
        }
        if usesCloud, attachments.contains(where: { EditorImageAttachment.extensions.contains($0.pathExtension.lowercased()) }) {
            agentStatus = usesPlan
                ? L10n.text("Image attachments are unavailable for this ChatGPT plan model.")
                : L10n.text("Coder Next supports text. Choose a vision model to send images.")
            return
        }
        if usesCloud, cloudAdmitted == nil {
            guard !cloudAdmitting else {
                return
            }
            cloudAdmitting = true
            deferredAdmission = true
            admitCloudPrompt(for: id, credentials: credentials, usesPlan: usesPlan, a2uiSubmission: a2uiSubmission)
            return
        }
        let workspaceURL: URL
        do {
            workspaceURL = try MobileAdaScriptProjectService.projectURL(for: projects[index].id)
        } catch {
            agentStatus = error.localizedDescription
            return
        }
        let planIdentity = usesPlan ? mobilePlanIdentity : nil
        guard !usesPlan || planIdentity != nil else {
            return
        }
        let attachmentPaths = attachments.map { "Assets/AgentAttachments/\(UUID().uuidString)-\($0.lastPathComponent)" }
        let imageInputs: [SloppyImageInput]
        do {
            imageInputs = try zip(attachments, attachmentPaths).compactMap { url, path in
                guard EditorImageAttachment.extensions.contains(url.pathExtension.lowercased()) else {
                    return nil
                }
                return SloppyImageInput(data: try EditorImageAttachment.pngData(at: url), relativePath: path)
            }
            try SloppyRuntimeHost.validateImages(imageInputs)
        } catch {
            agentStatus = error.localizedDescription
            return
        }
        let outgoingPrompt: String
        if attachmentPaths.isEmpty {
            outgoingPrompt = value
        } else {
            outgoingPrompt = value + "\n\nAttached files in the project:\n" + attachmentPaths.map { "- \($0)" }.joined(separator: "\n")
        }
        let previousSessionID = chatState.sessionID(for: id)
        chatState.selectProvider(credentials.provider ?? (usesCodex ? .codex : .api), for: id, planIdentity: planIdentity)
        if let a2uiSubmission, usesPlan, previousSessionID != chatState.sessionID(for: id) {
            chatState.interfaces.controller.sessions[previousSessionID]?.rejectSubmission(
                "Reconnect the original agent and project before submitting.",
                surfaceID: a2uiSubmission.surfaceID
            )
            return
        }
        var updated = projects
        updated[index].prompt = value
        do {
            try MobileEditorWorkspaceSession.stageAttachments(attachments, paths: attachmentPaths, in: workspaceURL) {
                try MobileAdaScriptProjectService.saveProjects(updated)
            }
            projects = updated
        } catch {
            agentStatus = error.localizedDescription
            return
        }
        if a2uiSubmission == nil, feedback == nil {
            promptDraft.text = ""
            pendingPromptAttachments = []
        }
        chatEvents.append(
            EditorAgentEvent(
                kind: .message,
                message: EditorAgentMessage(
                    role: .user,
                    segments: [EditorAgentMessageSegment(kind: .text, text: outgoingPrompt)]
                )
            )
        )
        prepareMobileA2UI(for: id)
        let turnIdentity = usesPlan ? planIdentity : mobileAgentIdentity
        chatState.begin(id, agentIdentity: turnIdentity)
        let sessionID = chatState.sessionID(for: id)
        let owner = MobileConversationID(project: id, session: sessionID)
        let runSettings = harness.settings
        let streamID = "stream-\(UUID().uuidString)"
        let operation = MobileEditorAgentOperation(projectID: id)
        agentOperation = operation
        started = true
        operation.start(
            projectName: projects[index].title,
            requestBackground: { activityID, coordinator in
                #if os(iOS)
                if #available(iOS 26.0, *) {
                    EditorContinuedProcessing.shared.request(
                        for: activityID,
                        coordinator: coordinator,
                        onUnavailable: operation.backgroundUnavailable
                    )
                } else {
                    coordinator.update(
                        activityID,
                        detail: "Connecting to the model…",
                        backgroundStatus: "Background agent execution requires iOS/iPadOS 26."
                    )
                    operation.backgroundUnavailable("Background agent execution requires iOS/iPadOS 26. Keep the app open for this request.")
                }
                #else
                coordinator.update(
                    activityID,
                    detail: "Connecting to the model…",
                    backgroundStatus: "Keep Ada Studio open while the agent works."
                )
                #endif
            },
            work: {
                let toolService = EditorMobileAgentToolService(
                    projectURL: workspaceURL,
                    liveDiagnostics: { playSession?.projectID == id ? (playSession?.runtime.view.diagnostics ?? []) : [] },
                    startPlay: {
                        guard conversationID == owner, isWorkspaceVisible(id), MobileEditorPlatform.isForeground else {
                            throw NSError(
                                domain: "AdaEditor.MobilePlay",
                                code: 2,
                                userInfo: [
                                    NSLocalizedDescriptionKey:
                                        "Play rendering requires the foreground. Use editor.runtime tools in the background, then capture Play after reopening the app."
                                ]
                            )
                        }
                        guard await preparePlay(for: id) else {
                            try Task.checkCancellation()
                            throw NSError(
                                domain: "AdaEditor.MobilePlay",
                                code: 1,
                                userInfo: [NSLocalizedDescriptionKey: workspace.problem ?? agentStatus ?? "Play could not start."]
                            )
                        }
                    },
                    imageCredentials: MobileEditorImageCredentials(),
                    imageRouting: .mobile(
                        activeProvider: usesCodex
                            ? .codex : !usesCloud && URL(string: credentials.apiURL)?.host == "api.openai.com" ? .openAI : nil,
                        preferredCodexModel: usesCodex ? credentials.model : nil
                    ),
                    imageAnalyzer: { urls, question in
                        let images = try urls.map { SloppyImageInput(data: try EditorImageAttachment.pngData(at: $0)) }
                        return try await sloppyRuntime.analyzeImages(images, question: question)
                    },
                    capturePlay: {
                        try Task.checkCancellation()
                        guard conversationID == owner, !navigationPath.isEmpty, MobileEditorPlatform.isForeground else {
                            throw NSError(
                                domain: "AdaEditor.MobilePlay",
                                code: 2,
                                userInfo: [
                                    NSLocalizedDescriptionKey:
                                        "Play capture requires the foreground. Use editor.runtime tools while the app is in the background."
                                ]
                            )
                        }
                        guard playSession?.projectID == id, let capture = playSession?.capture else {
                            throw CocoaError(.featureUnsupported)
                        }
                        let image = try await capture.nextFrame()
                        return try EditorImageAttachment.encodePNG(image)
                    },
                    harnessSettings: runSettings
                )
                defer { toolService.finish() }
                if usesCloud {
                    let service = EditorCloudAgentService(
                        host: .mobile,
                        connectionFactory: {
                            guard let cloudAdmitted else { throw EditorAIError.sessionChanged }
                            return cloudAdmitted
                        },
                        toolsFactory: { url in
                            try await MainActor.run { try EditorCloudToolHost(projectURL: url, mobile: toolService).tools() }
                        }
                    )
                    cloudAgent = service
                    let project = try ProjectSystem.loadProject(at: workspaceURL)
                    let request = EditorAgentRunRequest(
                        project: project,
                        projectURL: workspaceURL,
                        session: .init(id: sessionID, events: chatState.events(for: id)),
                        mode: .build,
                        prompt: MobileEditorAgentContext.prompt(
                            runSettings.prompt(outgoingPrompt),
                            visiblePrompt: outgoingPrompt,
                            a2uiAction: a2uiSubmission?.event
                        ),
                        attachments: [],
                        sceneContext: nil,
                        codeSelection: nil,
                        skills: [],
                        a2uiEnabled: true
                    )
                    _ = try await service.send(
                        request,
                        onEvent: { event in
                            await MainActor.run {
                                chatState.record(event, for: id)
                                if let permission = event.permission {
                                    cloudPermission = MobilePendingPermission(owner: owner, request: permission)
                                    if conversationID == owner {
                                        isVoicePresented = false
                                        isPromptPresented = false
                                    }
                                }
                                if event.kind == .toolCall { operation.completedStep() }
                            }
                        },
                        onProjectFileChanged: { path in
                            await MainActor.run {
                                chatState.recordWrite(path: path, for: id, sessionID: sessionID)
                            }
                        }
                    )
                    try Task.checkCancellation()
                    let validation = await toolService.validatePrototype()
                    return .init(succeeded: validation.ok, detail: validation.ok ? "Done" : validation.payload)
                }
                sloppyRuntime = SloppyRuntimeHost(additionalTools: try MobileEditorAgentToolBridge.definitions())
                if usesCodex, let codexCredentials {
                    try await sloppyRuntime.configureCodex(
                        tokenProvider: { MobileCodexCredentialStore.load()?.accessToken ?? "" },
                        accountID: codexCredentials.accountID,
                        model: credentials.model,
                        refreshIfNeeded: { try await MobileCodexOAuth.refresh(force: false) },
                        refreshAfterInvalidToken: { try await MobileCodexOAuth.refresh(force: true) }
                    )
                } else {
                    try await sloppyRuntime.configureOpenAI(apiKey: credentials.apiKey, model: credentials.model, apiURL: credentials.apiURL)
                }
                operation.completedStep()
                var turnPrompt = MobileEditorAgentContext.prompt(
                    runSettings.prompt(outgoingPrompt),
                    visiblePrompt: outgoingPrompt,
                    a2uiAction: a2uiSubmission?.event
                )
                for attempt in 0...runSettings.repairAttempts {
                    try Task.checkCancellation()
                    let responseStreamID = attempt == 0 ? streamID : "repair-\(UUID().uuidString)"
                    _ = try await sloppyRuntime.send(
                        prompt: turnPrompt,
                        sessionID: sessionID,
                        workspaceURL: workspaceURL,
                        build: {
                            await MobileAdaScriptProjectService.buildForAgent(using: toolService)
                        },
                        onText: { text in
                            await MainActor.run {
                                guard !Task.isCancelled, !text.isEmpty else {
                                    return
                                }
                                operation.update("Writing the response…")
                                let event = EditorAgentEvent(
                                    id: responseStreamID,
                                    kind: .message,
                                    message: EditorAgentMessage(
                                        role: .assistant,
                                        segments: [EditorAgentMessageSegment(kind: .text, text: text)]
                                    )
                                )
                                chatState.record(event, for: id)
                            }
                        },
                        onActivity: { activity in
                            await MainActor.run {
                                guard !Task.isCancelled else {
                                    return
                                }
                                MobileSloppyChatAdapter.record(activity, for: id, in: chatState)
                                switch activity {
                                case .thinking: operation.update("Thinking…")
                                case .toolStarted(let tool): operation.update("Using \(tool)…")
                                case let .toolFinished(tool, succeeded):
                                    if !succeeded { operation.failedTool(tool) }
                                    operation.completedStep()
                                    operation.update("Agent is working…")
                                }
                            }
                        },
                        additionalToolHandler: { request in
                            guard !Task.isCancelled else {
                                return ToolInvocationResult(
                                    tool: request.tool,
                                    ok: false,
                                    error: ToolErrorPayload(code: "cancelled", message: "Agent stopped.", retryable: false)
                                )
                            }
                            let result = await MobileEditorAgentToolBridge.invoke(request, service: toolService)
                            if !result.ok, let error = result.error {
                                await MainActor.run { operation.reportError(error.message, tool: request.tool) }
                            }
                            return result
                        },
                        maxToolRounds: runSettings.maxToolRounds,
                        images: attempt == 0 ? imageInputs : [],
                        persistedSessionID: sessionID
                    )
                    try Task.checkCancellation()
                    operation.completedStep()
                    operation.update("Checking AdaScript and project scenes…")
                    chatState.setStatus("Checking AdaScript and project scenes…", for: id)
                    let validation = await toolService.validatePrototype()
                    try Task.checkCancellation()
                    operation.completedStep()
                    if validation.ok {
                        let hasChatUI = chatState.interfaces.controller.sessions[sessionID]?.didPresentUIInCurrentRun == true
                        if conversationID == owner, runSettings.opensPreview, !hasChatUI, MobileEditorPlatform.isForeground { await preparePlay(for: id) }
                        return .init(succeeded: true, detail: "AdaScript, scenes and simulation validated")
                    }
                    operation.reportError(validation.payload)
                    if attempt == runSettings.repairAttempts {
                        return .init(succeeded: false, detail: validation.payload)
                    }
                    operation.update("Repairing build errors…")
                    chatState.setStatus("Repairing build errors…", for: id)
                    let repairPrompt = """
                        [Automatic validation feedback]
                        The final project validation failed. Fix the errors with the available editor tools, then rebuild.
                        Do not repeat the previous completion claim. Read editor.output.read, diagnostics and the relevant documentation.
                        \(validation.payload)
                        """
                    turnPrompt = MobileEditorAgentContext.prompt(runSettings.prompt(repairPrompt), visiblePrompt: "")
                }
                return .init(succeeded: false, detail: "The agent could not validate the project.")
            },
            finished: { state, detail in
                chatState.finish(
                    id,
                    succeeded: state == .completed,
                    status: detail,
                    cancelled: state == .cancelled || state == .interrupted,
                    submission: a2uiSubmission
                )
                if activeChatProjectID == id, chatState.sessionID(for: id) == sessionID {
                    workspace.refreshAfterAgentEdit()
                }
                if usesCloud {
                    await finishCloudTurn(owner: owner, workspaceURL: workspaceURL, prompt: value, identity: turnIdentity)
                } else {
                    await loadChat(for: id, sessionID: sessionID)
                }
                if state != .completed, chatState.sessionID(for: id) == sessionID {
                    chatState.record(EditorAgentEvent(kind: .runStatus, title: detail, isSuccessful: false), for: id)
                }
                if usesPlan, mobilePlanIdentity != planIdentity {
                    chatState.selectProvider(.chatGPTPlan, for: id, planIdentity: mobilePlanIdentity)
                }
            }
        )
    }

    private func finishCloudTurn(owner: MobileConversationID, workspaceURL: URL, prompt: String, identity: String?) async {
        if let pending = cloudPermission, pending.owner == owner {
            chatState.resolvePermission(pending.request.id, choice: nil, for: owner.project, sessionID: owner.session)
            cloudPermission = nil
        }
        cloudAgent = nil
        guard chatState.sessionID(for: owner.project) == owner.session else {
            return
        }
        do {
            var session = EditorAgentSession(id: owner.session, title: String(prompt.prefix(80)), events: chatState.events(for: owner.project))
            session.agentTargetIdentity = identity
            try await EditorAgentSessionStore(projectURL: workspaceURL).saveSession(session, makeActive: true)
        } catch {
            if chatState.sessionID(for: owner.project) == owner.session {
                chatState.setStatus(error.localizedDescription, for: owner.project)
            }
        }
    }

    private func admitCloudPrompt(
        for id: UUID,
        credentials: MobileSloppyCredentials,
        usesPlan: Bool,
        a2uiSubmission: EditorAgentA2UISubmission?
    ) {
        let draft = promptDraft.text
        let attachments = pendingPromptAttachments
        let owner = conversationID
        let cloudOwner = EditorCloudAccount.shared.accountID
        let cloudServer = EditorCloudAccount.shared.server
        Task { @MainActor in
            var continued = false
            defer {
                cloudAdmitting = false
                if !continued, let a2uiSubmission {
                    chatState.interfaces.controller.sessions[a2uiSubmission.sessionID]?.rejectSubmission(
                        "The agent could not start. Check its connection settings.",
                        surfaceID: a2uiSubmission.surfaceID
                    )
                }
            }
            do {
                let account = EditorCloudAccount.shared
                let transport =
                    if usesPlan {
                        try await account.chatGPTPlanGenerator(model: credentials.model)
                    } else {
                        try await account.hostedAIGenerator()
                    }
                let selection =
                    MobileSloppyCredentialStore.load()
                    ?? MobileSloppyCredentials(
                        model: MobileEditorProviderModelStore.cloudModel.id,
                        provider: .ada
                    )
                guard EditorCloudAccount.shared.accountID == cloudOwner, EditorCloudAccount.shared.server == cloudServer,
                    conversationID == owner, activeChatProjectID == id, !isAgentRunning,
                    a2uiSubmission != nil || (promptDraft.text == draft && pendingPromptAttachments == attachments),
                    selection.provider == credentials.provider, selection.model == credentials.model
                else {
                    return
                }
                continued = true
                submitPrompt(for: id, a2uiSubmission: a2uiSubmission, cloudAdmitted: transport)
            } catch {
                guard conversationID == owner, providerModels.selectedProvider == credentials.provider,
                    EditorCloudAccount.shared.accountID == cloudOwner, EditorCloudAccount.shared.server == cloudServer
                else {
                    return
                }
                agentStatus = L10n.tr(error.localizedDescription)
                providerModels.reportCloudError(error.localizedDescription)
                isVoicePresented = false
                navigationPath.append(MobileEditorDestination.providers)
            }
        }
    }

    private var mobilePlanIdentity: String? {
        let account = EditorCloudAccount.shared
        guard let owner = account.accountID else {
            return nil
        }
        return "chatgpt-plan:" + account.server + ":" + owner
    }

    private var mobileAgentIdentity: String? {
        let credentials =
            MobileSloppyCredentialStore.load() ?? MobileSloppyCredentials(model: MobileEditorProviderModelStore.cloudModel.id, provider: .ada)
        if credentials.provider?.usesCloudTransport == true {
            if credentials.provider == .chatGPTPlan {
                return mobilePlanIdentity
            }
            return "ada-cloud:" + EditorCloudAccount.shared.server + ":" + (EditorCloudAccount.shared.accountID ?? "signedout")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(credentials), let value = String(bytes: data, encoding: .utf8) else {
            return nil
        }
        let account = MobileCodexCredentialStore.load()?.accountID ?? ""
        return EditorAgentSceneToolService.revision(for: value + account)
    }

    private func prepareMobileA2UI(for id: UUID) {
        do {
            let root = try MobileAdaScriptProjectService.projectURL(for: id)
            let ui = chatState.interfaces.prepare(
                sessionID: chatState.sessionID(for: id),
                projectURL: root,
                events: chatState.events(for: id),
                identity: mobileAgentIdentity
            )
            ui.onSubmission = { [weak ui] submission in
                guard let ui else {
                    return
                }
                guard activeChatProjectID == id, !isAgentRunning, submission.sessionID == chatState.sessionID(for: id),
                    submission.agentIdentity == mobileAgentIdentity
                else {
                    ui.rejectSubmission("Reconnect the original agent and project before submitting.", surfaceID: submission.surfaceID)
                    return
                }
                if chatState.interfaces.performLocal(submission) {
                    workspace.refreshAfterAgentEdit()
                } else {
                    submitPrompt(for: id, a2uiSubmission: submission)
                }
            }
        } catch { agentStatus = error.localizedDescription }
    }

    private func mobileA2UIPresentation(for project: MobileEditorProject) -> EditorAgentA2UIPresentation? {
        let id = chatState.sessionID(for: project.id)
        guard let ui = chatState.interfaces.controller.sessions[id] else {
            return nil
        }
        return .init(
            session: ui,
            isEnabled: !isAgentRunning,
            agentIdentity: mobileAgentIdentity,
            onOpenPreview: { surfaceID in
                guard activeChatProjectID == project.id, chatState.sessionID(for: project.id) == id else {
                    return
                }
                do {
                    let path = try chatState.interfaces.export(surfaceID: surfaceID, sessionID: id)
                    presentedFile = MobileEditorFilePresentation(project: project, relativePath: path)
                } catch { ui.setError(error.localizedDescription, surfaceID: surfaceID) }
            },
            onUndo: { surfaceID in
                guard activeChatProjectID == project.id, chatState.sessionID(for: project.id) == id,
                      !isAgentRunning, ui.records[surfaceID]?.agentIdentity == mobileAgentIdentity else {
                    return
                }
                chatState.interfaces.undo(surfaceID: surfaceID, sessionID: id)
                workspace.refreshAfterAgentEdit()
            }
        )
    }

    private func installMobileNotifications() {
        let center = EditorNotificationCenter.shared
        #if os(iOS)
        EditorSystemNotifications.shared.install(on: center)
        #endif
        if onClose == nil {
            center.onAction = { action in
                guard let projectID = action.projectID.flatMap(UUID.init(uuidString:)),
                    let project = projects.first(where: { $0.id == projectID })
                else {
                    EditorNotificationRouter.shared.receive(action)
                    return
                }
                openNotificationProject(project)
            }
        }
        Task { await center.start() }
    }

    private func openPendingNotificationProject(_ id: UUID?) {
        #if os(iOS)
        guard let id, let project = MobileEditorPresentation.shared.takeProject(id: id) else {
            return
        }
        if !projects.contains(where: { $0.id == id }) {
            projects.insert(project, at: 0)
        }
        openNotificationProject(project)
        #endif
    }

    private func openNotificationProject(_ project: MobileEditorProject) {
        presentedFile = nil
        presentedPlayProject = nil
        isPromptPresented = false
        isVoicePresented = false
        navigationPath = NavigationPath()
        openProject(project, preferConversation: true)
    }

    private func findPreviousSession(for id: UUID) async {
        guard chatState.needsPreviousSession(for: id) else {
            return
        }
        let sessionID = chatState.sessionID(for: id)
        do {
            let directory = try MobileAdaScriptProjectService.projectURL(for: id)
            let planIdentity = mobilePlanIdentity
            let previous = try await MobileEditorSessionStore(workspaceURL: directory, planIdentity: planIdentity).list()
                .first { $0.id != sessionID && $0.messageCount > 0 && providerModels.selectedProvider.ownsSession($0.id) }
            guard mobilePlanIdentity == planIdentity else {
                return
            }
            chatState.setPreviousSession(previous.map { .init(id: $0.id, title: $0.title) }, for: id, sessionID: sessionID)
        } catch {
            if activeChatProjectID == id { agentStatus = error.localizedDescription }
        }
    }

    private func resumePreviousSession(for id: UUID) async {
        guard runningProjectID != id, activeChatProjectID == id,
            let previous = chatState.previousSession
        else {
            return
        }
        let sessionID = chatState.sessionID(for: id)
        do {
            let directory = try MobileAdaScriptProjectService.projectURL(for: id)
            let planIdentity = mobilePlanIdentity
            let events = try await MobileEditorSessionStore(workspaceURL: directory, planIdentity: planIdentity).events(id: previous.id)
            guard activeChatProjectID == id, mobilePlanIdentity == planIdentity,
                chatState.resumePreviousSession(for: id, expectedSessionID: sessionID, events: events, planIdentity: planIdentity)
            else {
                return
            }
            prepareMobileA2UI(for: id)
            promptDraft.text = ""
            pendingPromptAttachments = []
            workspaceTab = .build
        } catch {
            if activeChatProjectID == id { agentStatus = error.localizedDescription }
        }
    }

    private func loadChat(for id: UUID, sessionID: String) async {
        do {
            let directory = try MobileAdaScriptProjectService.projectURL(for: id)
            let events = try await MobileEditorSessionStore(workspaceURL: directory).events(id: sessionID)
            chatState.load(events, for: id, sessionID: sessionID)
        } catch {
            if activeChatProjectID == id {
                agentStatus = error.localizedDescription
            }
        }
    }

    private func configureAgent() {
        isVoicePresented = false
        navigationPath.append(MobileEditorDestination.agentSettings)
    }

    #if DEBUG && targetEnvironment(simulator)
    private func prepareImagePasteQA() {
        let codeQA = CommandLine.arguments.contains("--mobile-code-touch-qa")
        guard !didPrepareImageQA, codeQA || CommandLine.arguments.contains("--mobile-image-paste-qa") else {
            return
        }
        didPrepareImageQA = true
        do {
            let project = MobileEditorProject(id: UUID(), title: codeQA ? "Code Touch QA" : "Image Paste QA", prompt: nil)
            let directory = try MobileAdaScriptProjectService.prepare(project)
            projects.insert(project, at: 0)
            if codeQA {
                let source = (0..<200).map { "// Line \($0): swipe to scroll; long press then drag to select." }.joined(separator: "\n")
                try source.write(to: directory.appendingPathComponent("Sources/Game.ada"), atomically: true, encoding: .utf8)
            } else {
                try MobileEditorImagePaste.seedPreviewQA()
            }
            openProject(project)
            Task { @MainActor in
                await Task.yield()
                if codeQA {
                    presentedFile = MobileEditorFilePresentation(project: project, relativePath: "Sources/Game.ada")
                } else {
                    isPromptPresented = true
                }
            }
        } catch { agentStatus = error.localizedDescription }
    }
    #endif

    private func pasteAgentImages() -> Bool {
        do {
            let urls = try MobileEditorImagePaste.files()
            guard !urls.isEmpty else {
                return false
            }
            pendingPromptAttachments.append(contentsOf: urls)
            return true
        } catch {
            agentStatus = error.localizedDescription
            return true
        }
    }

    private func pickAgentFiles() {
        MobileEditorPlatform.pickFiles { [owner = conversationID] result in
            if owner == conversationID { handleAgentAttachmentPickerResult(result) }
        }
    }

    private func pickAgentPhotos() {
        MobileEditorPlatform.pickPhotos { [owner = conversationID] result in
            if owner == conversationID { handleAgentAttachmentPickerResult(result) }
        }
    }

    private func handleAgentAttachmentPickerResult(_ result: AssetFilePickerResult) {
        switch result {
        case .selected(let urls):
            pendingPromptAttachments.append(
                contentsOf: urls.filter { url in
                    !pendingPromptAttachments.contains(where: { $0.standardizedFileURL == url.standardizedFileURL })
                }
            )
        case .cancelled:
            break
        case .unavailable(let message):
            agentStatus = message
        }
    }
}
#endif
