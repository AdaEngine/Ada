@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@Suite
@MainActor
struct MobileWorkspaceSessionTests {
    @Test
    func missingOrBrokenSceneIsNeverSeededOnOpen() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = MobileEditorWorkspaceSession()
        let url = root.appendingPathComponent("Assets/Scenes/Island.ascn")
        #expect(!session.openProject(at: root))
        #expect(session.problem != nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try "invalid scene".write(to: url, atomically: true, encoding: .utf8)
        #expect(!session.openProject(at: root))
        #expect(try String(contentsOf: url, encoding: .utf8) == "invalid scene")
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(SceneDocumentFormat.defaultScenePath).path))
    }

    @Test
    func assistantExposesBothCompletedFilesAndSkipsFailures() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileReferences")))
        }
        func change(_ path: String, status: EditorAgentToolStatus = .completed) -> EditorAgentEvent {
            EditorAgentEvent(
                kind: .toolCall,
                toolCall: .init(
                    id: path,
                    title: "Edit",
                    kind: "edit",
                    status: status,
                    content: [.init(kind: .diff, path: path, newText: "changed")],
                    locations: []
                )
            )
        }
        let view = MobileEditorBuildScreen(
            promptDraft: .constant(""),
            isComposerPresented: false,
            attachmentURLs: [],
            chatEvents: [change("Assets/Island.ascn"), change("Sources/Main.ada"), change("Failed.ada", status: .failed)],
            sessionID: "changes",
            openChange: { _ in true },
            agentStatus: nil,
            isWorking: false,
            openPrompt: {},
            openVoice: {}
        )
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 390, height: 640)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let tree = container.viewTree.rootNode
        for path in ["Assets/Island.ascn", "Sources/Main.ada"] {
            let button = try #require(tree.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.ChangedFile.\(path)"))
            #expect(button.visualAbsoluteFrame().height >= 44)
        }
        #expect(tree.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.ChangedFile.Failed.ada") == nil)
        let event = EditorAgentEvent(id: "detail", kind: .runStatus, title: "Build")
        let detail = EditorAgentEventCard(event: event, viewModel: nil)
        let actions = UIContainerView(rootView: detail.environment(\.userInterfaceIdiom, .phone))
        actions.userInterfaceIdiom = .phone
        actions.frame = Rect(x: 0, y: 0, width: 320, height: 128)
        actions.bounds.size = actions.frame.size
        actions.layoutIfNeeded()
        let disclosure = try #require(actions.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.Agent.ToggleEvent.detail"))
        #expect(disclosure.visualAbsoluteFrame().height >= 44)
    }

    @Test
    func confirmedWritesAndPermissionStateBelongToTheirConversation() throws {
        let state = MobileEditorChatState()
        let project = UUID()
        state.open(project)
        let session = state.sessionID(for: project)
        let request = EditorAgentPermissionRequest(
            id: "request",
            summary: "Write",
            toolCallID: "write",
            options: [.init(id: "allow", name: "Allow", kind: "allow_once")],
            state: .pending,
            selectedOptionID: nil
        )
        state.record(EditorAgentEvent(kind: .permission, permission: request), for: project)
        state.open(UUID())
        state.resolvePermission("request", choice: "allow", for: project, sessionID: "wrong")
        #expect(state.events(for: project).first?.permission?.state == .pending)
        state.resolvePermission("request", choice: "allow", for: project, sessionID: session)
        state.recordWrite(path: "Sources/Game.ada", for: project, sessionID: session)
        state.recordWrite(path: "Sources/Other.ada", for: project, sessionID: "wrong")
        #expect(state.events.isEmpty)
        let data = try JSONEncoder().encode(state.events(for: project))
        let restored = try JSONDecoder().decode([EditorAgentEvent].self, from: data)
        #expect(restored.first?.permission?.state == .selected)
        #expect(restored.first?.permission?.selectedOptionID == "allow")
        #expect(EditorAgentSessionChanges.files(in: restored).map(\.path) == ["Sources/Game.ada"])
    }

    @Test
    func referencesStayInsideTheActiveProject() throws {
        let root = try makeProject()
        let other = try makeProject()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: other)
        }
        let relative = "Assets/Scenes/Island.ascn"
        let local = root.appendingPathComponent(relative)
        let outside = other.appendingPathComponent(relative)
        let content = SceneDocumentFormat.defaultSceneYAML(projectName: "Island")
        try content.write(to: local, atomically: true, encoding: .utf8)
        try content.write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Outside.ascn"), withDestinationURL: outside)
        try content.write(to: root.appendingPathComponent(".private"), atomically: true, encoding: .utf8)
        let session = MobileEditorWorkspaceSession()
        try #require(session.openProject(at: root))
        #expect(session.projectPath(for: local.path) == relative)
        #expect(session.projectPath(for: "@res://Scenes/Island.ascn") == relative)
        #expect(session.projectPath(for: relative) == relative)
        #expect(session.projectPath(for: outside.path) == nil)
        #expect(session.projectPath(for: "../\(other.lastPathComponent)/\(relative)") == nil)
        #expect(session.projectPath(for: "Outside.ascn") == nil)
        #expect(session.projectPath(for: ".private") == nil)
        #expect(session.projectPath(for: "Assets/Scenes") == nil)
        #expect(!session.openScene(relativePath: "Outside.ascn"))
        #expect(session.workbench?.activeSceneDocument?.relativePath == relative)
        let attachments = try MobileEditorWorkspaceSession.attachmentDirectory(in: root)
        #expect(attachments.lastPathComponent == "AgentAttachments")
        #expect(throws: CocoaError.self) {
            try MobileEditorWorkspaceSession.stageAttachments([local], paths: ["Assets/AgentAttachments/check.png"], in: root) {
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: attachments.appendingPathComponent("check.png").path))
        #expect(throws: (any Error).self) {
            try MobileEditorWorkspaceSession.stageAttachments(
                [local, root.appendingPathComponent("missing.png")],
                paths: ["Assets/AgentAttachments/copied.png", "Assets/AgentAttachments/missing.png"],
                in: root,
                commit: {}
            )
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: attachments.path).isEmpty)
        try FileManager.default.createSymbolicLink(at: other.appendingPathComponent("Assets/AgentAttachments"), withDestinationURL: attachments)
        #expect(throws: CocoaError.self) { try MobileEditorWorkspaceSession.attachmentDirectory(in: other) }
    }

    @Test
    func deferredDecodeFailureRecoversWhenTheAgentRepairsTheScene() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Assets/Scenes/Island.ascn")
        let invalid = "invalid: [\n" + String(repeating: "# invalid\n", count: 28_000)
        try invalid.write(to: url, atomically: true, encoding: .utf8)
        let session = MobileEditorWorkspaceSession()
        try #require(session.openProject(at: root))
        let model = try #require(session.workbench)
        let document = try #require(model.activeSceneDocument)
        #expect(document.isLoading)
        let decode = try #require(model.sceneDecodeTasks[document.id])
        await decode.value
        #expect(session.problem != nil)
        #expect(try String(contentsOf: url, encoding: .utf8) == invalid)
        let fixed = SceneDocumentFormat.defaultSceneYAML(projectName: "Island")
        try fixed.write(to: url, atomically: true, encoding: .utf8)
        session.showsProperties = true
        session.refreshAfterAgentEdit()
        #expect(session.problem == nil)
        #expect(model.activeSceneDocument?.sceneModel != nil)
        #expect(model.activeSceneDocument?.content == fixed)
        #expect(session.showsProperties)
    }

    @Test
    func opensConfiguredScenePreservesEditsAndRejectsAnExternalOverwrite() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Assets/Scenes/Island.ascn")
        let content = SceneDocumentFormat.defaultSceneYAML(projectName: "Island")
        try content.write(to: url, atomically: true, encoding: .utf8)
        let session = MobileEditorWorkspaceSession()
        #expect(session.openProject(at: root))
        let workbench = try #require(session.workbench)
        let scene = try #require(workbench.activeSceneDocument)
        #expect(scene.relativePath == "Assets/Scenes/Island.ascn")
        #expect(session.matchesPlaySource(scene))
        workbench.addEntity(to: scene.id)
        let edited = try String(contentsOf: url, encoding: .utf8)
        #expect(edited != content)
        #expect(!session.matchesPlaySource(scene))
        #expect(session.openScene(relativePath: scene.relativePath))
        #expect(session.workbench === workbench)
        #expect(workbench.performDocumentHistory(redo: false))
        #expect(workbench.performDocumentHistory(redo: true))
        let prepared = try #require(workbench.activeSceneDocument)
        #expect(session.matchesPlaySource(prepared))
        let external = SceneDocumentFormat.defaultSceneYAML(projectName: "External")
        try external.write(to: url, atomically: true, encoding: .utf8)
        workbench.addEntity(to: scene.id)
        #expect(!session.saveIfNeeded())
        #expect(!session.matchesPlaySource(prepared))
        #expect(try String(contentsOf: url, encoding: .utf8) == external)
        session.refreshAfterAgentEdit()
        #expect(session.problem != nil)
        #expect(session.openScene(relativePath: scene.relativePath, discardingUnsavedEdits: true))
        #expect(workbench.activeSceneDocument?.content == external)
        #expect(session.problem == nil)
        #expect(workbench.sceneUndoHistory[scene.id] == nil)
    }

    @Test
    func duplicateTitlesAreSearchableAndRecentProjectWins() {
        let first = MobileEditorProject(id: UUID(), title: "Остров", prompt: nil)
        let second = MobileEditorProject(id: UUID(), title: "Остров", prompt: nil, lastOpenedAt: Date())
        let last = MobileEditorProject(id: UUID(), title: "Ocean", prompt: nil)
        #expect(MobileEditorProject.library([first, second, last], matching: " ОСТ ") == [second, first])
        #expect(MobileEditorProject.library([first, last]) == [first, last])
        #expect(MobileEditorProject.library([first, last], matching: "sky").isEmpty)
    }

    @Test
    func sceneUsesRealBoundsAndReservesThePhysicalFold() {
        let compact = MobileEditorWorkspaceLayout(
            size: Size(width: 390, height: 680),
            horizontalSizeClass: .compact,
            division: nil,
            hinge: nil,
            editing: true,
            properties: false
        )
        #expect(!compact.isExpanded)
        #expect(compact.viewport.maxY == compact.controls.minY)
        let wide = MobileEditorWorkspaceLayout(
            size: Size(width: 760, height: 310),
            horizontalSizeClass: .compact,
            division: nil,
            hinge: nil,
            editing: true,
            properties: true
        )
        #expect(wide.isExpanded)
        #expect(wide.controls.minX > wide.viewport.maxX)
        #expect(wide.controls.width >= 276)
        let fold = ViewReservedRegion(
            id: "fold",
            kind: .division,
            frame: Rect(x: 0, y: 430, width: 669, height: 10),
            margins: EdgeInsets(top: 10, leading: 0, bottom: 12, trailing: 0)
        )
        let tabletop = MobileEditorWorkspaceLayout(
            size: Size(width: 669, height: 830),
            horizontalSizeClass: .regular,
            division: fold,
            hinge: DeviceHinge(status: .partiallyOpen, angle: .pi / 2),
            editing: false,
            properties: false,
            keyboard: 280
        )
        #expect(tabletop.stacked)
        #expect(tabletop.controls.maxY == 420)
        #expect(tabletop.viewport.minY == 452)
        #expect(tabletop.viewport.maxY == 830)
    }

    @Test(arguments: [true, false])
    func holdingATabConsumesReleaseAndNextTapSelects(touch: Bool) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileTabs")))
        }
        let container = UIContainerView(rootView: MobileTabFixture())
        container.frame = Rect(x: 0, y: 0, width: 320, height: 640)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let tree = container.viewTree.rootNode
        let tab = try #require(tree.findNodyByAccessibilityIdentifier("AdaUI.TabView.Tab.1"))
        let frame = tab.visualAbsoluteFrame()
        #expect(frame.width >= 44 && frame.height >= 44)
        func press(_ phase: MouseEvent.Phase) {
            let position = Point(frame.midX, frame.midY)
            if touch {
                container.onTouchesEvent([TouchEvent(window: .empty, location: position, phase: phase == .began ? .began : .ended, time: 0)])
            } else {
                container.onMouseEvent(MouseEvent(
                    window: .empty,
                    button: .left,
                    mousePosition: position,
                    phase: phase,
                    modifierKeys: [],
                    time: Float(Date().timeIntervalSinceReferenceDate)
                ))
            }
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        press(.began)
        for _ in 0..<32 {
            container.update(1 / 60)
            container.layoutIfNeeded()
            await Task.yield()
        }
        #expect(tree.findNodyByAccessibilityIdentifier("MobileTab.Label.1") != nil)
        press(.ended)
        await Task.yield()
        container.update(1 / 60)
        container.layoutIfNeeded()
        #expect(tree.findNodyByAccessibilityIdentifier("Page.0") != nil)
        press(.began)
        press(.ended)
        container.update(1 / 60)
        container.layoutIfNeeded()
        #expect(tree.findNodyByAccessibilityIdentifier("Page.1") != nil)
    }

    @Test
    func emptySceneHasDirectViewportModeAndHierarchyActions() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileSceneControls")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        var scene = EditorSceneModel.default(projectName: "Island")
        scene.selectEntity(nil)
        try scene.encodedYAML()
            .write(to: project.appendingPathComponent("Assets/Scenes/Island.ascn"), atomically: true, encoding: .utf8)
        let workspace = MobileEditorWorkspaceSession()
        try #require(workspace.openProject(at: project))
        workspace.showsProperties = true
        let original = try #require(workspace.workbench?.activeSceneDocument)

        let container = UIContainerView(rootView: HStack(spacing: 12) {
            MobileEditorSceneCanvas(workspace: workspace, play: {}, inspect: {})
                .frame(width: 248)
            MobileEditorSceneEditor(workspace: workspace, openFiles: {})
                .frame(width: 248)
        }.theme(.mobileStudio).environment(\.userInterfaceIdiom, .phone))
        container.userInterfaceIdiom = .phone
        container.frame = Rect(x: 0, y: 0, width: 508, height: 360)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        func tap(_ id: String) throws {
            let node = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier(id))
            let frame = node.visualAbsoluteFrame()
            #expect(frame.width >= 44 && frame.height >= 44)
            let point = Point(frame.midX, frame.midY)
            container.onTouchesEvent([TouchEvent(window: .empty, location: point, phase: .began, time: 0)])
            container.onTouchesEvent([TouchEvent(window: .empty, location: point, phase: .ended, time: 0)])
            container.update(1 / 60)
            container.layoutIfNeeded()
        }

        #expect(workspace.viewport.displayMode == .twoD)
        let tree = container.viewTree.rootNode
        let viewport = try #require(tree.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.Scene.Viewport")).visualAbsoluteFrame()
        let mode = try #require(tree.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.Scene.DisplayMode")).visualAbsoluteFrame()
        let play = try #require(tree.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.Scene.Play")).visualAbsoluteFrame()
        #expect(mode.minX >= viewport.minX && mode.maxX <= play.minX)
        #expect(play.width >= 44 && play.height >= 44 && play.maxX <= viewport.maxX)
        try tap("AdaEditor.Mobile.Scene.DisplayMode")
        #expect(workspace.viewport.displayMode == .threeD)
        try tap("AdaEditor.Mobile.Scene.DisplayMode")
        #expect(workspace.viewport.displayMode == .twoD)
        #expect(workspace.workbench?.activeSceneDocument?.id == original.id)
        #expect(workspace.workbench?.activeSceneDocument?.isDirty == false)
        #expect(workspace.inspector.selectedEntity == nil)
        try tap("AdaEditor.Mobile.Scene.ShowHierarchy")
        #expect(!workspace.showsProperties)
        // The observed panel switch is reconciled on the next UI update.
        for _ in 0..<4 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.Mobile.Scene.ShowHierarchy") == nil)
    }

    @Test
    func playControlsPauseResumeAndRestartTheSavedProject() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobilePlay")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        var metadata = try ProjectSystem.loadProject(at: root)
        metadata.run.destination = .iPadOS
        try ProjectSystem.saveProject(metadata, at: root)
        let url = root.appendingPathComponent("Assets/Scenes/Island.ascn")
        try SceneDocumentFormat.defaultSceneYAML(projectName: "Island").write(to: url, atomically: true, encoding: .utf8)
        try "// Add AdaScript systems for this game.\n".write(to: root.appendingPathComponent("Sources/Game.ada"), atomically: true, encoding: .utf8)
        let workspace = MobileEditorWorkspaceSession()
        try #require(workspace.openProject(at: root))
        let workbench = try #require(workspace.workbench)
        let scene = try #require(workbench.activeSceneDocument)
        workbench.addEntity(to: scene.id)
        try #require(workspace.saveIfNeeded())
        let compiled = try await EditorMobileAgentToolService(projectURL: root).buildForPlay()
        let preparation = MobileEditorPlayPreparation()
        do {
            _ = try await preparation.run(preview: true) {
                preparation.cancelPreview()
                return compiled
            }
            Issue.record("A dismissed preview should not present a stale build")
        } catch is CancellationError {}
        let artifact = try await preparation.run {
            preparation.cancelPreview()
            return compiled
        }
        #expect(artifact.sceneModel?.entities.count == workbench.activeSceneDocument?.sceneModel?.entities.count)
        let runtime = try EditorAdaScriptProjectRuntimeSession(artifact: artifact, mobileControls: true)
        let original = runtime.view.performanceSession
        let controls = try #require(runtime.playback)
        let app = AppWorlds(main: World(name: "Island"))
        controls.attachPlaytest(to: app)
        controls.togglePause()
        #expect(controls.isPaused && !controls.inputEnabled)
        runtime.setPreviewVisible(false)
        runtime.setPreviewVisible(true)
        #expect(controls.isPaused)
        controls.togglePause()
        #expect(!controls.isPaused && controls.inputEnabled)
        runtime.setPreviewVisible(false)
        #expect(controls.isPaused)
        runtime.setPreviewVisible(true)
        #expect(!controls.isPaused)
        #expect(runtime.view.performanceSession === original)
        try runtime.restart()
        #expect(runtime.view.performanceSession !== original)
        #expect(runtime.playback !== controls)
        #expect(!controls.isReady)
        #expect(runtime.playback?.isPaused == false)
        #expect(workbench.performDocumentHistory(redo: false))
    }

    @Test
    func inspectorCommitWritesThroughToTheSelectedEntityAndHistory() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileTransforms")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Assets/Scenes/Island.ascn")
        var scene = try EditorSceneModel.decode(from: SceneDocumentFormat.defaultSceneYAML(projectName: "Island"))
        let child = scene.addEntity(name: "Portal")
        try scene.encodedYAML().write(to: url, atomically: true, encoding: .utf8)
        let session = MobileEditorWorkspaceSession()
        try #require(session.openProject(at: root))
        let model = try #require(session.workbench)
        let canvas = MobileEditorSceneCanvas(workspace: session, play: {}, inspect: {})
        let container = UIContainerView(rootView: canvas)
        container.frame = Rect(x: 0, y: 0, width: 390, height: 360)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let inspector = session.inspector
        #expect(inspector.selectedEntity?.editorID == child.id)
        let field = try #require(inspector.transformFields.first { $0.field.key == "position" })
        let axis = inspector.transformVectorAxisBinding(field: field, axisIndex: 0)
        axis.wrappedValue = "7.5"
        func savedX() throws -> String? {
            let disk = try EditorSceneModel.decode(from: String(contentsOf: url, encoding: .utf8))
            let entity = try #require(disk.entities.first { $0.id == child.id })
            let transform = try #require(entity.components[EditorBuiltInComponentType.transform])
            return field.field.displayValue(in: transform).split(separator: ",").first.map(String.init)
        }
        #expect(try savedX().flatMap(Double.init) == 7.5)
        #expect(model.performDocumentHistory(redo: false))
        #expect(try savedX().flatMap(Double.init) == 0)
        #expect(model.performDocumentHistory(redo: true))
        #expect(try savedX().flatMap(Double.init) == 7.5)
    }

    private func makeProject() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MobileWorkspace-\(UUID())")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets/Scenes"), withIntermediateDirectories: true)
        var metadata = ProjectSystem.defaultProject(projectName: "Island", buildSystem: .adaScript)
        metadata.runtime.entry = .init(scene: "Assets/Scenes/Island.ascn")
        try ProjectSystem.saveProject(metadata, at: root)
        return root
    }
}

private struct MobileTabFixture: View {
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", value: 0) { Color.black.accessibilityIdentifier("Page.0") }
            Tab("Files", value: 1) { Color.black.accessibilityIdentifier("Page.1") }
        }
        .tabViewPosition(.bottom)
        .tabViewStyle(MobileEditorNavigation(sideStyle: LiquidGlassTabBarStyle()))
    }
}
