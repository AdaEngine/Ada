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
    let identity: String
    let projectID: UUID
    let runtime: EditorAdaScriptProjectRuntimeSession
    let capture: EditorProjectPreviewCapture
}

private struct MobileWorkspaceNavigationContext<Content: View>: View {
    @Environment(\.navigationBarControlsAxis) private var axis
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ViewBuilder let content: (Axis, UserInterfaceSizeClass?) -> Content

    var body: some View {
        content(axis, horizontalSizeClass)
    }
}

struct MobileEditorRootView: View {
    @Environment(\.theme) private var theme
    @State private var navigationPath: NavigationPath = NavigationPath()
    @State private var communityGame: EditorCommunityGame?
    @State private var communityControls = MobileCommunityControls()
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
    @State private var cloudPermissionScope: CloudPermissionScope?

    private struct CloudPermissionScope {
        let projectID: UUID
        let sessionID: String
        let owner: String?
    }
    @State private var cloudAdmitting = false
    @State private var workflowActions = EditorAgentWorkflowActions()
    @State private var nativeChatMode: EditorAgentChatMode = .build
    @State private var usesChatGlass: Bool = !MobileEditorPlatform.prefersOpaqueControls
    @State private var sloppyRuntime = SloppyRuntimeHost()
    @State private var chatState = MobileEditorChatState()
    @State private var hostedSessionStores: [UUID: EditorAgentSessionStore] = [:]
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

