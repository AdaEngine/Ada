#if os(macOS) && canImport(SAGAMetal)
    @testable import AdaEditor
    @_spi(AdaEngine) import AdaEngine
    @_spi(Internal) @testable import AdaUI
    import Foundation
    import Math
    import Testing

    /// Run separately so the SAGA snapshot renderer owns the graphics device.
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ADA_MOBILE_SNAPSHOTS"] != nil))
    struct MobileWorkspaceSnapshotTests {
        @Test
        func phoneScreens() async throws {
            let path = try #require(ProcessInfo.processInfo.environment["ADA_MOBILE_SNAPSHOTS"])
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let root = output.appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let renderer = try EditorUISnapshotRenderer()
            let projects = ["Skybound", "Storm Pass", "Tiny Garden"].map {
                MobileEditorProject(id: UUID(), title: $0, prompt: nil, lastOpenedAt: Date(timeIntervalSince1970: 1_798_000_000))
            }
            let project = try #require(projects.first)
            let sampleImages = ProcessInfo.processInfo.environment["ADA_MOBILE_PREVIEWS"]?.split(separator: ":") ?? []
            for (record, image) in zip(projects, sampleImages) {
                let folder = root.appendingPathComponent(record.id.uuidString).appendingPathComponent(".ada")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: URL(fileURLWithPath: String(image)), to: folder.appendingPathComponent("preview.png"))
            }

            func capture(_ view: some View, size: Size, name: String) async throws {
                let container = UIContainerView(rootView: AnyView(view.environment(\.userInterfaceIdiom, .phone).theme(.mobileStudio)))
                container.userInterfaceIdiom = .phone
                container.frame = Rect(origin: .zero, size: size)
                container.bounds.size = size
                container.layoutIfNeeded()
                for _ in 0..<4 {
                    container.update(1 / 60)
                    container.layoutIfNeeded()
                    await Task.yield()
                }
                let image = try await renderer.render(container)
                #expect(image.width == Int(size.width))
                #expect(image.height == Int(size.height))
                try image.writePNG(to: output.appendingPathComponent(name + ".png"))
            }

            let library = MobileEditorHomeTabs(
                studio: NavigationStack {
                    MobileEditorProjectsScreen(
                        projects: projects,
                        projectDirectory: { root.appendingPathComponent($0.uuidString) },
                        searching: .constant(false),
                        create: {},
                        open: { _ in }
                    ).navigationTitle("Ada Studio")
                },
                playingGame: .constant(nil)
            )
            try await capture(library, size: Size(width: 402, height: 820), name: "library")

            let workspace = MobileEditorWorkspaceSession()
            let events = [
                EditorAgentEvent(kind: .message, message: .init(role: .user, segments: [.init(kind: .text, text: "Light the portal path.")])),
                EditorAgentEvent(kind: .message, message: .init(role: .assistant, segments: [.init(kind: .text, text: "Added two lanterns beside the path.")]))
            ]
            func workspaceView(_ tab: MobileEditorWorkspaceTab, changes: [EditorAgentEvent] = []) -> some View {
                MobileEditorWorkspaceView(
                    selection: .constant(tab),
                    workspace: workspace,
                    promptDraft: .constant(""),
                    isComposerPresented: false,
                    pendingAttachments: [],
                    chatEvents: events + changes,
                    sessionID: "preview",
                    previousSession: nil,
                    resumePreviousSession: {},
                    agentStatus: nil,
                    agentActivityState: .idle,
                    agentActivityID: nil,
                    preparePlay: {},
                    onOpenFile: { _ in },
                    openPrompt: {},
                    openVoice: {},
                    embeddedRuntime: nil,
                    prepareEmbeddedPlay: {},
                    topAccessory: AnyView(EmptyView()),
                    inlineComposer: AnyView(MobileEditorInlineComposer(
                        text: .constant(""),
                        attachmentURLs: [],
                        isWorking: false,
                        removeAttachment: { _ in },
                        pasteImages: { false },
                        addAttachment: {},
                        submit: {},
                        voice: {}
                    ))
                )
            }
            try await capture(workspaceView(.build), size: Size(width: 390, height: 760), name: "assistant")
            try await capture(workspaceView(.scene), size: Size(width: 390, height: 760), name: "unavailable")
            let directory = root.appendingPathComponent(project.id.uuidString)
            try FileManager.default.createDirectory(at: directory.appendingPathComponent("Assets/Scenes"), withIntermediateDirectories: true)
            var metadata = ProjectSystem.defaultProject(projectName: project.title, buildSystem: .adaScript)
            metadata.runtime.entry = .init(scene: SceneDocumentFormat.defaultScenePath)
            try ProjectSystem.saveProject(metadata, at: directory)
            EditorComponentRegistry.registerBuiltIns()
            var sampleScene = EditorSceneModel.default(projectName: project.title)
            sampleScene.entities[0].components[EditorBuiltInComponentType.transform]?["position"] = .array([
                .double(-12.5), .double(0.707), .double(0)
            ])
            try sampleScene.encodedYAML()
                .write(to: directory.appendingPathComponent(SceneDocumentFormat.defaultScenePath), atomically: true, encoding: .utf8)
            try #require(workspace.openProject(at: directory))
            let script = directory.appendingPathComponent("Sources/Game.ada")
            try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "// Game".write(to: script, atomically: true, encoding: .utf8)
            let edits = EditorAgentEvent(
                kind: .toolCall,
                toolCall: .init(
                    id: "edit",
                    title: "Edit",
                    kind: "edit",
                    status: .completed,
                    content: [
                        .init(kind: .diff, path: SceneDocumentFormat.defaultScenePath, newText: "changed"),
                        .init(kind: .diff, path: "Sources/Game.ada", newText: "// Game")
                    ],
                    locations: []
                )
            )
            try await capture(workspaceView(.build, changes: [edits]), size: Size(width: 350, height: 680), name: "changes")
            let permission = EditorAgentPermissionRequest(
                id: "request",
                summary: "Sources/Game.ada",
                toolCallID: "edit",
                options: [.init(id: "allow", name: "Allow once", kind: "allow_once")],
                state: .pending,
                selectedOptionID: nil
            )
            let request = EditorAgentEvent(kind: .permission, permission: permission)
            try await capture(
                VStack(spacing: 12) {
                    EditorAgentEventCard(event: edits, viewModel: nil)
                    EditorAgentEventCard(event: request, viewModel: nil)
                    VStack(spacing: 8) {
                        MobileEditorPrimaryButton(title: "Allow once") {}
                        MobileEditorPrimaryButton(title: "Decline") {}
                    }
                }
                .padding(16)
                .background(Color.black),
                size: Size(width: 320, height: 300),
                name: "permission"
            )
            try await capture(workspaceView(.files), size: Size(width: 390, height: 760), name: "files")
            try await capture(MobileEditorSceneEditor(workspace: workspace, openFiles: {}), size: Size(width: 350, height: 310), name: "hierarchy")
            let document = try #require(workspace.workbench?.activeSceneDocument)
            let model = try #require(document.sceneModel)
            workspace.showsProperties = true
            workspace.inspector.selectEntity(nil)
            try await capture(
                MobileEditorSceneEditor(workspace: workspace, openFiles: {}),
                size: Size(width: 248, height: 260),
                name: "inspector-empty"
            )
            workspace.inspector.selectEntity(workspace.viewport.selectedEntityViewModel(editorID: model.editor?.selectedEntity, model: model))
            try await capture(MobileEditorSceneEditor(workspace: workspace, openFiles: {}), size: Size(width: 326, height: 400), name: "inspector")
            try await capture(workspaceView(.scene), size: Size(width: 844, height: 390), name: "landscape")
            try await capture(workspaceView(.scene), size: Size(width: 390, height: 760), name: "portrait")
            try await capture(workspaceView(.scene), size: Size(width: 320, height: 568), name: "narrow")
            workspace.showsProperties = false
            try await capture(
                workspaceView(.scene)
                    .environment(\.horizontalSizeClass, .compact)
                    .environment(\.displaySafeAreaInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)),
                size: Size(width: 466, height: 678),
                name: "cover"
            )
            try await capture(
                workspaceView(.build)
                    .environment(\.horizontalSizeClass, .regular)
                    .environment(\.deviceHinge, DeviceHinge(status: .partiallyOpen, angle: .pi / 2)),
                size: Size(width: 669, height: 951),
                name: "tabletop"
            )
            try await capture(
                workspaceView(.build)
                    .environment(\.horizontalSizeClass, .regular)
                    .environment(\.displaySafeAreaInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)),
                size: Size(width: 951, height: 669),
                name: "duo"
            )
            try await capture(
                workspaceView(.build)
                    .environment(\.horizontalSizeClass, .regular)
                    .environment(\.displaySafeAreaInsets, EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0)),
                size: Size(width: 951, height: 669),
                name: "left-rail"
            )
            try await capture(
                workspaceView(.build)
                    .environment(\.horizontalSizeClass, .regular),
                size: Size(width: 669, height: 951),
                name: "tall"
            )
        }
    }
#endif
