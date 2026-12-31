@_spi(AdaEngine) import AdaEngine

enum EditorAgentChatPresentation {
    case sidebar
    case workspace
}

@MainActor
private final class EditorAgentCompletionAnchor {
    var rect: Rect?
}

private struct EditorAgentCompletionUpdate: Equatable {
    let caret: Rect
    let canSend: Bool
}

struct EditorAgentSidebar: View {
    let viewModel: EditorAgentViewModel
    var onOpenCatalog: (() -> Void)?
    var presentation: EditorAgentChatPresentation = .sidebar
    var onOpenChangedFile: ((String) -> Void)?
    var showsSessionHistory = true

    #if os(iOS) && canImport(CTinyASR)
    @State private var showsPadVoice = false
    #endif
    @State private var showsContextPicker = false
    @State private var contextSearchText = ""
    @State private var completionAnchor = EditorAgentCompletionAnchor()
    @State private var completionUpdate: EditorAgentCompletionUpdate?
    @State private var promptFocusRequest: UInt64 = 0
    @State private var transcriptJump: EditorAgentTranscriptJump?
    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                EditorAgentConversationHeader(model: viewModel, showsHistory: showsSessionHistory, onOpenCatalog: onOpenCatalog)
            } else {
                agentHeader
                conversationToolbar
            }
            if presentation == .workspace {
                conversation
                    .frame(maxWidth: compact ? .infinity : Self.maximumContentWidth)
                    .accessibilityIdentifier("AdaEditor.Agent.ContentColumn")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                conversation
            }
        }
        .background(
            RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                .fill(theme.editorColors.surfaceElevated)
        )
        .modifier(EditorPanelClip(cornerRadius: metrics.panelsRoundedCorner))
        .overlay {
            adaEditorPanelBorder(theme: theme, cornerRadius: metrics.panelsRoundedCorner)
        }
        #if os(iOS) && canImport(CTinyASR)
        .fullScreenCover(isPresented: $showsPadVoice, transition: .opacity) {
            MobileEditorVoicePanel(
                text: Binding(get: { viewModel.prompt }, set: { viewModel.prompt = $0 }),
                events: viewModel.activeSession?.events ?? [],
                isAgentRunning: viewModel.isSending,
                agentStatus: viewModel.statusMessage,
                agentActivity: viewModel.activityState,
                draftID: { (viewModel.projectURL?.path ?? "") + "/" + (viewModel.activeSessionID ?? "") },
                submit: {
                    guard viewModel.canSend, viewModel.activeSession != nil, viewModel.projectURL != nil else {
                        return false
                    }
                    viewModel.sendPrompt()
                    return true
                },
                openKeyboard: {
                    showsPadVoice = false
                    promptFocusRequest &+= 1
                }
            )
            .mobileEditorSafeAreaContent()
        }
        #endif
        .onAppear { viewModel.panelDidAppear() }
        .onDisappear { viewModel.panelDidDisappear() }
        .onChange(of: viewModel.isDictating) { _, active in
            if active { showsContextPicker = false }
        }
        .onChange(of: viewModel.activeSessionID) { _, _ in
            #if os(iOS) && canImport(CTinyASR)
            showsPadVoice = false
            #endif
            showsContextPicker = false
            contextSearchText = ""
        }
        .onChange(of: EditorLocalization.shared.language) { _, _ in
            viewModel.refreshPromptSuggestions()
        }
    }

    static let maximumContentWidth: Float = 800

    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }
    private var isDocked: Bool { viewModel.transcript.userID != nil }
    private var fillsEmptyDraft: Bool { !viewModel.hasActiveSessionEvents }

    @ViewBuilder
    private var conversation: some View {
        if compact {
            GeometryReader { geometry in
                EditorAgentConversationLayout(isDocked: isDocked, fillsDraft: fillsEmptyDraft) {
                    desktopTranscript
                    desktopDraft(maximumEditorHeight: min(320, max(EditorAgentPromptEditor.minimumDesktopHeight, geometry.size.height - 176)))
                    composerControls
                        .background(theme.editorColors.surface)
                        .overlay(anchor: .top) {
                            RectangleShape().fill(theme.editorColors.border).frame(height: 1).allowsHitTesting(false)
                        }
                }
                .overlay(anchor: .topLeading) {
                    if !viewModel.autocompleteSuggestions.isEmpty, let caret = completionAnchor.rect ?? completionUpdate?.caret {
                        let frame = EditorAgentCompletionLayout.frame(
                            caret: caret,
                            panel: geometry.frame(in: .global),
                            entryCount: viewModel.autocompleteSuggestions.count
                        )
                        if frame.height > 0 {
                            EditorAgentCompletionList(model: viewModel, compact: true) { promptFocusRequest &+= 1 }
                                .frame(width: frame.width, height: frame.height)
                                .offset(x: frame.minX, y: frame.minY)
                        }
                    } else if showsContextPicker {
                        let listHeight = min(150, max(24, geometry.size.height - EditorAgentConversationLayout.footerHeight - 84))
                        let height = listHeight + 76 + (viewModel.sceneContext == nil ? 0 : 30)
                        contextPicker(listHeight: listHeight)
                            .frame(width: min(320, max(0, geometry.size.width - 12)), height: height)
                            .offset(x: 6, y: max(0, geometry.size.height - EditorAgentConversationLayout.footerHeight - height - 4))
                    }
                }
            }
        } else {
            chatContent
        }
    }

    private var desktopTranscript: some View {
        VStack(alignment: .leading, spacing: 0) {
            if viewModel.hasActiveSessionEvents {
                configuredTranscript(compactMessages: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = viewModel.statusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(2)
                    .padding(8)
                    .accessibilityIdentifier("AdaEditor.Agent.StatusMessage")
            }
            if let goal = viewModel.activeWorkflowGoal {
                EditorAgentWorkflowGoalStrip(record: goal) { transcriptJump = .init(eventID: goal.id) }
            }
            if presentation == .workspace, let onOpenChangedFile {
                EditorAgentLiveChangesSummary(viewModel: viewModel, onOpenFile: onOpenChangedFile)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }

    private func desktopDraft(maximumEditorHeight: Float) -> some View {
        EditorAgentDesktopDraft(
            viewModel: viewModel,
            isDocked: isDocked,
            fillsAvailableHeight: fillsEmptyDraft,
            onCaret: updateCompletionCaret,
            maximumEditorHeight: maximumEditorHeight,
            focusRequest: promptFocusRequest
        )
    }

    private func updateCompletionCaret(_ caret: Rect) {
        completionAnchor.rect = caret
        let update = EditorAgentCompletionUpdate(caret: caret, canSend: viewModel.canSend)
        // A visible list follows the caret, and the footer refreshes when Send changes.
        guard completionUpdate?.canSend != update.canSend || !viewModel.autocompleteSuggestions.isEmpty,
            completionUpdate != update else {
            return
        }
        completionUpdate = update
    }

    private var chatContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            transcript
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if presentation == .workspace, viewModel.hasActiveSessionEvents, let message = viewModel.statusMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(3)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("AdaEditor.Agent.StatusMessage")
            }
            if presentation == .workspace, let onOpenChangedFile {
                EditorAgentLiveChangesSummary(viewModel: viewModel, onOpenFile: onOpenChangedFile)
            }
            if let goal = viewModel.activeWorkflowGoal {
                EditorAgentWorkflowGoalStrip(record: goal) { transcriptJump = .init(eventID: goal.id) }
            }
            composer
                .padding(.bottom, presentation == .workspace ? 12 : 0)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private var agentHeader: some View {
        let connection = viewModel.settings.configuration.enabled ? viewModel.currentConnectionState.title : L10n.text("Choose an agent")
        return HStack(spacing: 8) {
            Text(presentation == .workspace ? (viewModel.activeSessionTitle ?? L10n.text("New session")) : viewModel.projectName)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(theme.editorColors.text)
                .lineLimit(1)
            if viewModel.currentConnectionState == .connecting || viewModel.isConnectingCatalogAgent {
                EditorFlipLoadingIndicator(size: 12, color: theme.editorColors.blue)
                    .accessibilityIdentifier("AdaEditor.Agent.ConnectionFlip")
            }
            Text(viewModel.isSending
                ? (viewModel.runningSessionID == viewModel.activeSessionID ? L10n.text("Working") : L10n.text("Another session is running"))
                : viewModel.isConnectingCatalogAgent ? L10n.text("Connecting") : connection)
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(1)
            Spacer()
            if let onOpenCatalog {
                Button(action: onOpenCatalog) {
                    Text("\u{E8B8}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.muted)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Agent.OpenCatalog")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaEditor.Agent.Header")
    }

    private var conversationToolbar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(viewModel.sessions, id: \.id) { session in
                        sessionButton(session)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            if case .failed = viewModel.currentConnectionState {
                Button(L10n.text("Retry"), action: viewModel.connect)
                    .font(.system(size: 12))
                    .disabled(viewModel.isSending)
                    .accessibilityIdentifier("AdaEditor.Agent.Retry")
            }
            Button(action: {
                Task {
                    do {
                        try await viewModel.createSession()
                    } catch {
                        viewModel.statusMessage = error.localizedDescription
                    }
                }
            }) {
                Text("\u{E145}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 18))
                    .foregroundColor(theme.editorColors.text)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(DefaultButtonStyle())
            .accessibilityIdentifier("AdaEditor.Agent.NewSession")
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: 38)
        .background(theme.editorColors.surface)
        .overlay {
            VStack(spacing: 0) {
                Spacer()
                RectangleShape().fill(theme.editorColors.border.opacity(0.55)).frame(height: 1)
            }
        }
        .accessibilityIdentifier("AdaEditor.Agent.ConversationToolbar")
    }

    private func sessionButton(_ session: EditorAgentSessionSummary) -> some View {
        let active = session.id == viewModel.activeSessionID
        return Button(action: { viewModel.selectSession(session) }) {
            Text(session.title)
                .font(.system(size: 13, weight: active ? .semibold : .regular))
                .foregroundColor(active ? theme.editorColors.text : theme.editorColors.muted)
                .lineLimit(1)
                .frame(maxWidth: presentation == .workspace ? 220 : nil)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(RoundedRectangleShape(cornerRadius: 7).fill(active ? theme.editorColors.blue.opacity(0.20) : theme.editorColors.background))
                .overlay { RoundedRectangleShape(cornerRadius: 7).stroke(active ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1) }
        }
        .buttonStyle(DefaultButtonStyle())
        .contextMenu {
            Button(L10n.text("Delete session")) { viewModel.deleteSession(session) }
        }
        .accessibilityIdentifier("AdaEditor.Agent.Session.\(session.id)")
    }

    private var configurationControls: some View {
        HStack(spacing: 4) {
            if !viewModel.currentSessionConfiguration.selectors.contains(where: { $0.category == .mode }) {
                configurationLabel(viewModel.mode.title)
                    .contextMenu(opensOnPrimaryAction: true) {
                        ForEach(EditorAgentChatMode.allCases, id: \.self) { mode in
                            Button(mode.title) { viewModel.mode = mode }
                        }
                    }
            }
            ForEach(viewModel.currentSessionConfiguration.selectors.filter { $0.category != .other }, id: \.id) { selector in
                configurationLabel(selectedChoiceName(in: selector))
                    .contextMenu(opensOnPrimaryAction: true) {
                        ForEach(selector.choices, id: \.id) { choice in
                            ContextMenuOption(choice.name, isSelected: choice.id == selector.currentValueID) {
                                viewModel.selectConfiguration(selectorID: selector.id, valueID: choice.id)
                            }
                        }
                    }
                    .disabled(viewModel.isSending)
                    .accessibilityIdentifier("AdaEditor.Agent.Selector.\(selector.category.rawValue)")
            }
            if !viewModel.currentSessionConfiguration.selectors.contains(where: { $0.category == .model }) {
                fallbackModelSelector
                    .accessibilityIdentifier("AdaEditor.Agent.Selector.model")
            }
        }
    }

    @ViewBuilder
    private var fallbackModelSelector: some View {
        switch viewModel.currentConnectionState {
        case .ready,
            .running:
            Text(L10n.text("Agent default"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.editorColors.muted)
                .padding(.horizontal, 7)
                .frame(height: 30)
        case .connecting:
            Text(L10n.text("Loading models…"))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
        case .disconnected,
            .failed:
            Text(L10n.text("Select model"))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
        }
    }

    private func configurationLabel(_ title: String) -> some View {
        HStack(spacing: 3) {
            Text(L10n.tr(title))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Text("\u{E5CF}")
                .font(AdaEditorMaterialSymbolFont.font(size: 15))
        }
        .foregroundColor(theme.editorColors.text)
        .padding(.horizontal, 7)
        .frame(height: 30)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func selectedChoiceName(in selector: EditorAgentConfigurationSelector) -> String {
        selector.choices.first { $0.id == selector.currentValueID }?.name ?? selector.name
    }

    @ViewBuilder
    private var transcript: some View {
        if viewModel.hasActiveSessionEvents {
            configuredTranscript()
        } else {
            ScrollView { emptyState.padding(10) }
        }
    }

    private func configuredTranscript(compactMessages: Bool = false) -> some View {
        var transcript = EditorAgentTranscript(viewModel: viewModel, compactMessages: compactMessages)
        transcript.jump = transcriptJump
        return transcript
    }

    @ViewBuilder
    private func contextPicker(listHeight: Float = 150) -> some View {
        if showsContextPicker {
            VStack(alignment: .leading, spacing: 6) {
                TextField(L10n.text("Search project files"), text: Binding(get: { contextSearchText }, set: { contextSearchText = $0 }))
                    .font(.system(size: 10))
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.background))
                    .textFieldStyle(PlainTextFieldStyle())
                    .accessibilityIdentifier("AdaEditor.Agent.ContextSearch")
                Button(action: {
                    if compact { showsContextPicker = false }
                    viewModel.presentContextFilePicker {
                        if compact { promptFocusRequest &+= 1 }
                    }
                }) {
                    Text(L10n.text("Browse files and images…"))
                        .font(.system(size: 10))
                        .foregroundColor(theme.editorColors.blue)
                        .frame(height: 24)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Agent.BrowseContext")
                if compact, let scene = viewModel.sceneContext {
                    Button(action: {
                        viewModel.insertInline(.scene(scene))
                        showsContextPicker = false
                        promptFocusRequest &+= 1
                    }) {
                        Text("\(L10n.text("Insert selected object")) · \(scene.selectedEntityName)")
                            .font(.system(size: 10))
                            .foregroundColor(theme.editorColors.blue)
                            .lineLimit(1)
                            .frame(height: 24)
                    }
                    .buttonStyle(DefaultButtonStyle())
                    .accessibilityIdentifier("AdaEditor.Agent.InsertSelectedObject")
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(viewModel.contextFiles(matching: contextSearchText), id: \.id) { entry in
                            Button(action: {
                                viewModel.attachProjectFile(entry)
                                if compact {
                                    showsContextPicker = false
                                    promptFocusRequest &+= 1
                                }
                            }) {
                                HStack(spacing: 6) {
                                    Text(contextFileLabel(entry.path))
                                        .font(.system(size: 9))
                                        .foregroundColor(theme.editorColors.blue)
                                        .frame(width: 28)
                                    Text(entry.path)
                                        .font(.system(size: 10))
                                        .foregroundColor(theme.editorColors.text)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 5)
                                .frame(height: 24)
                            }
                            .buttonStyle(DefaultButtonStyle())
                            .accessibilityIdentifier("AdaEditor.Agent.ContextFile.\(entry.id)")
                        }
                    }
                }
                .frame(height: listHeight)
            }
            .padding(6)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
            .overlay {
                RoundedRectangleShape(cornerRadius: 6)
                    .stroke(theme.editorColors.border.opacity(0.45), lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private var pendingAttachmentList: some View {
        if !viewModel.pendingAttachments.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(viewModel.pendingAttachments, id: \.id) { attachment in
                        EditorAgentAttachmentCard(attachment: attachment) {
                            viewModel.removeAttachment(id: attachment.id)
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            sceneContextIndicator
            codeSelectionIndicator
            contextPicker()
            pendingAttachmentList
            EditorSceneAnnotationChips(agent: viewModel)
            autocompleteList
            EditorAgentSuggestionsView(viewModel: viewModel)
            EditorAgentComposerSurface {
                VStack(alignment: .leading, spacing: 4) {
                    EditorAgentPromptEditor(viewModel: viewModel, focusRequest: promptFocusRequest)

                    composerControls
                }
            }
            .accessibilityIdentifier("AdaEditor.Agent.Composer")
        }
        .padding(8)
        .background(theme.editorColors.surfaceElevated)
    }

    private var composerControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(Windows) || os(Linux)
            EditorAgentDictationStatus(model: viewModel)
                .padding(.horizontal, 6)
            #endif
            composerActions
        }
    }

    private var composerActions: some View {
        HStack(spacing: 4) {
            Button(action: {
                showsContextPicker.toggle()
                if showsContextPicker { viewModel.dismissCompletions() }
            }) {
                Text("\u{E145}")
                    .font(AdaEditorMaterialSymbolFont.font(size: compact ? 14 : 20))
                    .foregroundColor(showsContextPicker ? theme.editorColors.blue : theme.editorColors.text)
                    .frame(width: compact ? 26 : 30, height: compact ? 26 : 30)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .accessibilityIdentifier("AdaEditor.Agent.AddContext")
            .disabled(viewModel.isDictating)
            ScrollView(.horizontal, showsIndicators: false) {
                configurationControls.fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 34)
            .disabled(viewModel.isDictating)
            #if os(iOS) && canImport(CTinyASR)
            if MobileEditorVoiceInput.isPad && !viewModel.isSending {
                Button(action: { showsPadVoice = true }) {
                    Text("\u{E029}").font(AdaEditorMaterialSymbolFont.font(size: 22))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityLabel(L10n.tr("Dictate a prompt"))
                .accessibilityIdentifier("AdaEditor.Agent.VoiceMode")
            }
            #elseif os(Windows) || os(Linux)
            if !viewModel.isSending {
                EditorAgentDictationControls(model: viewModel)
                    .onChange(of: viewModel.dictation.focusRevision) { _, _ in promptFocusRequest &+= 1 }
            }
            #endif
            if viewModel.isSending {
                EditorSceneToolbarButton(
                    title: "Stop",
                    symbol: "\u{E047}",
                    identifier: "AdaEditor.Agent.Stop",
                    isEnabled: viewModel.canInterrupt,
                    compact: compact,
                    tint: theme.editorColors.danger,
                    restingFill: theme.editorColors.danger.opacity(0.30),
                    action: { viewModel.interrupt() }
                )
            } else if !viewModel.isDictating {
                Button(action: { viewModel.sendPrompt() }) {
                    Text(compact ? "\u{E163}" : "\u{E5D8}")
                        .font(AdaEditorMaterialSymbolFont.font(size: compact ? 14 : 22))
                        .foregroundColor(compact ? theme.editorColors.blue : theme.editorColors.background)
                        .frame(width: compact ? 26 : 34, height: compact ? 26 : 34)
                        .background {
                            if compact {
                                RoundedRectangleShape(cornerRadius: 3).fill(viewModel.canSend ? theme.editorColors.blue.opacity(0.18) : .clear)
                            } else {
                                CircleShape().fill(theme.editorColors.text.opacity(viewModel.canSend ? 1 : 0.28))
                            }
                        }
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                .disabled(!viewModel.canSend)
                .opacity(compact && !viewModel.canSend ? 0.48 : 1)
                .accessibilityIdentifier("AdaEditor.Agent.Send")
            }
        }
        .padding(.horizontal, compact ? 6 : 0)
    }

    @ViewBuilder
    private var codeSelectionIndicator: some View {
        if let context = viewModel.codeSelection {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.text("Selected code · \(context.lineDescription)"))
                    .font(.system(size: 10))
                    .foregroundColor(theme.editorColors.text)
                Text(context.documentRelativePath)
                    .font(.system(size: 9))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.purple.opacity(0.10)))
            .overlay {
                RoundedRectangleShape(cornerRadius: 6)
                    .stroke(theme.editorColors.purple.opacity(0.24), lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private var sceneContextIndicator: some View {
        if let context = viewModel.sceneContext {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(context.sceneTitle) · \(context.selectedEntityName)")
                    .font(.system(size: 10))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                Text(context.sceneRelativePath)
                    .font(.system(size: 9))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.blue.opacity(0.10)))
            .overlay {
                RoundedRectangleShape(cornerRadius: 6)
                    .stroke(theme.editorColors.blue.opacity(0.24), lineWidth: 1)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("What should we build?"))
                .font(.system(size: 17))
                .foregroundColor(theme.editorColors.text)
            Text(viewModel.statusMessage ?? L10n.text("The agent can work with code, scenes, assets, project documentation, and the live Ada runtime."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(4)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(promptSuggestions, id: \.self) { suggestion in
                    Button(action: { viewModel.prompt = L10n.tr(suggestion) }) {
                        Text(L10n.tr(suggestion))
                            .font(.system(size: 10))
                            .foregroundColor(theme.editorColors.blue)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.blue.opacity(0.08)))
                    }
                    .buttonStyle(DefaultButtonStyle())
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var promptSuggestions: [String] {
        if viewModel.sceneContext != nil {
            return [
                "Explain the selected entity and its components",
                "Improve this scene and verify it with a screenshot",
                "Find missing assets or invalid references",
            ]
        }
        if viewModel.codeSelection != nil {
            return [
                "Explain and improve the selected code",
                "Find related project code and tests",
                "Fix this code and validate the result",
            ]
        }
        return [
            "Build a playable scene for this project",
            "Find and fix current project errors",
            "Explain the project architecture",
        ]
    }

    @ViewBuilder
    private var autocompleteList: some View {
        if !viewModel.autocompleteSuggestions.isEmpty {
            EditorAgentCompletionList(model: viewModel, compact: false)
                .frame(height: min(258, Float(viewModel.autocompleteSuggestions.count) * 52 + 10))
                .padding(.bottom, 8)
        }
    }

    private func contextFileLabel(_ path: String) -> String {
        let fileExtension = URL(fileURLWithPath: path).pathExtension.uppercased()
        if ["PNG", "JPG", "JPEG", "GIF"].contains(fileExtension) {
            return "IMG"
        }
        return fileExtension.isEmpty ? "FILE" : String(fileExtension.prefix(4))
    }
}