    private var homeContent: some View {
        MobileEditorHomeTabs(
            studio: studioNavigation,
            playingGame: $communityGame,
            controls: communityControls,
            showsTabBar: navigationPath.isEmpty,
            server: URL(string: EditorCloudAccount.shared.server)
        )
        .modifier(MobileEditorChatTextScalingModifier())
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
                if communityGame != nil {
                    if !communityControls.back() {
                        communityGame = nil
                    }
                } else if isPromptPresented {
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
        .onChange(of: mobileAdaIdentity) { _, identity in
            cancelCloudTurnIfOwnerChanged()
            if providerModels.selectedProvider == .ada, let id = activeChatProjectID {
                chatState.selectProvider(.ada, for: id, adaIdentity: identity)
                Task { @MainActor in await restoreHostedWorkflowChat(for: id) }
            }
        }
        .onChange(of: mobilePlanIdentity) { _, identity in
            cancelCloudTurnIfOwnerChanged()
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
                usesGlass: usesChatGlass,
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
                isAgentRunning: isAgentRunning || cloudAdmitting,
                agentStatus: agentStatus,
                agentActivity: agentActivityState,
                draftID: {
                    guard let id = activeChatProjectID else {
                        return ""
                    }
                    return id.uuidString + "/" + chatState.sessionID(for: id)
                },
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
                guidedPlay: mobileGuidedPlay(for: project.id),
                workflowPresentation: mobileWorkflowPresentation(for: project.id),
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
        .modifier(MobileEditorChatTextScalingModifier())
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
                    MobileEditorNavigationControls { _ in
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
                    workflowPresentation: mobileWorkflowPresentation(for: id),
                    previousSession: chatState.previousSession,
                    resumePreviousSession: { Task { @MainActor in await resumePreviousSession(for: id) } },
                    agentStatus: chatState.interfaces.persistenceError ?? chatState.workspaceStatus,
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
                .navigationTitle(workspaceTab == .build ? "" : project.title)
                .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                .navigationTitlePosition(workspaceTab == .build ? .leading : .center)
                .navigationBarLeadingItems {
                    if workspaceTab == .build {
                        MobileWorkspaceNavigationContext { axis, sizeClass in
                            workspaceTitle(project.title, maxWidth: axis == .horizontal && sizeClass == .compact ? 104 : 180)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarColor(.black)
                .navigationBarTrailingItems {
                    if workspaceTab == .build {
                        MobileWorkspaceNavigationContext { axis, _ in
                            workspaceNavigation(for: id, axis: axis)
                        }
                    } else {
                        workspaceControls(for: id)
                    }
                }
                .environment(\.navigationControlsUseGlass, usesChatGlass)
                .environment(\.navigationOpaqueControlColor, theme.editorColors.surface)
                .task { await observeWorkspaceMaterial() }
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
                    planIdentity: mobilePlanIdentity,
                    adaIdentity: mobileAdaIdentity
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
                MobileEditorSessionDetailScreen(
                    workspaceURL: directory,
                    sessionID: sessionID,
                    planIdentity: mobilePlanIdentity,
                    adaIdentity: mobileAdaIdentity
                )
                    .navigationTitle(L10n.text("Conversation"))
                    .navigationTitleFont(MobileEditorFont.navigationFont(size: 18))
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarColor(.black)
            }
        }
    }

    private func workspaceControls(for id: UUID) -> some View {
        MobileEditorNavigationControls { axis in
            if axis == .vertical {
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
            if axis == .vertical, !isPromptPresented, !isVoicePresented {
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

    private func workspaceTitle(_ projectTitle: String, maxWidth: Float) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if providerModels.selectedProvider == .ada, workspaceTab == .build {
                Text(verbatim: "Ada AI")
                    .font(MobileEditorFont.navigationFont(size: 15))
                    .foregroundColor(theme.editorColors.text)
                Text(verbatim: projectTitle)
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
            } else {
                Text(verbatim: projectTitle)
                    .font(MobileEditorFont.navigationFont(size: 17))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: maxWidth, alignment: .leading)
        .accessibilityIdentifier("AdaUI.NavigationBar.Title")
    }

    @ViewBuilder
    private func workspaceNavigation(for id: UUID, axis: Axis) -> some View {
        if axis == .vertical {
            VStack(spacing: 8) {
                workspaceActions(for: id, axis: axis)
                if runningProjectID == id, !isVoicePresented {
                    workspaceStop
                }
                if !isPromptPresented, !isVoicePresented {
                    MobileEditorLocalDestination(compact: true)
                    Button { requestPlay(for: id) } label: {
                        EditorUIDesignerSymbol(code: "\u{E037}", size: 20)
                    }
                    .buttonStyle(MobileEditorGlassControlStyle())
                    .accessibilityLabel(L10n.tr("Play"))
                    .accessibilityIdentifier("AdaEditor.Mobile.WorkspacePlay")
                }
            }
        } else if (!isPromptPresented && !isVoicePresented) || (runningProjectID == id && !isVoicePresented) {
            EditorAgentComposerSurface(cornerRadius: 28, horizontalInset: 2, topInset: 0, bottomInset: 0, usesGlass: usesChatGlass) {
                HStack(spacing: 3) {
                    if runningProjectID == id, !isVoicePresented {
                        workspaceStop
                    } else if providerModels.selectedProvider == .ada, workspaceTab == .build {
                        workspaceMode
                    }
                    if !isPromptPresented, !isVoicePresented {
                        workspaceActions(for: id, axis: axis)
                    }
                }
            }
        }
    }

    private var workspaceMode: some View {
        DropDown(
            selection: Binding(
                get: { nativeChatMode.rawValue },
                set: { if let mode = EditorAgentChatMode(rawValue: $0) { nativeChatMode = mode } }
            ),
            options: [
                .init(label: L10n.tr("Build"), value: EditorAgentChatMode.build.rawValue),
                .init(label: L10n.tr("Plan"), value: EditorAgentChatMode.plan.rawValue)
            ],
            identifier: "AdaEditor.Mobile.ChatMode"
        ) {
            HStack(spacing: 1) {
                Text(L10n.tr(nativeChatMode.title)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                EditorUIDesignerSymbol(code: "\u{E5CF}", size: 12)
            }
            .foregroundColor(theme.editorColors.text)
        }
        .buttonStyle(MobileEditorGlassControlStyle())
        .accessibilityLabel(L10n.tr("Change Ada AI chat mode"))
        .disabled(isAgentRunning)
    }

    private var workspaceStop: some View {
        Button { agentOperation?.cancel() } label: {
            EditorUIDesignerSymbol(code: "\u{E047}", size: 19)
        }
        .buttonStyle(MobileEditorGlassControlStyle())
        .accessibilityLabel(L10n.tr("Stop"))
        .accessibilityIdentifier("AdaEditor.Mobile.StopAgent")
    }

    private func workspaceActions(for id: UUID, axis: Axis) -> some View {
        var items = [
            ContextMenuCommand(title: L10n.tr("Project settings")) {
                navigationPath.append(MobileEditorDestination.projectSettings(id))
            },
            ContextMenuCommand(title: L10n.tr("AI credits")) {
                navigationPath.append(MobileEditorDestination.settings)
            },
            ContextMenuCommand(title: L10n.tr("Expand composer")) { isPromptPresented = true },
            ContextMenuCommand(title: L10n.tr("Voice")) { isVoicePresented = true }
        ]
        if axis != .vertical {
            items.append(ContextMenuCommand(title: L10n.tr("Run Destination"), submenu: [
                ContextMenuCommand(title: L10n.tr("This device"), isSelected: true) {}
            ]))
        }
        if axis == .vertical, providerModels.selectedProvider == .ada {
            for mode in [EditorAgentChatMode.build, .plan] {
                items.append(ContextMenuCommand(title: L10n.tr(mode.title), isSelected: nativeChatMode == mode, isEnabled: !isAgentRunning) {
                    nativeChatMode = mode
                })
            }
        }
        return ContextMenuButton(items: items) {
            EditorUIDesignerSymbol(code: "\u{E5D4}", size: 20)
        }
        .buttonStyle(MobileEditorGlassControlStyle())
        .accessibilityLabel(L10n.tr("Chat actions"))
        .accessibilityIdentifier("AdaEditor.Mobile.WorkspaceSettings")
    }

    private func observeWorkspaceMaterial() async {
        usesChatGlass = !MobileEditorPlatform.prefersOpaqueControls
        #if os(iOS)
        for await _ in NotificationCenter.default.notifications(named: UIAccessibility.reduceTransparencyStatusDidChangeNotification).map({ _ in true }) {
            usesChatGlass = !MobileEditorPlatform.prefersOpaqueControls
        }
        #endif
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
                usesGlass: usesChatGlass,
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
            } else if providerModels.selectedProvider == .ada {
                chatState.selectProvider(.ada, for: project.id, adaIdentity: mobileAdaIdentity)
            }
            playSession?.capture.stop()
            playSession = nil
            prepareMobileA2UI(for: project.id)
            navigationPath.append(MobileEditorDestination.workspace(project.id))
        }
        Task { @MainActor in
            if providerModels.selectedProvider == .ada { await restoreHostedWorkflowChat(for: project.id) }
            await findPreviousSession(for: project.id)
        }
    }

    private func requestPlay(for id: UUID, presentsFullscreen: Bool = true) {
        Task { @MainActor in
            await preparePlay(for: id, presentsFullscreen: presentsFullscreen)
        }
    }

    @discardableResult
    private func preparePlay(
        for id: UUID, presentsFullscreen: Bool = true, guidedCheck: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        let session = workspace
        func isCurrent() -> Bool {
            !Task.isCancelled && activeChatProjectID == id && workspace === session && isWorkspaceVisible(id)
                && (presentsFullscreen || workspaceTab == .build) && MobileEditorPlatform.isForeground
                && (guidedCheck?() ?? true)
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
        if guidedCheck != nil {
            guard workspace.matchesPlaySource(workspace.workbench?.activeSceneDocument) else {
                return false
            }
        } else if !workspace.saveIfNeeded() {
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
                chatState.setPlayError(nil, for: id)
                playSession = MobileEditorPlaySession(identity: EditorAgentManualPlay.started(), projectID: id, runtime: runtime, capture: capture)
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
                chatState.setPlayError(error.localizedDescription, for: id)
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

    private func cancelCloudTurnIfOwnerChanged() {
        guard let scope = cloudPermissionScope, scope.owner != mobileAgentIdentity else {
            return
        }
        cloudPermission = nil
        agentOperation?.cancel()
    }

    private func resolveCloudPermission(_ pending: MobilePendingPermission, choice: String) {
        guard pending.owner == conversationID, cloudPermission?.request.id == pending.request.id,
              cloudPermission?.owner == pending.owner, let service = cloudAgent else {
            return
        }
        chatState.resolvePermission(pending.request.id, choice: choice, for: pending.owner.project, sessionID: pending.owner.session)
        cloudPermission = nil
        let matches = cloudPermissionScope?.owner == mobileAgentIdentity
            && cloudPermissionScope?.sessionID == pending.owner.session
            && cloudPermissionScope?.projectID == pending.owner.project
        Task { await service.resolvePermission(requestID: pending.request.id, optionID: matches ? choice : nil) }
    }

    private func commitMobilePrompt(
        _ visiblePrompt: String,
        savedText: String?,
        projectIndex index: Int,
        attachments: [URL],
        attachmentPaths: [String],
        workspaceURL: URL,
        fromComposer: Bool
    ) -> Bool {
        var updated = projects
        if let savedText { updated[index].prompt = savedText }
        do {
            try MobileEditorWorkspaceSession.stageAttachments(attachments, paths: attachmentPaths, in: workspaceURL) {
                try MobileAdaScriptProjectService.saveProjects(updated)
            }
            projects = updated
        } catch {
            agentStatus = error.localizedDescription
            return false
        }
        if fromComposer {
            promptDraft.text = ""
            pendingPromptAttachments = []
        }
        chatEvents.append(
            EditorAgentEvent(
                kind: .message,
                message: EditorAgentMessage(
                    role: .user,
                    segments: [EditorAgentMessageSegment(kind: .text, text: visiblePrompt)]
                )
            )
        )
        return true
    }

    private func promptWorkspaceURL(project: UUID) -> URL? {
        do {
            return try MobileAdaScriptProjectService.projectURL(for: project)
        } catch {
            agentStatus = error.localizedDescription
            return nil
        }
    }

    private func prepareMobilePrompt(
        _ value: String, attachments: [URL]
    ) -> ([String], [SloppyImageInput], String)? {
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
            return nil
        }
        let outgoingPrompt: String
        if attachmentPaths.isEmpty {
            outgoingPrompt = value
        } else {
            outgoingPrompt = value + "\n\nAttached files in the project:\n" + attachmentPaths.map { "- \($0)" }.joined(separator: "\n")
        }
        return (attachmentPaths, imageInputs, outgoingPrompt)
    }

    private func submitPrompt(
        for id: UUID,
        a2uiSubmission: EditorAgentA2UISubmission? = nil,
        cloudAdmitted: EditorCloudAIConnection? = nil,
        feedback: MobilePlayFeedback? = nil,
        workflowTurn: EditorAgentWorkflowTurn? = nil,
        admittedMode: EditorAgentChatMode? = nil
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
        defer {
            if !started, !deferredAdmission, let workflowTurn {
                interruptWorkflowTurn(workflowTurn, for: id)
            }
        }
        let fromComposer = a2uiSubmission == nil && workflowTurn == nil && feedback == nil
        let value = feedback?.text ?? workflowTurn?.modelPrompt ?? a2uiSubmission?.summary ?? promptDraft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = feedback.map { [$0.image] } ?? (fromComposer ? pendingPromptAttachments : [])
        guard activeChatProjectID == id, !value.isEmpty || !attachments.isEmpty, !isAgentRunning,
            let index = projects.firstIndex(where: { $0.id == id })
        else {
            return
        }
        let credentials =
            MobileSloppyCredentialStore.load() ?? MobileSloppyCredentials(model: MobileEditorProviderModelStore.cloudModel.id, provider: .ada)
        let codexCredentials = MobileCodexCredentialStore.load()
        let requestedMode = workflowTurn?.mode ?? admittedMode ?? (feedback == nil ? nativeChatMode : .build)
        let usesPlan = credentials.provider == .chatGPTPlan
        if workflowTurn != nil, credentials.provider != .ada {
            return
        }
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
            admitCloudPrompt(
                for: id,
                credentials: credentials,
                usesPlan: usesPlan,
                a2uiSubmission: a2uiSubmission,
                workflowTurn: workflowTurn,
                requestedMode: requestedMode
            )
            return
        }
        guard let workspaceURL = promptWorkspaceURL(project: projects[index].id) else {
            return
        }
        let planIdentity = usesPlan ? mobilePlanIdentity : nil
        guard !usesPlan || planIdentity != nil else {
            return
        }
        guard let (attachmentPaths, imageInputs, outgoingPrompt) = prepareMobilePrompt(value, attachments: attachments) else {
            return
        }
        chatState.selectProvider(
            credentials.provider ?? (usesCodex ? .codex : .api),
            for: id,
            planIdentity: planIdentity,
            adaIdentity: credentials.provider == .ada ? mobileAdaIdentity : nil
        )
        let currentSession = chatState.sessionID(for: id)
        if let a2uiSubmission, a2uiSubmission.sessionID != currentSession {
            chatState.interfaces.controller.sessions[a2uiSubmission.sessionID]?.rejectSubmission(
                "Reconnect the original agent and project before submitting.", surfaceID: a2uiSubmission.surfaceID
            )
            return
        }
        if let workflowTurn {
            guard workflowTurn.record.belongs(to: workspaceURL, session: currentSession, agent: mobileAgentIdentity),
                let current = chatState.events(for: id).last(where: { $0.workflow?.proposal.kind == .goal })?.workflow,
                current.id == workflowTurn.recordID, current.revision == workflowTurn.record.revision,
                workflowTurn.mode != .build || (current.status == .running && current.matchesSavedProject(workspaceURL))
            else { return }
        }
        let visiblePrompt = workflowTurn?.summary ?? outgoingPrompt
        guard commitMobilePrompt(
            visiblePrompt,
            savedText: workflowTurn == nil ? value : nil,
            projectIndex: index,
            attachments: attachments,
            attachmentPaths: attachmentPaths,
            workspaceURL: workspaceURL,
            fromComposer: fromComposer
        ) else {
            return
        }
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
                        let startingWorkspace = workspace
                        chatState.setPlayError(nil, for: id)
                        guard await preparePlay(for: id) else {
                            try Task.checkCancellation()
                            guard conversationID == owner, workspace === startingWorkspace else { throw CancellationError() }
                            throw NSError(
                                domain: "AdaEditor.MobilePlay",
                                code: 1,
                                userInfo: [NSLocalizedDescriptionKey: chatState.playError(for: id) ?? startingWorkspace.problem ?? "Play could not start."]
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
                    cloudPermissionScope = .init(projectID: id, sessionID: sessionID, owner: turnIdentity)
                    let project = try ProjectSystem.loadProject(at: workspaceURL)
                    let request = EditorAgentRunRequest(
                        project: project,
                        projectURL: workspaceURL,
                        session: .init(id: sessionID, events: chatState.events(for: id)),
                        mode: !usesPlan ? requestedMode : .build,
                        prompt: MobileEditorAgentContext.prompt(
                            runSettings.prompt(outgoingPrompt),
                            visiblePrompt: visiblePrompt,
                            a2uiAction: a2uiSubmission?.event
                        ),
                        attachments: [],
                        sceneContext: nil,
                        codeSelection: nil,
                        skills: [],
                        a2uiEnabled: true,
                        workflowOwnerIdentity: turnIdentity,
                        workflowGoalID: workflowTurn?.mode == .build ? workflowTurn?.recordID : nil,
                        workflowsEnabled: !usesPlan
                    )
                    _ = try await service.send(
                        request,
                        onEvent: { event in
                            if let permission = event.permission, await MainActor.run(body: { mobileAgentIdentity != turnIdentity }) {
                                await service.resolvePermission(requestID: permission.id, optionID: nil)
                                return
                            }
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
                    if !usesPlan, requestedMode == .plan {
                        return .init(succeeded: true, detail: "Done")
                    }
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
                    finishMobileWorkflow(workflowTurn, for: id, project: workspaceURL, session: sessionID, state: state, detail: detail)
                    cloudPermissionScope = nil
                    await finishCloudTurn(owner: owner, workspaceURL: workspaceURL, prompt: visiblePrompt, identity: turnIdentity)
                } else {
                    await loadChat(for: id, sessionID: sessionID)
                }
                if state != .completed, chatState.sessionID(for: id) == sessionID {
                    chatState.record(EditorAgentEvent(kind: .runStatus, title: detail, isSuccessful: false), for: id)
                }
                if usesPlan, mobilePlanIdentity != planIdentity {
                    chatState.selectProvider(.chatGPTPlan, for: id, planIdentity: mobilePlanIdentity)
                } else if credentials.provider == .ada, mobileAdaIdentity != turnIdentity {
                    chatState.selectProvider(.ada, for: id, adaIdentity: mobileAdaIdentity)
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
            try await hostedSessionStore(for: owner.project, root: workspaceURL).saveSession(session, makeActive: true)
        } catch {
            if chatState.sessionID(for: owner.project) == owner.session {
                chatState.setStatus(error.localizedDescription, for: owner.project)
            }
        }
    }

    private func finishMobileWorkflow(
        _ turn: EditorAgentWorkflowTurn?,
        for id: UUID,
        project: URL,
        session: String,
        state: EditorOperationActivity.State,
        detail: String
    ) {
        guard let turn, turn.mode == .build, chatState.sessionID(for: id) == session,
            var record = chatState.events(for: id).first(where: { $0.id == turn.recordID })?.workflow
        else {
            return
        }

        let savedRevision = EditorAgentWorkflowRecord.savedRevision(project)
        switch state {
        case .completed:
            let changed = savedRevision != nil && savedRevision != record.revision
            record.status = changed ? .completed : .blocked
            record.error = changed ? nil : "The build outcome needs verification. Review Ada’s reply and resume the plan."
        case .cancelled, .interrupted:
            record.status = .interrupted
        default:
            record.status = .blocked
            record.error = detail
        }
        record.revision = savedRevision
        chatState.record(.init(id: record.id, kind: .workflow, workflow: record), for: id)
    }

    private func admitCloudPrompt(
        for id: UUID,
        credentials: MobileSloppyCredentials,
        usesPlan: Bool,
        a2uiSubmission: EditorAgentA2UISubmission?,
        workflowTurn: EditorAgentWorkflowTurn?,
        requestedMode: EditorAgentChatMode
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
                if !continued, let workflowTurn { interruptWorkflowTurn(workflowTurn, for: id) }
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
                    a2uiSubmission != nil || workflowTurn != nil || (promptDraft.text == draft && pendingPromptAttachments == attachments),
                    selection.provider == credentials.provider, selection.model == credentials.model
                else {
                    return
                }
                continued = true
                submitPrompt(
                    for: id,
                    a2uiSubmission: a2uiSubmission,
                    cloudAdmitted: transport,
                    workflowTurn: workflowTurn,
                    admittedMode: requestedMode
                )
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
            return mobileAdaIdentity
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(credentials), let value = String(bytes: data, encoding: .utf8) else {
            return nil
        }
        let account = MobileCodexCredentialStore.load()?.accountID ?? ""
        return EditorAgentSceneToolService.revision(for: value + account)
    }

    private var mobileAdaIdentity: String {
        let account = EditorCloudAccount.shared
        return ["ada-cloud", account.server, account.accountID ?? "signedout"].joined(separator: ":")
    }

    private func restoreHostedWorkflowChat(for id: UUID) async {
        guard providerModels.selectedProvider == .ada else {
            return
        }
        let identity = mobileAdaIdentity
        chatState.selectProvider(.ada, for: id, adaIdentity: identity)
        let expected = chatState.sessionID(for: id)
        do {
            let directory = try MobileAdaScriptProjectService.projectURL(for: id)
            let store = hostedSessionStore(for: id, root: directory)
            for summary in try await store.listSessions() where MobileAgentProvider.ada.ownsSession(summary.id) {
                let saved = try await store.loadSession(id: summary.id)
                guard activeChatProjectID == id, mobileAgentIdentity == identity, chatState.sessionID(for: id) == expected else {
                    return
                }
                if saved.agentTargetIdentity == identity {
                    chatState.restoreHosted(saved, for: id, replacing: expected)
                    prepareMobileA2UI(for: id)
                    return
                }
            }
        } catch {
            if activeChatProjectID == id { agentStatus = error.localizedDescription }
        }
    }

    private func mobileGuidedPlay(for id: UUID) -> EditorAgentWorkflowRecord? {
        guard activeChatProjectID == id, let playSession, playSession.projectID == id,
            let root = try? MobileAdaScriptProjectService.projectURL(for: id)
        else { return nil }
        let session = chatState.sessionID(for: id)
        let identity = mobileAgentIdentity
        return chatState.events(for: id).reversed().compactMap(\.workflow).first {
            $0.status == .running && $0.manualPlayActive == true
                && workflowActions.ownsPlay($0.id, identity: playSession.identity)
                && $0.belongs(to: root, session: session, agent: identity)
        }
    }

    private func mobileWorkflowPresentation(for id: UUID) -> EditorAgentWorkflowPresentation? {
        guard providerModels.selectedProvider == .ada, let root = try? MobileAdaScriptProjectService.projectURL(for: id) else {
            return nil
        }
        let session = chatState.sessionID(for: id)
        let owner = mobileAgentIdentity
        return .init(compact: true, isEnabled: !isAgentRunning && !cloudAdmitting, canRunScenario: false) { recordID, action in
            @MainActor func current(_ key: String) -> EditorAgentWorkflowRecord? {
                chatState.workflow(key, for: id, session: session, owner: owner)
            }
            let host = EditorAgentWorkflowHost(
                project: root,
                sessionID: session,
                agentIdentity: owner,
                current: current,
                replace: { record in
                    guard current(record.id) != nil else {
                        return
                    }
                    recordMobileWorkflow(record, for: id, root: root)
                },
                isAvailable: { !isAgentRunning && !cloudAdmitting && activeChatProjectID == id && mobileAgentIdentity == owner },
                send: { record, text, mode in
                    submitPrompt(for: id, workflowTurn: .init(recordID: record.id, prompt: text, mode: mode, record: record))
                },
                preparePlay: { key in
                    guard let pending = current(key) else { throw EditorAgentWorkflowActions.Failure.stale }
                    let launched = await preparePlay(for: id, guidedCheck: {
                        guard !isAgentRunning, !cloudAdmitting, mobileAgentIdentity == owner,
                            let latest = current(key), latest.status == .running, latest.revision == pending.revision
                        else { return false }
                        return pending.matchesSavedProject(root)
                    })
                    guard launched, playSession?.projectID == id else { throw EditorAgentWorkflowActions.Failure.stale }
                },
                currentPlayIdentity: {
                    guard presentedPlayProject?.id == id, let session = playSession, session.projectID == id else {
                        return nil
                    }
                    return session.identity
                }
            )
            workflowActions.perform(action, id: recordID, host: host)
        }
    }

    private func interruptWorkflowTurn(_ turn: EditorAgentWorkflowTurn, for id: UUID) {
        let session = chatState.sessionID(for: id)
        let owner = mobileAgentIdentity
        guard turn.mode == .build, let root = try? MobileAdaScriptProjectService.projectURL(for: id),
            var record = chatState.events(for: id).first(where: { $0.id == turn.recordID })?.workflow,
            record.status == .running, record.belongs(to: root, session: session, agent: owner)
        else { return }
        record.status = .interrupted
        recordMobileWorkflow(record, for: id, root: root)
    }

    private func recordMobileWorkflow(_ record: EditorAgentWorkflowRecord, for id: UUID, root: URL) {
        let current = chatState.events(for: id).first(where: { $0.id == record.id })?.workflow
        var updated = record
        updated.updateSequence = (current?.updateSequence ?? 0) &+ 1
        let event = EditorAgentEvent(id: record.id, kind: .workflow, workflow: updated)
        chatState.record(event, for: id)
        guard record.activeAsset == nil else {
            return
        }
        let store = hostedSessionStore(for: id, root: root)
        Task { @MainActor in
            do {
                try await store.upsertWorkflow(event, in: record.sessionID, owner: record.agentIdentity)
            } catch {
                if activeChatProjectID == id, chatState.sessionID(for: id) == record.sessionID {
                    agentStatus = error.localizedDescription
                }
            }
        }
    }

    private func hostedSessionStore(for id: UUID, root: URL) -> EditorAgentSessionStore {
        if let store = hostedSessionStores[id] {
            return store
        }
        let store = EditorAgentSessionStore(projectURL: root)
        hostedSessionStores[id] = store
        return store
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
            let adaIdentity = mobileAdaIdentity
            let previous = try await MobileEditorSessionStore(workspaceURL: directory, planIdentity: planIdentity, adaIdentity: adaIdentity).list()
                .first { $0.id != sessionID && $0.messageCount > 0 && providerModels.selectedProvider.ownsSession($0.id) }
            guard mobilePlanIdentity == planIdentity, mobileAdaIdentity == adaIdentity else {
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
            let adaIdentity = mobileAdaIdentity
            let events = try await MobileEditorSessionStore(workspaceURL: directory, planIdentity: planIdentity, adaIdentity: adaIdentity).events(id: previous.id)
            guard activeChatProjectID == id, mobilePlanIdentity == planIdentity, mobileAdaIdentity == adaIdentity,
                chatState.resumePreviousSession(for: id, expectedSessionID: sessionID, events: events, planIdentity: planIdentity, adaIdentity: adaIdentity)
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
