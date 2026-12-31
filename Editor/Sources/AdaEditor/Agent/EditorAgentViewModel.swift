@_spi(AdaEngine) import AdaEngine
import AdaUI
import Foundation
import Observation

@Observable
@MainActor
final class EditorAgentViewModel {
    #if os(Windows) || os(Linux)
    let dictation = EditorAgentDictation()
    var isDictating: Bool { dictation.active }
    #else
    var isDictating: Bool { false }
    #endif

    private func cancelDictation() {
        #if os(Windows) || os(Linux)
        dictation.cancel()
        #endif
    }

    var connectionState: EditorAgentConnectionState = .disconnected
    var sessions: [EditorAgentSessionSummary] = []
    var activeSession: EditorAgentSession? {
        didSet {
            if activeSessionID != activeSession?.id {
                cancelDictation()
                sceneEntityDrop.invalidateDraft()
                fileDrop.invalidateDraft()
                activeSessionID = activeSession?.id
            }
            if activeSessionTitle != activeSession?.title { activeSessionTitle = activeSession?.title }
            let hasEvents = activeSession?.events.isEmpty == false
            if hasActiveSessionEvents != hasEvents { hasActiveSessionEvents = hasEvents }
            transcript.update(events: activeSession?.events ?? [], sessionID: activeSession?.id)
            sceneAnnotations.selectSession(activeSession?.id)
            if let activeSession { a2ui.restoreIfNeeded(activeSession) }
            refreshPromptSuggestions()
        }
    }
    private(set) var activeSessionID: String?
    private(set) var activeSessionTitle: String?
    private(set) var hasActiveSessionEvents = false
    let transcript = EditorAgentTranscriptState()
    @ObservationIgnored private var runEventBatcher: EditorAgentEventBatcher?
    let a2ui = EditorAgentA2UIController()
    private let workflowActions = EditorAgentWorkflowActions()
    let sceneAnnotations = EditorAgentSceneAnnotations()
    let sceneEntityDrop = EditorAgentSceneDrop()
    let fileDrop = EditorAgentFileDrop()
    let promptSuggestions: EditorAgentPromptSuggestions
    var isSubmittingA2UI = false
    @ObservationIgnored private var a2uiSaveTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var onOpenA2UIPreview: (String) -> Void = { _ in }
    private var hasPromptText = false
    var prompt: String = "" {
        didSet {
            if isDictating, !oldValue.utf8.elementsEqual(prompt.utf8) { cancelDictation() }
            let hasText = !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hasPromptText != hasText {
                hasPromptText = hasText
            }
            inlineUndoOnMount = nil
            promptCaretOffset = prompt.count
            updateAutocomplete()
        }
    }
    var mode: EditorAgentChatMode = .build {
        didSet { refreshPromptSuggestions() }
    }
    var autocompleteSuggestions: [EditorAgentCompletion] = []
    var selectedCompletionIndex = 0
    var promptCompletionFocus: TextEditorSourceRange?
    @ObservationIgnored var promptCaretOffset: Int? {
        didSet { refreshPromptSuggestions() }
    }
    @ObservationIgnored var promptSelection: Range<Int>?
    @ObservationIgnored var inlineUndoOnMount: (text: String, selection: Range<Int>)?
    var inlineDraft = EditorAgentInlineDraft()
    var inlineEditRevision: UInt64 = 0
    @ObservationIgnored private(set) var isPanelVisible = false {
        didSet { refreshPromptSuggestions() }
    }
    @ObservationIgnored var unpersistedSuggestionSessions: Set<String> = []
    var pendingAttachments: [EditorAgentAttachment] = []
    var sceneContext: EditorAgentSceneContext?
    var codeSelection: EditorAgentCodeSelectionContext?
    var sessionConfiguration = EditorAgentSessionConfiguration.empty
    private var connectionSettings = AdaProjectAgent()
    var currentSessionConfiguration: EditorAgentSessionConfiguration {
        connectionSettings == settings.configuration ? sessionConfiguration : .empty
    }
    var currentConnectionState: EditorAgentConnectionState {
        connectionSettings == settings.configuration ? connectionState : .disconnected
    }
    var availableSkills: [EditorAgentSkill] = []
    var selectedSkillIDs: Set<String> = []
    var statusMessage: String?
    var isSending = false {
        didSet { refreshPromptSuggestions() }
    }
    private(set) var runningSessionID: String?
    @ObservationIgnored var sessionDrafts: [String: SessionDraft] = [:]
    private(set) var lastActivityID: String?
    @ObservationIgnored private var notificationSessionID: String?
    @ObservationIgnored private var runningSession: EditorAgentSession?
    private var runningActivityID: String?
    @ObservationIgnored private var permissionActivityIDs: [String: String] = [:]
    @ObservationIgnored let notifications: EditorNotificationCenter
    var agentEnabled: Bool {
        get { settings.agentEnabled }
        set { settings.agentEnabled = newValue }
    }
    var agentCommand: String {
        get { settings.agentCommand }
        set { settings.agentCommand = newValue }
    }
    var agentWorkingDirectory: String {
        get { settings.agentWorkingDirectory }
        set { settings.agentWorkingDirectory = newValue }
    }
    var agentSkillsDirectories: [String] {
        get { settings.agentSkillsDirectories }
        set { settings.agentSkillsDirectories = newValue }
    }
    var agentPermissionMode: AdaProjectAgentPermissionMode {
        get { settings.agentPermissionMode }
        set { settings.agentPermissionMode = newValue }
    }
    var settingsStatusMessage = ""
    private(set) var connectionIssue: EditorAgentConnectionIssue?
    private(set) var connectionFocus: EditorAgentConnectionFocus?
    let catalog: EditorAgentCatalogViewModel
    var isConnectingCatalogAgent = false {
        didSet { refreshPromptSuggestions() }
    }

    @ObservationIgnored
    private let project: EditorProjectReference?
    @ObservationIgnored
    private let service: any EditorAgentServicing
    @ObservationIgnored
    private var store: EditorAgentSessionStore?
    @ObservationIgnored private var sessionLoadTask: Task<Void, Never>?
    @ObservationIgnored
    private var baseProjectConfig: AdaProject?
    let settings: EditorAgentSettingsStore
    private var projectConfig: AdaProject? {
        guard var project = baseProjectConfig else {
            return nil
        }
        project.ai.agent = settings.configuration
        return project
    }
    @ObservationIgnored
    private let fileManager: FileManager
    @ObservationIgnored
    private var onProjectFileChanged: (String) -> Void

