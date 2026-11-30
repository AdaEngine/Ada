@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Observation
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Editor agent chat UI", .serialized)
@MainActor
struct EditorAgentChatUITests {
    @Test func selectedReplyCanBeAddedAsAnEditableDraft() async throws {
        let service = FakeEditorAgentService()
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: service)
        let user = EditorAgentEvent(kind: .message, message: .init(role: .user, segments: [.init(kind: .text, text: "Test the scene.")]))
        let reply = EditorAgentEvent(
            kind: .message,
            message: .init(role: .assistant, segments: [.init(kind: .text, text: "**First** line.  \nВторая строка с @DESIGN.md и @skill:demo")])
        )
        model.activeSession = EditorAgentSession(id: "quote", events: [user, reply])
        model.prompt = "Проверь"
        let container = makeContainer(model)
        let text = try #require(container.viewTree.rootNode.uiCollectNodes { $0 is TextViewNode }
            .compactMap { $0 as? TextViewNode }.first { $0.selectableText.hasPrefix("First line.") })
        let frame = text.visualAbsoluteFrame()
        let position = Point(frame.minX + 3, frame.midY)
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(.init(window: .empty, button: .left, mousePosition: position, phase: phase, modifierKeys: [], time: 0))
        }
        container.onKeyEvent(.init(window: .empty, keyCode: .a, modifiers: [.main], status: .down, time: 1, isRepeated: false))
        let action = try #require(menu?.items.first { $0.title == L10n.text("Add to chat") }?.action,
                                  "Selection actions must be presented for an assistant reply")
        #expect(menu?.avoidanceBounds != nil)
        action()
        #expect(model.prompt == "Проверь\n\n> First line.\n> Вторая строка с @DESIGN.md и @skill:demo\n\n")
        #expect(EditorAgentPathTokens.attachmentPaths(in: model.prompt + "@Selected.md") == ["Selected.md"])
        #expect(await service.recordedRequest() == nil)
    }

    @Test("Enter submits the prompt, while Shift Enter preserves multiline input")
    func enterSendsPrompt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentEnter-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Enter"), at: root)
        let service = FakeEditorAgentService()
        let model = EditorAgentViewModel(project: .init(name: "Enter", path: root.path), settings: EditorAgentSettingsStore(), service: service)
        await model.loadSessions()
        let container = makeContainer(model)
        let prompt = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt")).absoluteFrame
        let point = Point(prompt.minX + 15, prompt.minY + 15)
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }
        container.onTextInputEvent(TextInputEvent(window: .empty, text: "Hello", action: .insert, time: 0))
        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .enter, modifiers: [.shift], status: .down, time: 1, isRepeated: false))
        #expect(model.prompt == "Hello\n")
        #expect(await service.recordedRequest() == nil)
        container.onTextInputEvent(TextInputEvent(window: .empty, text: "world", action: .insert, time: 2))
        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 3, isRepeated: false))
        for _ in 0..<100 {
            if await service.recordedRequest() != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await service.recordedRequest()?.prompt == "Hello\nworld")
        #expect(model.prompt.isEmpty)
    }

    @Test("The chat header provides settings and conversation history")
    func tabsAndSettings() throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        _ = makeContainer(model)
        let first = EditorAgentSession(title: "First chat")
        let second = EditorAgentSession(title: "Second chat")
        model.activeSession = first
        model.sessions = [.init(session: first), .init(session: second)]
        var opened = false
        let container = UIContainerView(rootView: EditorAgentSidebar(viewModel: model, onOpenCatalog: { opened = true }))
        container.frame = Rect(x: 0, y: 0, width: 560, height: 820)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let header = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Header"))
        #expect(throws: (any Error).self) { try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Connect")) }
        #expect(throws: (any Error).self) { try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Delete session")) }
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            let history = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.SessionHistory"))
            #expect(history.absoluteFrame.maxY <= header.absoluteFrame.maxY)
            _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.SessionHistory"))
            #expect(menu?.items.first { $0.title == first.title }?.isSelected == true)
            #expect(menu?.items.contains { $0.title == second.title } == true)
            #expect(menu?.items.first { $0.title == L10n.text("Delete session") }?.submenu.count == 2)
        } else {
            let a = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Session.\(first.id)"))
            let b = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Session.\(second.id)"))
            #expect(a.absoluteFrame.maxX < b.absoluteFrame.minX)
            #expect(a.absoluteFrame.height == 32)
            #expect(a.absoluteFrame.minY - header.absoluteFrame.maxY <= 3)
            container.onMouseEvent(MouseEvent(
                window: RID(),
                button: .right,
                mousePosition: Point(b.absoluteFrame.midX, b.absoluteFrame.midY),
                phase: .began,
                modifierKeys: [],
                time: 0
            ))
            #expect(menu?.items.map(\.title) == [L10n.text("Delete session")])
        }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.OpenCatalog"))
        #expect(opened)
    }

    @Test("Connection failure shows Retry and a new session connects automatically")
    func automaticConnectionAndRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentRetry-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Retry"), at: root)
        let settings = EditorAgentSettingsStore()
        try settings.save(AdaProjectAgent(enabled: true, target: AdaProjectAgentTarget(command: "/bin/echo")))
        let service = FakeEditorAgentService(connectionError: .providerFailure("Unavailable"))
        let model = EditorAgentViewModel(project: .init(name: "Retry", path: root.path), settings: settings, service: service)
        await model.loadSessions()
        let container = makeContainer(model)
        for _ in 0..<100 {
            if case .failed = model.currentConnectionState { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .failed = model.currentConnectionState else {
            Issue.record("Expected automatic connection to fail")
            return
        }
        for _ in 0..<100 where container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Agent.Retry")).isEmpty {
            try await Task.sleep(for: .milliseconds(10))
            container.update(0.016)
            container.layoutIfNeeded()
        }
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Retry"))
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Retry"))
        for _ in 0..<100 {
            if case .failed = model.currentConnectionState, await service.connectionCount() >= 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await service.connectionCount() >= 2)
        try await model.createSession()
        for _ in 0..<100 {
            if await service.connectionCount() >= 3 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await service.connectionCount() >= 3)
    }

    @Test("Opening the agent panel connects a loaded session")
    func panelOpeningConnects() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentOpen-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Open"), at: root)
        _ = try await EditorAgentSessionStore(projectURL: root).createSession()
        let settings = EditorAgentSettingsStore()
        let service = FakeEditorAgentService()
        let model = EditorAgentViewModel(project: .init(name: "Open", path: root.path), settings: settings, service: service)
        await model.loadSessions()
        #expect(await service.connectionCount() == 0)
        try settings.save(AdaProjectAgent(enabled: true, target: AdaProjectAgentTarget(command: "/bin/echo")))
        _ = makeContainer(model)
        for _ in 0..<100 {
            if await service.connectionCount() > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await service.connectionCount() == 1)
    }

    @Test("Conversation deletion keeps the active session")
    func deleteClickedSession() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentDelete-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Delete"), at: root)
        let model = EditorAgentViewModel(project: .init(name: "Delete", path: root.path), settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        await model.loadSessions()
        let oldSession = try #require(model.activeSession)
        try await model.createSession()
        let activeID = try #require(model.activeSession?.id)
        let container = makeContainer(model)
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        let delete: () -> Void
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.SessionHistory"))
            let actions = try #require(menu?.items.first { $0.title == L10n.text("Delete session") })
            delete = try #require(actions.submenu.first { $0.title == oldSession.title }?.action)
        } else {
            let tab = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Session.\(oldSession.id)"))
            container.onMouseEvent(MouseEvent(
                window: RID(),
                button: .right,
                mousePosition: Point(tab.absoluteFrame.midX, tab.absoluteFrame.midY),
                phase: .began,
                modifierKeys: [],
                time: 0
            ))
            delete = try #require(menu?.items.first?.action)
        }
        delete()
        for _ in 0..<100 {
            if !model.sessions.contains(where: { $0.id == oldSession.id }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!model.sessions.contains(where: { $0.id == oldSession.id }))
        #expect(model.activeSession?.id == activeID)
    }

    @Test("Selecting a session from history returns typing focus to the prompt")
    func historySelectionRestoresFocus() async throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentHistoryFocus-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "History"), at: root)
        let model = EditorAgentViewModel(
            project: .init(name: "History", path: root.path),
            settings: EditorAgentSettingsStore(),
            service: FakeEditorAgentService()
        )
        await model.loadSessions()
        let first = try #require(model.activeSession)
        try await model.createSession()
        let container = makeContainer(model)
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.SessionHistory"))
        let select = try #require(menu?.items.first { $0.title == first.title }?.action)
        select()
        for _ in 0..<40 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
            let focused = try container.uiLayoutDiagnostics(matching: nil, subtreeDepth: nil).focusedNode
            if model.activeSession?.id == first.id, focused?.nodeType.hasSuffix("TextEditorViewNode") == true {
                break
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.activeSession?.id == first.id)
        let focused = try container.uiLayoutDiagnostics(matching: nil, subtreeDepth: nil).focusedNode
        #expect(focused?.nodeType.hasSuffix("TextEditorViewNode") == true)
        container.onTextInputEvent(TextInputEvent(window: .empty, text: "Next draft", action: .insert, time: 0))
        #expect(model.prompt == "Next draft")
    }

    @Test("Provider JSON errors remain readable instead of disappearing in Markdown")
    func providerFailurePresentation() {
        let failure = #"{"type":"error","status":400,"error":{"message":"Please upgrade Codex."}}"#
        #expect(EditorAgentProviderFailure.message(in: "Warning: upgrade required\n\n" + failure) == "Please upgrade Codex.")
        #expect(EditorAgentProviderFailure.message(in: "Normal reply") == nil)
        #expect(EditorAgentProviderFailure.message(in: "Example error:\n" + failure) == nil)
        #expect(EditorAgentProviderFailure.message(in: "```json\n" + failure + "\n```") == nil)
        #expect(EditorAgentProviderFailure.message(in: #"{"type":"error","message":"Example"}"#) == nil)
    }

    @Test("Shared transcript renders persisted mobile messages without ACP state")
    func standaloneTranscript() async throws {
        _ = makeContainer(EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService()))
        let event = EditorAgentEvent(
            id: "mobile-turn",
            kind: .message,
            message: EditorAgentMessage(
                role: .user,
                segments: [EditorAgentMessageSegment(kind: .text, text: "Build a fox game")]
            )
        )
        let container = UIContainerView(rootView: EditorAgentTranscript(events: [event], sessionID: "mobile-project"))
        container.frame = Rect(x: 0, y: 0, width: 360, height: 480)
        container.bounds.size = container.frame.size
        for _ in 0..<4 {
            await Task.yield()
            container.layoutIfNeeded()
            container.update(1 / 60)
        }
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Event.mobile-turn"))
    }

    @Test func historyDrawsOnlyRowsNearTheViewport() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        _ = makeContainer(model)
        let message = String(repeating: "A visible line of chat history. ", count: 6)
        let events = (0..<40).map { index in
            EditorAgentEvent(
                id: "paint-\(index)",
                kind: .message,
                message: .init(role: .user, segments: [.init(kind: .text, text: message)])
            )
        }
        let container = UIContainerView(rootView: EditorAgentTranscript(events: events, sessionID: "paint-viewport"))
        container.frame = Rect(x: 0, y: 0, width: 420, height: 280)
        container.bounds.size = container.frame.size
        for _ in 0..<4 {
            await Task.yield()
            container.layoutIfNeeded()
            container.update(1 / 60)
        }

        for index in [0, events.count - 1] {
            let row = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Event.paint-\(index)")
            _ = try container.uiScrollToNode(matching: row)
            container.layoutIfNeeded()
            #expect(try container.uiNode(matching: row).absoluteFrame.intersects(container.bounds))

            let context = UIGraphicsContext()
            container.draw(in: container.bounds, with: context)
            let glyphCount = context.getDrawCommands().count { command in
                if case .drawGlyph = command {
                    return true
                }
                return false
            }
            #expect(glyphCount >= message.count)
            #expect(glyphCount < events.count * message.count / 2, "Offscreen transcript rows should not emit glyphs")
        }
    }

    @Test func movingThePlainDraftCaretDoesNotReconcileHistory() async throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        let historyText = "A reply already shown in the transcript."
        let event = EditorAgentEvent(
            kind: .message,
            message: .init(role: .assistant, segments: [.init(kind: .text, text: historyText)])
        )
        model.activeSession = EditorAgentSession(id: "caret", events: [event])
        model.prompt = "Draft without completions"
        let container = makeContainer(model)
        let prompt = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt")).absoluteFrame
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(MouseEvent(
                window: .empty,
                button: .left,
                mousePosition: Point(prompt.minX + 240, prompt.minY + 15),
                phase: phase,
                modifierKeys: [],
                time: 0
            ))
        }
        container.update(1 / 60)
        container.layoutIfNeeded()
        let before = try #require(model.promptCaretOffset)
        #expect(before > 0)
        #expect(model.autocompleteSuggestions.isEmpty)
        let revision = ViewNode.currentInspectionRedrawRevision()

        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .arrowLeft, modifiers: [], status: .down, time: 1, isRepeated: false))
        container.update(1 / 60)
        container.layoutIfNeeded()

        #expect(model.promptCaretOffset == before - 1)
        let text = try #require(container.viewTree.rootNode.uiCollectNodes { $0 is TextViewNode }
            .compactMap { $0 as? TextViewNode }.first { $0.selectableText == historyText })
        let inspection = UIGraphicsContext()
        text.drawInspectionRedrawFlashIfNeeded(with: inspection, baselineRevision: revision)
        #expect(inspection.getDrawCommands().isEmpty, "A plain draft caret move should not reconcile transcript text")
    }

    @Test func sendEligibilityChangesOnlyWhenTheDraftBecomesEmpty() {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.prompt = "Hello"
        #expect(model.canSend)
        let changed = Mutex(false)
        withObservationTracking {
            _ = model.canSend
        } onChange: {
            changed.withLock { $0 = true }
        }

        model.prompt += " world"
        #expect(!changed.withLock { $0 }, "Typing in a nonempty draft should not invalidate Send")
        model.prompt = " \n\t"
        #expect(changed.withLock { $0 })
        #expect(!model.canSend)
        model.prompt = "猫"
        #expect(model.canSend)
    }

    func makeContainer(_ model: EditorAgentViewModel) -> UIContainerView<EditorAgentSidebar> {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "AgentChatUI")))
        }
        let container = UIContainerView(rootView: EditorAgentSidebar(viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 560, height: 820)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        return container
    }

    @Test("Agent history scrolls inside the sidebar while the header and composer stay fixed")
    func sidebarHistoryScrolls() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.activeSession = EditorAgentSession(title: "History")
        let first = EditorAgentEvent(id: "initial-user", kind: .message, message: .init(role: .user, segments: [.init(kind: .text, text: "Hello")]))
        model.activeSession?.events = [first] + (0..<30).map { index in
            EditorAgentEvent(
                id: "history-\(index)",
                kind: .message,
                message: .init(role: .assistant, segments: [.init(kind: .text, text: "Message \(index)\nSecond line\nThird line")])
            )
        }
        let container = makeContainer(model)
        for _ in 0..<4 {
            await Task.yield()
            container.layoutIfNeeded()
            container.update(1 / 60)
        }
        let transcript = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Transcript")).absoluteFrame
        let header = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Header")).absoluteFrame
        let composer = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Composer")).absoluteFrame
        let marker = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Event.history-20")
        let before = try container.uiNode(matching: marker).absoluteFrame.minY
        #expect(transcript.minY >= header.maxY)
        #expect(transcript.maxY <= composer.minY)
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(MouseEvent(
                window: .empty,
                button: .scrollWheel,
                scrollDelta: phase == .began ? Point(0, 3) : .zero,
                mousePosition: Point(transcript.midX, transcript.midY),
                phase: phase,
                modifierKeys: [],
                time: 0
            ))
        }
        container.update(1 / 60)
        #expect(try container.uiNode(matching: marker).absoluteFrame.minY > before)
        #expect(try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Header")).absoluteFrame == header)
        #expect(try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Composer")).absoluteFrame == composer)
    }

    @Test("narrow composer keeps attachment and send controls visible without a skills button")
    func narrowComposer() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.availableSkills = [
            EditorAgentSkill(
                id: "sample",
                name: "Sample",
                description: nil,
                localPath: "/tmp/sample",
                userInvocable: true,
                allowedTools: [],
                instructions: "Sample"
            )
        ]
        let container = makeContainer(model)
        container.frame.size.width = 300
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let add = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.AddContext"))
        let send = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Send"))
        #expect(add.absoluteFrame.width >= 24)
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        #expect(send.absoluteFrame.width == (compact ? 26 : 34))
        #expect(send.absoluteFrame.maxX <= 300)
        #expect(add.absoluteFrame.midY == send.absoluteFrame.midY)
        #expect(throws: (any Error).self) {
            try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Skills"))
        }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.AddContext"))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ContextSearch"))
    }

    @Test("slash suggestions support keyboard selection and insert without submitting a prompt")
    func completionKeyboard() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.sessionConfiguration.commands = [
            .init(name: "compact", description: "Compact conversation"),
            .init(name: "help", description: "Get help"),
        ]
        let container = makeContainer(model)
        let prompt = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt")).absoluteFrame
        let point = Point(prompt.minX + 15, prompt.minY + 15)
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }
        container.onTextInputEvent(TextInputEvent(window: .empty, text: "/", action: .insert, time: 0))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        #expect(model.prompt == "/")
        let row = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Completion.command:compact"))
        let completions = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Completions"))
        let composer = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Composer"))
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            #expect(row.absoluteFrame.height == 32)
            #expect(completions.absoluteFrame.minY >= prompt.minY)
            #expect(completions.absoluteFrame.minY <= prompt.maxY + 4)
        } else {
            #expect(row.absoluteFrame.height >= 48)
            #expect(composer.absoluteFrame.minY - completions.absoluteFrame.maxY >= 8)
        }
        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .arrowDown, modifiers: [], status: .down, time: 0, isRepeated: false))
        #expect(model.selectedCompletionIndex == 1)
        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        #expect(model.prompt == "/help ")
        #expect(model.autocompleteSuggestions.isEmpty)
        #expect(!model.isSending)
    }

    @Test("Selecting a file from context completion creates a removable draft chip", arguments: [false, true])
    func fileCompletionAttachesContext(keyboard: Bool) async throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AgentContext-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Context"), at: root)
        try "Local preview".write(to: root.appendingPathComponent("LayoutNote.md"), atomically: true, encoding: .utf8)
        let model = EditorAgentViewModel(
            project: .init(name: "Context", path: root.path),
            settings: EditorAgentSettingsStore(),
            service: FakeEditorAgentService()
        )
        await model.loadSessions()
        let container = makeContainer(model)
        let prompt = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Prompt")
        _ = try container.uiTapNode(matching: prompt)
        container.onTextInputEvent(TextInputEvent(window: .empty, text: "Read @LayoutNote", action: .insert, time: 0))
        for _ in 0..<8 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
        }
        let entry = try #require(model.autocompleteSuggestions.first)
        if keyboard {
            container.onKeyEvent(KeyEvent(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
        } else {
            _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Completion.\(entry.id)"))
        }
        for _ in 0..<8 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
        }
        #expect(model.inlineDraft.plainText(model.prompt) == "Read LayoutNote.md")
        #expect(model.inlineDraft.orderedItems(in: model.prompt).compactMap(\.file).map(\.name) == ["LayoutNote.md"])
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Agent.RemoveContext.LayoutNote.md")).isEmpty)
        container.onTextInputEvent(.init(window: .empty, text: "", action: .deleteBackward, time: 0))
        #expect(model.prompt == "Read ")
        #expect(model.inlineDraft.orderedItems(in: model.prompt).isEmpty)
        container.onKeyEvent(.init(window: .empty, keyCode: .z, modifiers: [.main], status: .down, time: 0, isRepeated: false))
        #expect(model.inlineDraft.plainText(model.prompt) == "Read LayoutNote.md")
        await settleInlineDraft(container)
        let editor = try #require(promptEditor(in: container.viewTree.rootNode))
        let font = editor.resolvedFontForRendering()
        let pointSize = editor.resolvedFontPointSize()
        let line = editor.inlineLine(
            model.prompt,
            font: font,
            pointSize: pointSize,
            maximumWidth: editor.inlineMaximumWidth(for: editor.frame.width)
        )
        let chip = try #require(line?.placements.first)
        let localContent = editor.textRect()
        let node = try container.uiNode(matching: prompt)
        let remove = Point(
            node.absoluteFrame.minX + localContent.minX + chip.x + chip.width - 9,
            node.absoluteFrame.minY + localContent.minY + editor.lineHeight(for: pointSize) / 2
        )
        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: remove, phase: phase, modifierKeys: [], time: 0))
        }
        #expect(model.prompt == "Read ")
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.AddContext"))
        for _ in 0..<8 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
        }
        let file = try #require(model.contextFiles(matching: "LayoutNote").first)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ContextFile.\(file.id)"))
        for _ in 0..<8 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
        }
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Agent.ContextSearch")).isEmpty)
        #expect(model.inlineDraft.plainText(model.prompt) == "Read LayoutNote.md")
        #expect(model.inlineDraft.orderedItems(in: model.prompt).compactMap(\.file).map(\.name) == ["LayoutNote.md"])
        let focused = try container.uiLayoutDiagnostics(matching: nil, subtreeDepth: nil).focusedNode
        #expect(focused?.nodeType.hasSuffix("TextEditorViewNode") == true)
    }

    @Test("Undo history stays in the session that created it, even when two drafts use the same chip marker")
    func inlineUndoStaysInSession() async throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        let first = EditorAgentSession(title: "First")
        model.activeSession = first
        model.insertInline(.attachment(.init(name: "First.txt", mimeType: "text/plain", absolutePath: "/tmp/First.txt")))
        let original = model.prompt
        let container = makeContainer(model)
        model.rememberSessionDraft()

        model.activeSession = EditorAgentSession(title: "Second")
        model.restoreSessionDraft()
        model.prompt = "Second draft text"
        await settleInlineDraft(container)
        model.insertInline(
            .attachment(.init(name: "Second.txt", mimeType: "text/plain", absolutePath: "/tmp/Second.txt")),
            replacing: 0..<model.prompt.count
        )
        await settleInlineDraft(container)
        #expect(model.prompt == original)

        model.rememberSessionDraft()
        model.activeSession = first
        model.restoreSessionDraft()
        await settleInlineDraft(container)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt"))
        container.onKeyEvent(.init(window: .empty, keyCode: .z, modifiers: [.main], status: .down, time: 0, isRepeated: false))
        #expect(model.inlineDraft.plainText(model.prompt) == "First.txt")
    }

    @Test("A combining character next to a chip preserves its attachment")
    func inlineMarkerSurvivesCombiningText() async throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.insertInline(.attachment(.init(name: "Accent.txt", mimeType: "text/plain", absolutePath: "/tmp/Accent.txt")))
        let marker = try #require(model.prompt.first?.unicodeScalars.first)
        let container = makeContainer(model)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt"))
        container.onTextInputEvent(.init(window: .empty, text: "\u{0301}", action: .insert, time: 0))
        await settleInlineDraft(container)
        #expect(model.inlineDraft.orderedItems(in: model.prompt).compactMap(\.file).map(\.name) == ["Accent.txt"])
        #expect(!model.inlineDraft.plainText(model.prompt).unicodeScalars.contains(marker))
        container.onTextInputEvent(.init(window: .empty, text: "", action: .deleteBackward, time: 0))
        #expect(model.inlineDraft.orderedItems(in: model.prompt).isEmpty)
        #expect(model.prompt == "\u{0301}")
    }

    @Test("Undo removes an attachment inserted before the prompt was mounted")
    func inlineUndoBeforeMount() throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.prompt = "Existing draft "
        model.insertInline(.attachment(.init(name: "New.txt", mimeType: "text/plain", absolutePath: "/tmp/New.txt")))
        let container = makeContainer(model)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Prompt"))
        container.onKeyEvent(.init(window: .empty, keyCode: .z, modifiers: [.main], status: .down, time: 0, isRepeated: false))
        #expect(model.prompt == "Existing draft ")
    }

    private func settleInlineDraft(_ container: UIContainerView<EditorAgentSidebar>) async {
        for _ in 0..<8 {
            await Task.yield()
            container.update(0.016)
            container.layoutIfNeeded()
        }
    }

    private func promptEditor(in node: ViewNode) -> TextEditorViewNode? {
        if let editor = node as? TextEditorViewNode {
            return editor
        }
        for child in node.transientEnvironmentChildren {
            if let editor = promptEditor(in: child) {
                return editor
            }
        }
        return nil
    }

    @Test("streamed text relayouts the existing message before completion")
    func streamingRelayout() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.activeSession = EditorAgentSession(title: "Streaming")
        model.activeSession?.events = [
            EditorAgentEvent(
                id: "stream",
                kind: .message,
                message: EditorAgentMessage(role: .assistant, segments: [.init(kind: .text, text: "First delta")])
            )
        ]
        model.isSending = true
        let container = makeContainer(model)
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Event.stream")
        let before = try container.uiNode(matching: selector)
        model.activeSession?.events[0].message?.segments[0].text = String(repeating: "A streamed line of text.\n", count: 10)
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        let after = try container.uiNode(matching: selector)
        #expect(after.runtimeId == before.runtimeId)
        #expect(after.absoluteFrame.height > before.absoluteFrame.height)
        #expect(model.isSending)
    }

    @Test("service details collapse and composer has no empty context gap")
    func disclosureAndComposer() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.activeSession = EditorAgentSession(title: "Layout")
        model.activeSession?.events = [EditorAgentEvent(id: "status", kind: .runStatus, title: "Session updated", details: String(repeating: "Details\n", count: 12))]
        let container = makeContainer(model)
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Event.status")
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ToggleActions.actions:initial"))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        let before = try container.uiNode(matching: selector)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ToggleEvent.status"))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        let expanded = try container.uiNode(matching: selector)
        #expect(expanded.absoluteFrame.height > before.absoluteFrame.height)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ToggleEvent.status"))
        for _ in 0..<20 { await Task.yield() }
        container.layoutIfNeeded()
        #expect(try container.uiNode(matching: selector).absoluteFrame.height == before.absoluteFrame.height)
        let composer = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Composer"))
        let handle = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ResizeComposer"))
        #expect(handle.absoluteFrame.origin.y - composer.absoluteFrame.origin.y <= 10)
        #expect(composer.absoluteFrame.height < 190)
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Selector.model"))
    }
    @Test("A composer under conversation history resizes through pointer events")
    func resizeComposer() async throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.activeSession = EditorAgentSession(title: "History")
        model.activeSession?.events = [
            .init(id: "user", kind: .message, message: .init(role: .user, segments: [.init(kind: .text, text: "Hello")]))
        ]
        let container = makeContainer(model)
        let prompt = UINodeSelector.accessibilityIdentifier("AdaEditor.Agent.Prompt")
        let before = try container.uiNode(matching: prompt).absoluteFrame
        let handle = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.ResizeComposer")).absoluteFrame
        let start = Point(handle.midX, handle.midY)
        for (phase, point) in [(MouseEvent.Phase.began, start), (.changed, start + Point(0, -72)), (.ended, start + Point(0, -72))] {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            for _ in 0..<10 { await Task.yield() }
        }
        container.layoutIfNeeded()
        let after = try container.uiNode(matching: prompt).absoluteFrame
        #expect(after.height == before.height + 72)
    }

    @Test("model control opens a menu with all advertised choices")
    func modelMenu() throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.sessionConfiguration = EditorAgentSessionConfiguration(
            agentName: "Test",
            selectors: [
                EditorAgentConfigurationSelector(
                    id: "model",
                    name: "Model",
                    category: .model,
                    currentValueID: "a",
                    choices: [
                        .init(id: "a", name: "Model A", description: nil),
                        .init(id: "b", name: "Model B", description: nil),
                    ],
                    usesLegacyMethod: false
                )
            ]
        )
        let container = makeContainer(model)
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Selector.model"))
        #expect(menu?.items.map(\.title) == ["Model A", "Model B"])
        #expect(menu?.items.filter(\.isSelected).map(\.title) == ["Model A"])
    }

    @Test("Desktop messages distinguish a full-width user block from the agent reply")
    func messageAlignment() throws {
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        model.activeSession = EditorAgentSession(events: [
            EditorAgentEvent(id: "user", kind: .message, message: EditorAgentMessage(role: .user, segments: [.init(kind: .text, text: "Hello")])),
            EditorAgentEvent(id: "assistant", kind: .message, message: EditorAgentMessage(role: .assistant, segments: [.init(kind: .text, text: "Hello")])),
        ])
        let container = makeContainer(model)
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        let userID = compact ? "AdaEditor.Agent.UserMessage.user" : "AdaEditor.Agent.EventContent.user"
        let user = try container.uiNode(matching: .accessibilityIdentifier(userID)).absoluteFrame
        let assistant = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.EventContent.assistant")).absoluteFrame
        #expect(assistant.minX < 30)
        if compact {
            #expect(abs(user.minX - assistant.minX) < 1)
            #expect(user.width >= container.frame.width - 22)
            #expect(user.maxY <= assistant.minY)
        } else {
            #expect(user.minX > 280)
            #expect(user.width < 140)
        }
    }
}