    init(
        project: EditorProjectReference?,
        settings: EditorAgentSettingsStore = .shared,
        fileManager: FileManager = .default,
        service: any EditorAgentServicing = EditorAgentDefaultService.make(),
        suggestionService: any EditorAgentSuggestionServing = EditorAgentSuggestionService(),
        catalog: EditorAgentCatalogViewModel = EditorAgentCatalogViewModel(),
        notifications: EditorNotificationCenter = .shared,
        onProjectFileChanged: @escaping (String) -> Void = { _ in }
    ) {
        self.settings = settings
        self.notifications = notifications
        self.project = project
        self.fileManager = fileManager
        self.service = service
        self.promptSuggestions = EditorAgentPromptSuggestions(service: suggestionService)
        self.catalog = catalog
        catalog.notificationAction.projectID = project?.id
        catalog.notificationProjectName = project?.name
        self.onProjectFileChanged = onProjectFileChanged
        a2ui.onRecordsChanged = { [weak self] sessionID, records in self?.a2uiRecordsChanged(sessionID: sessionID, records: records) }
        a2ui.onSubmission = { [weak self] submission in self?.submitA2UI(submission) }
        configureForProject()
        connectionSettings = settings.configuration
        if let error = settings.loadError {
            settingsStatusMessage = error
        }
    }

    deinit {
        let service = service
        Task { await service.shutdown() }
    }

    @ObservationIgnored private var onApplyA2UITool: ((EditorAgentA2UIToolRequest) throws -> EditorAgentA2UIToolResult)?
    @ObservationIgnored private var onUndoA2UITool: ((EditorAgentA2UIToolResult) throws -> String)?

    func setA2UIToolHandlers(
        apply: @escaping (EditorAgentA2UIToolRequest) throws -> EditorAgentA2UIToolResult,
        undo: @escaping (EditorAgentA2UIToolResult) throws -> String
    ) {
        onApplyA2UITool = apply
        onUndoA2UITool = undo
    }

    func undoA2UITool(surfaceID: String) {
        guard !isSending, !isSubmittingA2UI, let id = activeSession?.id, let ui = a2ui.sessions[id],
              let record = ui.records[surfaceID], record.agentIdentity == a2uiOwnerIdentity,
              let result = record.lastApplication, let binding = record.revisionBinding else { return }
        do {
            guard let onUndoA2UITool else { throw EditorAgentA2UIToolRequest.Failure("Scene tools are unavailable.") }
            let revision = try onUndoA2UITool(result)
            try ui.updateLocalValue(.string(revision), binding: binding, surfaceID: surfaceID)
            ui.clearLocalApplication(surfaceID: surfaceID)
        } catch { ui.setError(error.localizedDescription, surfaceID: surfaceID) }
    }

    func setA2UIPreviewHandler(_ handler: @escaping (String) -> Void) { onOpenA2UIPreview = handler }

    func openA2UIPreview(surfaceID: String) {
        guard let sessionID = activeSession?.id, let ui = a2ui.sessions[sessionID],
              let surface = ui.client.surfaces[surfaceID], let projectURL
        else { return }
        do {
            let path = try EditorAgentA2UIPreviewWriter.write(surface.snapshot(), surfaceID: surfaceID, projectURL: projectURL, fileManager: fileManager)
            onProjectFileChanged(path)
            onOpenA2UIPreview(path)
        } catch { ui.setError(error.localizedDescription, surfaceID: surfaceID) }
    }

    private func submitA2UI(_ submission: EditorAgentA2UISubmission) {
        guard activeSession?.id == submission.sessionID, !isSending, !isSubmittingA2UI, settings.configuration.enabled,
              submission.agentIdentity == a2uiOwnerIdentity
        else {
            a2ui.sessions[submission.sessionID]?.rejectSubmission(
                "This interface belongs to another or unavailable agent session. Reconnect its agent before submitting.",
                surfaceID: submission.surfaceID
            )
            return
        }
        if let ui = a2ui.sessions[submission.sessionID], ui.performLocal(submission, apply: { request in
            guard let onApplyA2UITool else { throw EditorAgentA2UIToolRequest.Failure("Scene tools are unavailable.") }
            return try onApplyA2UITool(request)
        }) { return }
        isSubmittingA2UI = true
        Task {
            await sendPromptAsync(a2uiSubmission: submission)
            isSubmittingA2UI = false
        }
    }

    private func a2uiRecordsChanged(sessionID: String, records: [EditorAgentA2UISurfaceRecord]) {
        if activeSession?.id == sessionID { activeSession?.a2uiSurfaces = records }
        if runningSession?.id == sessionID {
            runningSession?.a2uiSurfaces = records
            return
        }
        a2uiSaveTasks[sessionID]?.cancel()
        a2uiSaveTasks[sessionID] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let self, let store = self.store, self.runningSession?.id != sessionID else {
                return
            }
            do {
                var session: EditorAgentSession
                if let active = self.activeSession, active.id == sessionID {
                    session = active
                } else {
                    session = try await store.loadSession(id: sessionID)
                }
                session.a2uiSurfaces = self.a2ui.sessions[sessionID]?.persistedRecords ?? records
                guard !Task.isCancelled, self.a2ui.sessions[sessionID] != nil else {
                    return
                }
                try await store.saveSession(session, makeActive: self.activeSession?.id == sessionID)
            } catch { self.statusMessage = error.localizedDescription }
        }
    }

    func setProjectFileChangedHandler(_ handler: @escaping (String) -> Void) {
        onProjectFileChanged = handler
    }

    func setSceneContext(_ context: EditorAgentSceneContext?) {
        sceneContext = context
    }

    func prefillCodeSelection(_ context: EditorAgentCodeSelectionContext) {
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            insertInline(.code(context))
            return
        }
        codeSelection = context
        prompt = """
            Help me with this selected code from \(context.documentRelativePath) (\(context.lineDescription)):

            ```\(context.language)
            \(context.text)
            ```
            """
        updateAutocomplete()
    }

    var promptBinding: Binding<String> {
        Binding(
            get: { self.prompt },
            set: { newValue in
                self.prompt = newValue
                self.promptCaretOffset = newValue.count
                self.promptSelection = nil
                self.promptCompletionFocus = nil
                self.updateAutocomplete()
            }
        )
    }

    var agentCommandBinding: Binding<String> {
        Binding(get: { self.agentCommand }, set: { self.agentCommand = $0 })
    }

    var agentWorkingDirectoryBinding: Binding<String> {
        Binding(get: { self.agentWorkingDirectory }, set: { self.agentWorkingDirectory = $0 })
    }

    func skillDirectoryBinding(at index: Int) -> Binding<String> {
        Binding(
            get: {
                self.agentSkillsDirectories.indices.contains(index) ? self.agentSkillsDirectories[index] : ""
            },
            set: { value in
                guard self.agentSkillsDirectories.indices.contains(index) else {
                    return
                }
                self.agentSkillsDirectories[index] = value
            }
        )
    }

    var canSend: Bool {
        hasPromptText && !isSending && !isConnectingCatalogAgent && !isDictating
    }

    var selectedSkills: [EditorAgentSkill] {
        availableSkills.filter { selectedSkillIDs.contains($0.id) }
    }

    var projectURL: URL? {
        project.map { URL(fileURLWithPath: $0.path, isDirectory: true) }
    }

    var projectName: String {
        project?.name ?? "Ada Agent"
    }

    func configureForProject() {
        cancelDictation()
        guard let projectURL else {
            statusMessage = "No project is open."
            return
        }

        store = EditorAgentSessionStore(projectURL: projectURL)
        a2ui.resources = UISceneResources(rootURL: projectURL)
        do {
            baseProjectConfig = try ProjectSystem.loadProject(at: projectURL, fileManager: fileManager)
        } catch {
            baseProjectConfig = ProjectSystem.defaultProject(projectName: project?.name ?? "Project")
            statusMessage = "Using default agent configuration."
        }

        if let legacy = baseProjectConfig?.ai.agent {
            do { try settings.migrateIfNeeded(legacy) } catch { settingsStatusMessage = error.localizedDescription }
        }
        if let projectConfig {
            availableSkills = EditorAgentSkillStore.discoverSkills(
                projectURL: projectURL,
                directories: projectConfig.ai.agent.skillsDirectories,
                fileManager: fileManager
            )
            connectionState = .disconnected
        }

        Task {
            await loadSessions()
        }
    }

    func loadSessions() async {
        if let task = sessionLoadTask {
            await task.value
            return
        }
        let task = Task { [weak self] in
            guard let self else {
                return
            }
            await self.loadSessionsImpl()
        }
        sessionLoadTask = task
        await task.value
        sessionLoadTask = nil
    }

    private func loadSessionsImpl() async {
        guard let store else {
            return
        }

        do {
            sessions = try await store.listSessions()
            guard activeSession == nil else {
                return
            }
            if let notificationSessionID {
                activeSession = runningSession?.id == notificationSessionID ? runningSession : try await store.loadSession(id: notificationSessionID)
                if isPanelVisible { connectIfNeeded() }
                return
            }
            if let activeID = try await store.activeSessionID(), let session = try? await store.loadSession(id: activeID) {
                activeSession = session
                selectedSkillIDs = Set(session.selectedSkillIDs)
                if isPanelVisible { connectIfNeeded() }
            } else if let first = sessions.first, let session = try? await store.loadSession(id: first.id) {
                activeSession = session
                selectedSkillIDs = Set(session.selectedSkillIDs)
                try await store.setActiveSession(id: first.id)
                if isPanelVisible { connectIfNeeded() }
            } else {
                try await createSession(connectAutomatically: isPanelVisible)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func createSession(connectAutomatically: Bool = true) async throws {
        notificationSessionID = nil
        guard let store else {
            return
        }
        let firstSession = activeSession == nil
        rememberSessionDraft()
        let session = try await store.createSession()
        activeSession = session
        sessions = try await store.listSessions()
        selectedSkillIDs = []
        // Project recovery can prefill the composer before the first session exists.
        if !firstSession || prompt.isEmpty {
            restoreSessionDraft()
        }
        sessionConfiguration = .empty
        connectionState = .disconnected
        if connectAutomatically {
            connectIfNeeded()
        }
    }

    func selectSession(_ summary: EditorAgentSessionSummary) {
        notificationSessionID = nil
        guard let store else {
            return
        }
        Task {
            do {
                let session = runningSession?.id == summary.id ? runningSession : try await store.loadSession(id: summary.id)
                rememberSessionDraft()
                activeSession = session
                restoreSessionDraft()
                selectedSkillIDs = Set(activeSession?.selectedSkillIDs ?? [])
                sessionConfiguration = .empty
                connectionState = .disconnected
                try await store.setActiveSession(id: summary.id)
                connectIfNeeded()
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    func deleteSession(_ summary: EditorAgentSessionSummary) {
        guard runningSession?.id != summary.id else {
            statusMessage = "Stop the running agent before deleting its session."
            return
        }
        guard let store else {
            return
        }
        Task {
            do {
                await service.cancel(sessionID: summary.id)
                a2uiSaveTasks.removeValue(forKey: summary.id)?.cancel()
                try await store.deleteSession(id: summary.id)
                a2ui.remove(sessionID: summary.id)
                sessionDrafts.removeValue(forKey: summary.id)
                sessions = try await store.listSessions()
                if activeSession?.id == summary.id {
                    if let next = sessions.first {
                        activeSession = try await store.loadSession(id: next.id)
                        restoreSessionDraft()
                        selectedSkillIDs = Set(activeSession?.selectedSkillIDs ?? [])
                        sessionConfiguration = .empty
                        connectionState = .disconnected
                        try await store.setActiveSession(id: next.id)
                        connectIfNeeded()
                    } else {
                        try await createSession()
                    }
                }
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    func sendPrompt() {
        guard canSend else {
            return
        }
        Task {
            await sendPromptAsync()
        }
    }

    func connect() {
        guard currentConnectionState != .connecting, !isConnectingCatalogAgent else {
            return
        }
        connectionState = .connecting
        Task {
            await connectAsync()
        }
    }

    func connectIfNeeded() {
        guard !isSending, settings.configuration.enabled, activeSession != nil, currentConnectionState == .disconnected else {
            return
        }
        connect()
    }

    func panelDidAppear() {
        isPanelVisible = true
        connectIfNeeded()
    }

    func panelDidDisappear() {
        cancelDictation()
        isPanelVisible = false
    }

    func selectConfiguration(selectorID: String, valueID: String) {
        guard connectionSettings == settings.configuration else {
            connect()
            return
        }
        guard let activeSession else {
            return
        }
        Task {
            do {
                sessionConfiguration = try await service.setConfiguration(
                    sessionID: activeSession.id,
                    selectorID: selectorID,
                    valueID: valueID
                )
                if let chatMode = EditorAgentChatMode(rawValue: valueID) {
                    mode = chatMode
                }
                connectionState = .ready(sessionConfiguration.agentName)
            } catch {
                statusMessage = error.localizedDescription
                connectionState = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func useCatalogAgent(_ entry: EditorInstalledAgent) async -> Bool {
        guard !isSending else {
            settingsStatusMessage = "Stop the running agent before changing its settings."
            return false
        }
        do {
            var configuration = settings.configuration
            configuration.enabled = true
            configuration.target = entry.target
            try settings.save(configuration)
            await service.shutdown()
            // ACP session IDs belong to one provider; never resume them in another agent.
            try await createSession(connectAutomatically: false)
            connectionState = .disconnected
            settingsStatusMessage = "\(entry.name) selected for all projects. Open Agent Chat to send a message."
            return true
        } catch {
            settingsStatusMessage = "Unable to use \(entry.name): \(error.localizedDescription)"
            return false
        }
    }

    var canConnectCatalogAgent: Bool {
        !isSending && !isConnectingCatalogAgent && !catalog.isBusy && connectionState != .connecting
    }

    func isCatalogAgentSelected(_ entry: EditorInstalledAgent) -> Bool {
        settings.configuration.enabled && settings.configuration.target == entry.target
    }

    func connectCatalogAgent(
        installed: EditorInstalledAgent? = nil,
        local: EditorDiscoveredAgent? = nil,
        registry: EditorRegistryAgent? = nil
    ) async {
        guard canConnectCatalogAgent else {
            return
        }
        isConnectingCatalogAgent = true
        defer { isConnectingCatalogAgent = false }
        settingsStatusMessage = ""
        #if os(macOS)
            let target = installed?.target ?? local?.target
            if EditorSloppyLocalSetup.isSloppyTarget(target) {
                do {
                    guard try EditorSloppyLocalSetup.prepare() else {
                        return
                    }
                } catch {
                    settingsStatusMessage = "Unable to prepare Sloppy: \(error.localizedDescription)"
                    return
                }
            }
        #endif
        let entry: EditorInstalledAgent?
        if let installed {
            entry = installed
        } else if let local, local.target != nil {
            entry = await catalog.add(local)
        } else if let registry = registry ?? local.flatMap({ catalog.adapter(for: $0) }) {
            entry = await catalog.install(registry)
        } else {
            settingsStatusMessage = "ACP adapter unavailable. Refresh the registry or configure an ACP command below."
            return
        }
        guard let entry else {
            return
        }
        guard await useCatalogAgent(entry) else {
            return
        }
        guard projectURL != nil else {
            return
        }
        settingsStatusMessage = "Connecting to \(entry.name)…"
        await connectAsync()
        switch connectionState {
        case .ready:
            settingsStatusMessage = "\(entry.name) connected. Open Agent Chat to send a message."
        case let .failed(message):
            settingsStatusMessage = "\(entry.name) selected, but connection failed: \(message)"
        default:
            settingsStatusMessage = statusMessage ?? "Connection did not complete. Open Agent Chat to retry."
        }
    }

    func toggleAgentEnabled() {
        agentEnabled.toggle()
    }

    func selectPermissionMode(_ mode: AdaProjectAgentPermissionMode) {
        agentPermissionMode = mode
    }

    func didFocusConnectionField(_ request: EditorAgentConnectionFocus) {
        if connectionFocus == request { connectionFocus = nil }
    }

    func addArgument() {
        let row = EditorAgentArgumentDraft()
        settings.arguments.append(row)
        connectionFocus = .init(field: .argument(row.id))
    }

    func removeArgument(_ id: UUID) {
        guard let index = settings.arguments.firstIndex(where: { $0.id == id }) else {
            return
        }
        settings.arguments.remove(at: index)
        if connectionIssue?.field == .argument(id) { connectionIssue = nil }
        let next = settings.arguments.dropFirst(index).first.map { EditorAgentConnectionField.argument($0.id) }
        connectionFocus = .init(field: next ?? .addArgument)
    }

    func addVariable() {
        let row = EditorAgentVariableDraft()
        settings.variables.append(row)
        connectionFocus = .init(field: .variableName(row.id))
    }

    func removeVariable(_ id: UUID) {
        guard let index = settings.variables.firstIndex(where: { $0.id == id }) else {
            return
        }
        settings.variables.remove(at: index)
        clearVariableNameIssue()
        if connectionIssue?.field == .variableValue(id) { connectionIssue = nil }
        let next = settings.variables.dropFirst(index).first.map { EditorAgentConnectionField.variableName($0.id) }
        connectionFocus = .init(field: next ?? .addVariable)
    }

    func argumentBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { self.settings.arguments.first { $0.id == id }?.text ?? "" },
            set: { text in
                guard let index = self.settings.arguments.firstIndex(where: { $0.id == id }) else {
                    return
                }
                self.settings.arguments[index].text = text
                if self.connectionIssue?.field == .argument(id) { self.connectionIssue = nil }
            }
        )
    }

    func variableBinding(_ id: UUID, _ property: WritableKeyPath<EditorAgentVariableDraft, String>) -> Binding<String> {
        Binding(
            get: { self.settings.variables.first { $0.id == id }?[keyPath: property] ?? "" },
            set: { text in
                guard let index = self.settings.variables.firstIndex(where: { $0.id == id }) else {
                    return
                }
                self.settings.variables[index][keyPath: property] = text
                if property == \.name {
                    self.clearVariableNameIssue()
                } else if self.connectionIssue?.field == .variableValue(id) {
                    self.connectionIssue = nil
                }
            }
        )
    }

    private func clearVariableNameIssue() {
        if case .variableName? = connectionIssue?.field { connectionIssue = nil }
    }

    func saveAgentSettings() {
        guard !isSending else {
            settingsStatusMessage = "Stop the running agent before changing its settings."
            return
        }
        connectionIssue = nil
        do {
            let inputs = try settings.validatedLaunchInputs()
            let configuration = AdaProjectAgent(
                enabled: agentEnabled,
                target: AdaProjectAgentTarget(
                    command: agentCommand.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                    arguments: inputs.arguments,
                    environment: inputs.environment,
                    cwd: agentWorkingDirectory.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                ),
                permissionMode: agentPermissionMode,
                skillsDirectories: agentSkillsDirectories.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            )

            try settings.save(configuration)
            refreshSkills()
            settingsStatusMessage = "Agent settings saved for all projects."
            sessionConfiguration = .empty
            connectionState = .disconnected
        } catch let issue as EditorAgentConnectionIssue {
            connectionIssue = issue
            connectionFocus = .init(field: issue.field)
            settingsStatusMessage = ""
        } catch {
            settingsStatusMessage = "Failed to save agent settings: \(error.localizedDescription)"
        }
    }

    func interrupt() {
        if let id = runningActivityID {
            notifications.activities.cancel(id)
        }
    }

    var canInterrupt: Bool {
        guard let runningActivityID else {
            return false
        }
        return notifications.activities.active.contains { $0.id == runningActivityID }
    }

    func openNotificationSession(_ id: String) {
        notificationSessionID = id
        Task {
            do {
                guard let store else {
                    return
                }
                let session = runningSession?.id == id ? runningSession : try await store.loadSession(id: id)
                rememberSessionDraft()
                activeSession = session
                restoreSessionDraft()
                selectedSkillIDs = Set(activeSession?.selectedSkillIDs ?? [])
                if runningSession?.id != id {
                    sessionConfiguration = .empty
                    connectionState = .disconnected
                }
                try await store.setActiveSession(id: id)
                connectIfNeeded()
            } catch {
                notificationSessionID = nil
                statusMessage = "This agent session is no longer available."
                notifications.post(
                    .init(
                        source: .agent,
                        importance: .warning,
                        title: "Session unavailable",
                        detail: "The session may have been deleted.",
                        projectName: project?.name,
                        requestsSystemDelivery: false
                    )
                )
            }
        }
    }

    func toggleSkill(_ skill: EditorAgentSkill) {
        if selectedSkillIDs.contains(skill.id) {
            selectedSkillIDs.remove(skill.id)
        } else {
            selectedSkillIDs.insert(skill.id)
        }
        activeSession?.selectedSkillIDs = Array(selectedSkillIDs).sorted()
        Task {
            await saveActiveSession()
        }
    }

    func makeFileAttachment(at url: URL) -> EditorAgentAttachment? {
        projectURL.map { EditorAgentAttachmentContext.attachment(forFileAt: url, projectURL: $0, fileManager: fileManager) }
    }

    func attachFile(at url: URL) {
        guard let attachment = makeFileAttachment(at: url) else {
            return
        }
        guard pendingAttachments.contains(where: { $0.absolutePath == attachment.absolutePath }) == false else {
            return
        }
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            insertInline(.attachment(attachment))
            return
        }
        pendingAttachments.append(attachment)
    }

    func removeAttachment(id: String) {
        pendingAttachments.removeAll { $0.id == id }
    }

    func contextFiles(matching query: String, limit: Int = 40) -> [EditorAgentProjectFileSearch.Entry] {
        guard let projectURL else {
            return []
        }
        return
            EditorAgentProjectFileSearch.search(
                projectURL: projectURL,
                query: query,
                limit: limit,
                fileManager: fileManager
            )
            .filter { !$0.isDirectory }
    }

    func attachProjectFile(_ entry: EditorAgentProjectFileSearch.Entry) {
        guard let projectURL, !entry.isDirectory else {
            return
        }
        attachFile(at: projectURL.appendingPathComponent(entry.path, isDirectory: false))
    }

    func presentContextFilePicker(onComplete: (() -> Void)? = nil) {
        let sessionID = activeSessionID
        let insertion = promptInsertionRange
        ProjectOpenPicker.presentAgentContextPicker { [weak self] result in
            guard let self else {
                return
            }
            defer { onComplete?() }
            switch result {
            case let .selected(urls):
                self.attachPickedFiles(urls, to: sessionID, at: insertion)
            case .cancelled:
                break
            case let .unavailable(message):
                self.statusMessage = message
            }
        }
    }

    func resolvePermission(requestID: String, optionID: String?) {
        if let id = permissionActivityIDs.removeValue(forKey: requestID), !permissionActivityIDs.values.contains(id) {
            notifications.activities.resume(id)
        }
        Task {
            await service.resolvePermission(requestID: requestID, optionID: optionID)
        }
    }

    func updatePromptCaret(_ position: TextEditorSourcePosition, text: String) {
        promptCaretOffset = Self.promptOffset(at: position, in: text)
        updateAutocomplete()
    }

    func moveCompletionSelection(_ delta: Int) -> Bool {
        guard !autocompleteSuggestions.isEmpty else {
            return false
        }
        selectedCompletionIndex = (selectedCompletionIndex + delta + autocompleteSuggestions.count) % autocompleteSuggestions.count
        return true
    }

    func submitPromptFromKeyboard(attachingFile: Bool = false) -> Bool {
        if isDictating {
            return true
        }
        if acceptCompletion(attachingFile: attachingFile) {
            return true
        }
        if canSend {
            sendPrompt()
        }
        return true
    }

    func acceptCompletion(attachingFile: Bool = false) -> Bool {
        guard autocompleteSuggestions.indices.contains(selectedCompletionIndex) else {
            return false
        }
        insertAutocomplete(autocompleteSuggestions[selectedCompletionIndex], attachingFile: attachingFile)
        return true
    }

    func insertAutocomplete(_ entry: EditorAgentCompletion, attachingFile: Bool = false) {
        let commandText = inlineDraft.commandText(prompt)
        guard let token = EditorAgentCompletionToken.current(in: commandText, cursorOffset: promptCaretOffset) else {
            return
        }
        let start = commandText.distance(from: commandText.startIndex, to: token.range.lowerBound)
        let end = commandText.distance(from: commandText.startIndex, to: token.range.upperBound)
        let range = prompt.index(prompt.startIndex, offsetBy: start)..<prompt.index(prompt.startIndex, offsetBy: end)
        let replacement: String
        switch entry {
        case let .file(file):
            if attachingFile, !file.isDirectory,
                let url = projectURL?.appendingPathComponent(file.path, isDirectory: false),
                let attachment = makeFileAttachment(at: url) {
                insertInline(.attachment(attachment), replacing: start..<end)
                Task { @MainActor in focusCompletionPrompt() }
                return
            } else {
                replacement = "@" + EditorAgentPathTokens.escapedTokenValue(file.path) + " "
            }
        case let .skill(skill):
            let needsQualifier = token.marker == "@" || currentSessionConfiguration.commands.contains { $0.name == skill.id }
            replacement = String(token.marker) + (needsQualifier ? "skill:" : "") + EditorAgentPathTokens.escapedTokenValue(skill.id) + " "
        case let .command(command):
            replacement = "/" + command.name + " "
        }
        let prefix = String(prompt[..<range.lowerBound])
        prompt.replaceSubrange(range, with: replacement)
        promptCaretOffset = prefix.count + replacement.count
        let beforeCaret = prefix + replacement
        let lines = beforeCaret.split(separator: "\n", omittingEmptySubsequences: false)
        let position = TextEditorSourcePosition(line: lines.count - 1, column: lines.last?.count ?? 0)
        promptCompletionFocus = TextEditorSourceRange(start: position, end: position)
        autocompleteSuggestions = []
        Task { @MainActor in
            focusCompletionPrompt()
        }
    }

    func dismissCompletions() {
        autocompleteSuggestions = []
        selectedCompletionIndex = 0
    }

    func focusCompletionPrompt() {
        guard let window = UIWindowManager.shared?.activeWindow else {
            return
        }
        for container in window.uiInspectableContainers() {
            guard let prompt = try? container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt")) else {
                continue
            }
            let point = Point(prompt.absoluteFrame.minX + 12, prompt.absoluteFrame.minY + 12)
            guard let hit = container.uiHitTest(at: point)?.node else {
                continue
            }
            if (try? container.uiFocusNode(matching: .runtimeID(hit.runtimeId))) != nil {
                return
            }
        }
    }

    var a2uiOwnerIdentity: String? {
        let target = settings.configuration.target
        return target.command == EditorCloudAgentRouter.command ? workflowOwnerIdentity : target.sessionIdentity
    }

    private var workflowOwnerIdentity: String {
        let target = settings.configuration.target.sessionIdentity ?? ""
        let account = EditorCloudAccount.shared
        return [target, account.server, account.accountID ?? "signedout"].joined(separator: ":")
    }

    var activeWorkflowGoal: EditorAgentWorkflowRecord? {
        EditorAgentWorkflowRecord.pinnedGoal(in: activeSession?.events ?? [])
    }

    var activeGuidedPlay: EditorAgentWorkflowRecord? {
        guard let session = activeSession, let projectURL,
            let play = EditorAgentWorkspaceMCPTools.shared.chatPlayIdentity(project: projectURL)
        else { return nil }
        return session.events.reversed().compactMap(\.workflow).first {
            $0.status == .running && $0.manualPlayActive == true
                && workflowActions.ownsPlay($0.id, identity: play)
                && $0.belongs(to: projectURL, session: session.id, agent: workflowOwnerIdentity)
        }
    }

    var workflowPresentation: EditorAgentWorkflowPresentation {
        .init(
            compact: EditorStudioToolsPlatform.usesTouchLayout,
            isEnabled: !isSending && !isSubmittingA2UI,
            canRunScenario: canRunWorkflowScenario,
            perform: performWorkflowAction
        )
    }

    private var canRunWorkflowScenario: Bool {
        !EditorStudioToolsPlatform.usesTouchLayout && projectConfig?.build.system.isAdaScript == true
    }

    private func performWorkflowAction(_ id: String, _ action: EditorAgentWorkflowAction) {
        guard let session = activeSession, let projectURL else {
            return
        }
        let sessionID = session.id
        let identity = workflowOwnerIdentity
        func current(_ id: String) -> EditorAgentWorkflowRecord? {
            guard activeSession?.id == sessionID, workspaceOwns(projectURL), workflowOwnerIdentity == identity else {
                return nil
            }
            let events = activeSession?.events ?? []
            guard let record = events.first(where: { $0.id == id })?.workflow else {
                return nil
            }
            if record.proposal.kind == .goal,
                events.last(where: { $0.workflow?.proposal.kind == .goal })?.id != id {
                return nil
            }
            return record
        }
        let host = EditorAgentWorkflowHost(
            project: projectURL,
            sessionID: sessionID,
            agentIdentity: identity,
            current: current,
            replace: { [weak self] record in
                guard let self, current(record.id) != nil else {
                    return
                }
                self.appendEvent(.init(id: record.id, kind: .workflow, workflow: record))
                Task { [weak self] in
                    guard let self, self.activeSession?.id == sessionID else {
                        return
                    }
                    await self.saveActiveSession()
                }
            },
            isAvailable: { [weak self] in
                guard let self else {
                    return false
                }
                return !self.isSending && !self.isSubmittingA2UI
            },
            send: { [weak self] record, prompt, mode in
                Task { [weak self] in
                    guard let self, self.activeSession?.id == sessionID, self.workspaceOwns(projectURL),
                        self.workflowOwnerIdentity == identity
                    else { return }
                    await self.sendPromptAsync(workflowTurn: .init(recordID: record.id, prompt: prompt, mode: mode, record: record))
                }
            },
            play: { try EditorAgentWorkspaceMCPTools.shared.startChatPlay(project: projectURL) },
            currentPlayIdentity: { EditorAgentWorkspaceMCPTools.shared.chatPlayIdentity(project: projectURL) },
            runScenario: canRunWorkflowScenario
                ? { try await EditorAgentWorkspaceMCPTools.shared.runChatScenario($0, project: projectURL) } : nil,
            onImport: { [weak self] paths in paths.forEach { self?.onProjectFileChanged($0) } }
        )
        workflowActions.perform(action, id: id, host: host)
    }

    private func workspaceOwns(_ root: URL) -> Bool {
        projectURL?.resolvingSymlinksInPath().standardizedFileURL == root.resolvingSymlinksInPath().standardizedFileURL
    }

    private func finishWorkflow(
        _ turn: EditorAgentWorkflowTurn?, status: EditorAgentWorkflowRecord.Status, project: URL, sessionID: String, activityID: String
    ) {
        guard let turn, turn.mode == .build,
            var record = runningSession?.events.first(where: { $0.id == turn.recordID })?.workflow
        else { return }
        record.status = status
        record.error = status == .blocked ? "The build outcome needs verification. Review Ada’s reply and resume the plan." : nil
        record.revision = EditorAgentWorkflowRecord.savedRevision(project)
        receiveRunEvent(.init(id: record.id, kind: .workflow, workflow: record), sessionID: sessionID, activityID: activityID)
    }

    func sendPromptAsync(a2uiSubmission: EditorAgentA2UISubmission? = nil, workflowTurn: EditorAgentWorkflowTurn? = nil) async {
        guard !isSending else {
            return
        }
        if isDictating {
            guard a2uiSubmission != nil else {
                return
            }
            cancelDictation()
        }
        guard
            var session = activeSession,
            let projectConfig,
            let projectURL
        else {
            statusMessage = "No active agent session."
            return
        }

        if let submission = a2uiSubmission {
            guard submission.sessionID == session.id, submission.agentIdentity == a2uiOwnerIdentity else {
                return
            }
        }
        session.a2uiSurfaces = a2ui.restoreIfNeeded(session).persistedRecords
        connectionSettings = projectConfig.ai.agent
        refreshSkills()
        if session.agentTargetIdentity != a2uiOwnerIdentity {
            session.upstreamSessionID = nil
        }
        session.agentTargetIdentity = a2uiOwnerIdentity
        let fromComposer = a2uiSubmission == nil && workflowTurn == nil
        let preparedPrompt = workflowTurn?.modelPrompt ?? a2uiSubmission?.summary ?? inlineDraft.plainText(prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        let commandText = fromComposer ? inlineDraft.commandText(prompt).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let inlineItems = fromComposer ? inlineDraft.orderedItems(in: prompt) : []
        unpersistedSuggestionSessions.insert(session.id)
        let invokedSkills = skillsInvokedByPrompt(commandText)
        let visibleRequestSkills = uniqueSkills(selectedSkills + invokedSkills)
        let coreSkills = availableSkills.filter { $0.id == "ada-project-orientation" }
        let requestSkills = uniqueSkills(coreSkills + visibleRequestSkills)
        let requestPrompt = promptRemovingSkillSlashCommand(preparedPrompt, invokedSkills: invokedSkills)

        let tokenAttachments = EditorAgentPathTokens.attachmentPaths(in: commandText)
            .compactMap { path -> EditorAgentAttachment? in
                guard !path.hasPrefix("skill:") else {
                    return nil
                }
                let url = projectURL.appendingPathComponent(path).standardizedFileURL
                guard fileManager.fileExists(atPath: url.path) else {
                    return nil
                }
                return EditorAgentAttachmentContext.attachment(forFileAt: url, projectURL: projectURL, fileManager: fileManager)
            }
        let attachmentsToSend = fromComposer ? uniqueAttachments(pendingAttachments + inlineItems.compactMap(\.file) + tokenAttachments) : []
        let annotationsToSend = fromComposer ? sceneAnnotations.items : []

        let userSegments =
            [
                EditorAgentMessageSegment(kind: .text, text: workflowTurn?.summary ?? preparedPrompt)
            ]
            + attachmentsToSend.map {
                EditorAgentMessageSegment(kind: .attachment, attachment: $0)
            }
            + visibleRequestSkills.map {
                EditorAgentMessageSegment(kind: .skill, skill: $0)
            }

        session.events.append(
            EditorAgentEvent(
                kind: .message,
                message: EditorAgentMessage(role: .user, segments: userSegments, sceneAnnotations: annotationsToSend.isEmpty ? nil : annotationsToSend)
            )
        )
        session.attachments.append(contentsOf: attachmentsToSend)
        session.selectedSkillIDs = Array(selectedSkillIDs).sorted()
        session.updatedAt = Date()
        activeSession = session
        if fromComposer {
            prompt = ""
            autocompleteSuggestions = []
            pendingAttachments = []
            inlineDraft = EditorAgentInlineDraft()
            promptSelection = nil
            sceneAnnotations.consume()
        }
        let attachments = attachmentsToSend
        let codeSelectionToSend = fromComposer ? inlineItems.compactMap(\.code).last ?? codeSelection : nil
        let sceneContextsToSend = inlineItems.compactMap(\.scene)
        let sceneContextToSend = AdaEngineStyleLayoutSpec.usesCompactWorkspace ? sceneContextsToSend.last : sceneContext
        if fromComposer { codeSelection = nil }
        runningSession = session
        runningSessionID = session.id
        isSending = true
        connectionState = .connecting
        await saveActiveSession()
        let ui = a2ui.restoreIfNeeded(session)
        ui.beginRun(agentIdentity: session.agentTargetIdentity)
        let sessionID = session.id
        let activityID = notifications.activities.begin(
            .init(
                source: .agent,
                title: sessionConfiguration.agentName ?? "Agent",
                projectName: project?.name,
                action: .init(title: "Open chat", destination: .chat, projectID: project?.id, sessionID: sessionID)
            ),
            cancel: { [weak self] in
                guard let self else {
                    return
                }
                Task { await self.service.cancel(sessionID: sessionID) }
            }
        )
        runningActivityID = activityID
        lastActivityID = activityID
        runEventBatcher = EditorAgentEventBatcher { [weak self] event in
            self?.applyRunEvent(event, sessionID: sessionID, activityID: activityID)
        }

        do {
            connectionState = .running
            let result = try await service.send(
                EditorAgentRunRequest(
                    project: projectConfig,
                    projectURL: projectURL,
                    session: session,
                    mode: workflowTurn?.mode ?? mode,
                    prompt: requestPrompt,
                    attachments: attachments,
                    sceneContext: sceneContextToSend,
                    codeSelection: codeSelectionToSend,
                    skills: requestSkills,
                    availableSkills: availableSkills,
                    a2uiAction: a2uiSubmission?.event,
                    a2uiFeedback: Array(ui.eventErrors.values.sorted().prefix(4)),
                    a2uiEnabled: true,
                    sceneAnnotations: annotationsToSend,
                    sceneContexts: sceneContextsToSend,
                    usesManagedCodex: EditorAgentAuthoringMCPTools.desktopAgentProvider(self) == .codex,
                    workflowOwnerIdentity: workflowOwnerIdentity,
                    workflowGoalID: workflowTurn?.mode == .build ? workflowTurn?.recordID : nil
                ),
                onEvent: { [weak self] event in
                    await MainActor.run {
                        self?.receiveRunEvent(event, sessionID: sessionID, activityID: activityID)
                    }
                },
                onProjectFileChanged: { [weak self] relativePath in
                    await MainActor.run {
                        self?.onProjectFileChanged(relativePath)
                    }
                }
            )
            runningSession?.upstreamSessionID = result.upstreamSessionID
            if activeSession?.id == sessionID {
                activeSession?.upstreamSessionID = result.upstreamSessionID
                sessionConfiguration = result.configuration
                connectionState = .ready(result.configuration.agentName)
            }
            let cancelled = !notifications.activities.active.contains { $0.id == activityID } || result.stopReason == "cancelled"
            receiveRunEvent(
                EditorAgentEvent(kind: .runStatus, title: cancelled ? "Interrupted" : "Done", details: result.stopReason),
                sessionID: sessionID,
                activityID: activityID
            )
            let goalStatus: EditorAgentWorkflowRecord.Status = cancelled ? .interrupted : (result.workflowBuildVerified ? .completed : .blocked)
            finishWorkflow(workflowTurn, status: goalStatus, project: projectURL, sessionID: sessionID, activityID: activityID)
            ui.finishRun(cancelled: cancelled, submission: a2uiSubmission)
            notifications.activities.finish(activityID, state: cancelled ? .cancelled : .completed)
        } catch {
            let cancelled = !notifications.activities.active.contains { $0.id == activityID } || error is CancellationError
            receiveRunEvent(
                EditorAgentEvent(
                    kind: .error,
                    title: cancelled ? "Interrupted" : "Agent failed",
                    details: error.localizedDescription,
                    isSuccessful: false
                ),
                sessionID: sessionID,
                activityID: activityID
            )
            finishWorkflow(workflowTurn, status: cancelled ? .interrupted : .blocked, project: projectURL, sessionID: sessionID, activityID: activityID)
            ui.finishRun(cancelled: cancelled, failed: !cancelled, submission: a2uiSubmission)
            notifications.activities.finish(activityID, state: cancelled ? .cancelled : .failed, detail: error.localizedDescription)
            if activeSession?.id == sessionID {
                connectionState = cancelled ? .disconnected : .failed(error.localizedDescription)
            }
        }
        if let store, let runningSession {
            do {
                try await store.saveSession(runningSession, makeActive: activeSession?.id == sessionID)
                unpersistedSuggestionSessions.remove(sessionID)
                sessions = try await store.listSessions()
            } catch { statusMessage = error.localizedDescription }
        }
        runningSession = nil
        runEventBatcher = nil
        runningSessionID = nil
        runningActivityID = nil
        permissionActivityIDs = permissionActivityIDs.filter { $0.value != activityID }
        isSending = false
        if activeSession?.id != sessionID, isPanelVisible { connectIfNeeded() }
    }

    private func receiveRunEvent(_ event: EditorAgentEvent, sessionID: String, activityID: String) {
        guard runningSession?.id == sessionID, runningActivityID == activityID else {
            return
        }
        runEventBatcher?.receive(event)
    }

    private func applyRunEvent(_ event: EditorAgentEvent, sessionID: String, activityID: String) {
        guard runningSession?.id == sessionID, runningActivityID == activityID else {
            return
        }
        if let permission = event.permission {
            if permission.state == .pending {
                permissionActivityIDs[permission.id] = activityID
                notifications.activities.needsAttention(activityID, detail: permission.summary, eventID: "\(activityID):permission:\(permission.id)")
            } else {
                permissionActivityIDs.removeValue(forKey: permission.id)
                if !permissionActivityIDs.values.contains(activityID) {
                    notifications.activities.resume(activityID)
                }
            }
        } else if let tool = event.toolCall {
            notifications.activities.update(activityID, detail: tool.title)
        } else if event.kind == .runStatus, let title = event.title {
            notifications.activities.update(activityID, detail: title)
        }
        if activeSession?.id == sessionID {
            appendEvent(event)
            runningSession = activeSession
        } else if event.configuration == nil, var session = runningSession {
            EditorAgentEventReducer.upsert(event, into: &session.events)
            session.updatedAt = Date()
            runningSession = session
            if let merged = session.events.first(where: { $0.id == event.id }) { a2ui.sessions[sessionID]?.receive(merged) }
        }
    }

    private func connectAsync() async {
        guard
            let session = activeSession,
            let projectConfig,
            let projectURL
        else {
            statusMessage = "No active agent session."
            return
        }

        connectionSettings = projectConfig.ai.agent
        refreshSkills()
        connectionState = .connecting
        do {
            let configuration = try await service.connect(
                EditorAgentRunRequest(
                    project: projectConfig,
                    projectURL: projectURL,
                    session: session,
                    mode: mode,
                    prompt: "",
                    attachments: [],
                    sceneContext: nil,
                    codeSelection: nil,
                    skills: [],
                    availableSkills: availableSkills,
                    usesManagedCodex: EditorAgentAuthoringMCPTools.desktopAgentProvider(self) == .codex
                ),
                onEvent: { [weak self] event in
                    await MainActor.run {
                        if event.configuration != nil {
                            self?.appendEvent(event)
                        }
                    }
                },
                onProjectFileChanged: { [weak self] relativePath in
                    await MainActor.run {
                        self?.onProjectFileChanged(relativePath)
                    }
                }
            )
            guard activeSession?.id == session.id, connectionSettings == settings.configuration else {
                return
            }
            sessionConfiguration = configuration
            connectionState = .ready(configuration.agentName)
        } catch {
            guard activeSession?.id == session.id, connectionSettings == settings.configuration else {
                return
            }
            statusMessage = error.localizedDescription
            connectionState = .failed(error.localizedDescription)
            notifications.post(
                .init(
                    source: .agent,
                    importance: .error,
                    title: "Agent connection failed",
                    detail: error.localizedDescription,
                    projectName: project?.name,
                    actions: [.init(title: "Agent settings", destination: .agentSettings, projectID: project?.id)]
                )
            )
        }
    }

    private func refreshSkills() {
        guard let projectURL else {
            return
        }
        availableSkills = EditorAgentSkillStore.discoverSkills(
            projectURL: projectURL,
            directories: settings.configuration.skillsDirectories,
            fileManager: fileManager
        )
    }

    private func appendEvent(_ event: EditorAgentEvent) {
        if let configuration = event.configuration {
            sessionConfiguration = configuration
            updateAutocomplete()
            return
        }
        guard var session = activeSession else {
            return
        }

        EditorAgentEventReducer.upsert(event, into: &session.events)

        session.updatedAt = Date()
        if let userText = session.events.first(where: { $0.message?.role == .user })?.message?.segments.first?.text {
            session.title = String(userText.prefix(48)).nilIfEmpty ?? session.title
        }
        activeSession = session
        if let merged = session.events.first(where: { $0.id == event.id }) { a2ui.restoreIfNeeded(session).receive(merged) }
    }

    private func saveActiveSession() async {
        guard let store, var activeSession else {
            return
        }
        activeSession.a2uiSurfaces = a2ui.restoreIfNeeded(activeSession).persistedRecords
        do {
            try await store.saveSession(activeSession, makeActive: true)
            sessions = try await store.listSessions()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func updateAutocomplete() {
        defer { refreshPromptSuggestions() }
        guard let token = EditorAgentCompletionToken.current(in: inlineDraft.commandText(prompt), cursorOffset: promptCaretOffset) else {
            autocompleteSuggestions = []
            selectedCompletionIndex = 0
            return
        }
        var results =
            availableSkills.filter {
                $0.userInvocable && (token.matches($0.id) || token.matches($0.name) || token.matches($0.description ?? ""))
            }
            .map(EditorAgentCompletion.skill)
        if token.marker == "/", !token.query.hasPrefix("skill:") {
            results += currentSessionConfiguration.commands
                .filter {
                    token.matches($0.name) || token.matches($0.description)
                }
                .map(EditorAgentCompletion.command)
        } else if token.marker == "@", !token.query.hasPrefix("skill:"), let projectURL {
            results += EditorAgentProjectFileSearch.search(projectURL: projectURL, query: token.query, limit: 8, fileManager: fileManager)
                .map(EditorAgentCompletion.file)
        }
        let query = token.query.lowercased()
        func rank(_ entry: EditorAgentCompletion) -> Int {
            let title = entry.title.lowercased()
            return title == query ? 0 : title.hasPrefix(query) ? 1 : 2
        }
        let sorted = results.sorted {
            rank($0) == rank($1) ? $0.id.localizedStandardCompare($1.id) == .orderedAscending : rank($0) < rank($1)
        }
        let updated = Array(sorted.prefix(12))
        if autocompleteSuggestions != updated {
            selectedCompletionIndex = 0
        }
        autocompleteSuggestions = updated
    }

    private func skillsInvokedByPrompt(_ prompt: String) -> [EditorAgentSkill] {
        let slashName = prompt.hasPrefix("/") ? String(prompt.dropFirst().prefix { !$0.isWhitespace }) : ""
        let explicitSlash = slashName.hasPrefix("skill:")
        let slashID = explicitSlash ? String(slashName.dropFirst(6)) : slashName
        let isAgentCommand = !explicitSlash && currentSessionConfiguration.commands.contains { $0.name == slashID }
        let mentions = Set(
            EditorAgentPathTokens.attachmentPaths(in: prompt)
                .compactMap { token -> String? in
                    token.hasPrefix("skill:") ? String(token.dropFirst(6)) : nil
                }
        )
        return availableSkills.filter {
            $0.userInvocable && (mentions.contains($0.id) || (!isAgentCommand && ($0.id == slashID || $0.name == slashID)))
        }
    }

    private func promptRemovingSkillSlashCommand(_ prompt: String, invokedSkills: [EditorAgentSkill]) -> String {
        guard
            prompt.hasPrefix("/"), let first = prompt.split(whereSeparator: \.isWhitespace).first,
            invokedSkills.contains(where: { ["/" + $0.id, "/" + $0.name, "/skill:" + $0.id].contains(String(first)) })
        else {
            return prompt
        }
        return String(prompt.dropFirst(first.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func uniqueAttachments(_ attachments: [EditorAgentAttachment]) -> [EditorAgentAttachment] {
        var seen = Set<String>()
        var result: [EditorAgentAttachment] = []
        for attachment in attachments where !seen.contains(attachment.absolutePath) {
            seen.insert(attachment.absolutePath)
            result.append(attachment)
        }
        return result
    }

    private func uniqueSkills(_ skills: [EditorAgentSkill]) -> [EditorAgentSkill] {
        var seen = Set<String>()
        return skills.filter { seen.insert($0.id).inserted }
    }
}

enum EditorAgentEventReducer {
    static func upsert(_ event: EditorAgentEvent, into events: inout [EditorAgentEvent]) {
        guard let index = events.firstIndex(where: { $0.id == event.id }) else {
            events.append(event)
            return
        }

        if event.isDelta == true,
            var existingMessage = events[index].message,
            let deltaMessage = event.message,
            let deltaSegment = deltaMessage.segments.first,
            let segmentIndex = existingMessage.segments.firstIndex(where: { $0.kind == deltaSegment.kind }) {
            let existingText = existingMessage.segments[segmentIndex].text ?? ""
            existingMessage.segments[segmentIndex].text = existingText + (deltaSegment.text ?? "")
            events[index].message = existingMessage
            events[index].createdAt = event.createdAt
            return
        }

        if let incomingTool = event.toolCall, var currentTool = events[index].toolCall {
            if incomingTool.title != "Tool call" {
                currentTool.title = incomingTool.title
            }
            if incomingTool.kind != "other" {
                currentTool.kind = incomingTool.kind
            }
            currentTool.status = incomingTool.status ?? currentTool.status
            if !incomingTool.content.isEmpty {
                currentTool.content = incomingTool.content
            }
            if !incomingTool.locations.isEmpty {
                currentTool.locations = incomingTool.locations
            }
            var merged = event
            merged.toolCall = currentTool
            merged.title = currentTool.title
            events[index] = merged
            return
        }

        events[index] = event
    }
}
