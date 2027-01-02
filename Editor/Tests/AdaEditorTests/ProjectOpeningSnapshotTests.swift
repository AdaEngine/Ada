#if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
    @_spi(AdaEngine) import AdaEngine
    @_spi(Internal) @testable import AdaUI
    import Testing

    @testable import AdaEditor

    /// Run in a separate process with ADA_LAUNCHER_SNAPSHOTS set to the output directory.
    /// EditorUISnapshotRenderer selects Russian when ADA_SHADER_SNAPSHOT_LANGUAGE is ru.
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ADA_LAUNCHER_SNAPSHOTS"] != nil))
    struct ProjectOpeningSnapshotTests {
        @Test func launcher() async throws {
            let path = try #require(ProcessInfo.processInfo.environment["ADA_LAUNCHER_SNAPSHOTS"])
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let renderer = try EditorUISnapshotRenderer()
            let fixtures = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let games = fixtures.appendingPathComponent("Games", isDirectory: true)
            try FileManager.default.createDirectory(at: games, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: fixtures) }
            let store = EditorProjectStore(storageURL: fixtures.appendingPathComponent("recents.json"), distribution: .standalone)
            let model = ProjectOpeningViewModel(store: store)

            func mount(_ size: Size = Size(width: 1024, height: 700), tablet: Bool = false) -> UIContainerView<AnyView> {
                let content = ProjectOpeningView(autoOpenLastProject: false, viewModel: model)
                    .environment(\.userInterfaceIdiom, tablet ? .pad : .desktop)
                    .environment(\.windowCaption, WindowCaptionPresentation(isVisible: !tablet))
                let view = UIContainerView(rootView: AnyView(content))
                if tablet {
                    view.safeAreaInsets = EdgeInsets(top: 32, leading: 0, bottom: 20, trailing: 0)
                }
                view.frame = Rect(origin: .zero, size: size)
                view.bounds.size = size
                view.layoutIfNeeded()
                return view
            }

            func save(_ view: UIContainerView<AnyView>, _ name: String) async throws {
                let image = try await renderer.render(view)
                #expect(image.width == Int(view.frame.width))
                #expect(image.height == Int(view.frame.height))
                try image.writePNG(to: directory.appendingPathComponent(name + ".png"))
            }

            try await save(mount(), "empty")
            model.recentProjects = try ["Moonlight", "Star Quest", "Fold", "Unfold the World", "Skeletal Garden", "Долгая дорога через Северный океан и острова"].map { name in
                let path = name == "Moonlight" ? games.appendingPathComponent(name).path : try store.createProject(
                    named: name, at: games, template: name == "Fold" ? .adaScriptWithSwift : .adaScript, asPackage: false
                ).path
                return EditorProjectReference(name: name, path: path, lastOpenedAt: Date())
            }
            await model.refreshProjectAvailability()
            let landing = mount()
            try await save(landing, "projects")
            let footer = try landing.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.OpenPackage")).absoluteFrame
            let last = try #require(model.recentProjects.last)
            let row = try landing.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.Project.\(last.id)")).absoluteFrame
            #expect(footer.minY > landing.bounds.height / 2)
            #expect(row.height > 0 && row.maxY <= footer.minY)
            let templates = try landing.uiNode(matching: .accessibilityIdentifier("AdaEditor.ToolStrip.launcher.templates")).absoluteFrame
            landing.onMouseEvent(MouseEvent(window: .empty, button: .none, mousePosition: Point(templates.midX, templates.midY), phase: .changed, modifierKeys: [], time: 0))
            landing.layoutIfNeeded()
            try await save(landing, "tooltip")
            let create = try landing.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.createProject)).absoluteFrame
            let point = Point(create.midX, create.midY)
            for (phase, name) in [(MouseEvent.Phase.changed, "hover"), (.began, "pressed")] {
                landing.onMouseEvent(MouseEvent(window: .empty, button: phase == .changed ? .none : .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
                landing.layoutIfNeeded()
                try await save(landing, name)
            }
            landing.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: .cancelled, modifierKeys: [], time: 0))

            model.beginCreateNewProject()
            model.newProjectSourceControl = .lore
            let creation = mount()
            try await save(creation, "new")
            let name = try creation.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.ProjectName.Input")).absoluteFrame
            let browse = try creation.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.Browse")).absoluteFrame
            #expect(abs(browse.maxX - name.maxX) <= 1)
            for phase in [MouseEvent.Phase.began, .ended] {
                creation.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: Point(name.midX, name.midY), phase: phase, modifierKeys: [], time: 0))
            }
            for _ in 0..<4 {
                await Task.yield()
                creation.layoutIfNeeded()
                creation.update(1 / 60)
            }
            try await save(creation, "focused")
            try await save(mount(Size(width: 834, height: 1194), tablet: true), "tablet")
            model.projectName = ""
            try await save(mount(), "validation")
            model.projectName = "My_Game"
            model.setProjectLocation(URL(fileURLWithPath: "D:/Development/Games", isDirectory: true))
            model.shouldCreateProjectPackage = true
            model.newProjectSourceControl = .git
            try await save(mount(Size(width: 1440, height: 900)), "wide")
            model.selectSection(.templates)
            try await save(mount(), "templates")
            model.beginCreateNewProject(template: .adaScriptWithSwift)
            try await save(mount(), "swift")
            try checkKeyboardMenu(mount(), model: model)
            model.selectSection(.samples)
            model.examples.loading = true
            try await save(mount(), "loading")
            model.examples.loading = false
            model.examples.message = L10n.text("Could not load examples. Check your connection and refresh the catalog.")
            try await save(mount(), "offline")
            model.examples.message = nil
            let sample = EditorExampleCatalog.Item(
                id: "fold",
                kind: "sample",
                title: "Fold",
                description: "Fold the level to connect platforms and guide the character to the exit.",
                path: "Samples/Fold",
                preview: "Assets/Previews/Fold.png",
                archive: "Fold.zip",
                tags: ["AdaScript", "Swift", "2D", "Platformer", "Physics", "Input", "Desktop"]
            )
            let immersive = EditorExampleCatalog.Item(
                id: "immersive-garden",
                kind: "example",
                title: "Immersive Garden",
                description: "Explore a garden in an immersive space.",
                path: "Examples/ImmersiveGarden",
                preview: "Assets/Previews/ImmersiveGarden.png",
                archive: "ImmersiveGarden.zip",
                tags: ["Swift", "3D", "visionOS"]
            )
            model.examples.items = [sample, immersive]
            model.examples.selected = sample
            try await save(mount(), "examples")
            model.examples.downloading = true
            model.examples.message = L10n.text("Downloading \(sample.title)…")
            try await save(mount(), "downloading")
            model.examples.downloading = false
            model.examples.message = nil
            model.examples.selected = immersive
            try await save(mount(), "immersive")
            model.examples.query = "unknown"
            try await save(mount(), "no-matches")
            model.selectSection(.projects)
            model.selectProject(last)
            try await save(mount(), "metadata")
            try checkCommands(model)
        }

        /// Route external actions to a recorder so this test never opens a browser or a system picker.
        private func checkCommands(_ model: ProjectOpeningViewModel) throws {
            let layout = ProjectOpeningLayout(touch: false)
            var destinations: [ProjectOpeningLink] = []
            var pickerRequests = 0
            func panel(_ content: some View) -> UIContainerView<AnyView> {
                let view = UIContainerView(rootView: AnyView(content.theme(.adaEditor)))
                view.frame = Rect(x: 0, y: 0, width: 672, height: 632)
                view.bounds.size = view.frame.size
                view.layoutIfNeeded()
                return view
            }

            model.selectSection(.projects)
            let landing = panel(ProjectOpeningLanding(
                viewModel: model,
                layout: layout,
                logo: nil,
                openProject: { pickerRequests += 1 },
                openLink: { destinations.append($0) }
            ))
            for id in ["Launcher.OpenProject", "Documentation.Open", "Launcher.Issues", "Launcher.Support", "Launcher.Repository", "Launcher.CreateProject"] {
                _ = try landing.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.\(id)"))
            }
            #expect(pickerRequests == 1)
            #expect(model.isCreatingNewProject)
            let initiallyPackaged = model.shouldCreateProjectPackage
            model.newProjectSourceControl = .lore
            let form = panel(ProjectOpeningCreation(viewModel: model, layout: layout, openLink: { destinations.append($0) }))
            _ = try form.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.ProjectOpening.Lore.LearnMore"))
            #expect(destinations == [.documentation, .issues, .support, .repository, .lore])
            _ = try form.uiTapNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.packageToggle))
            #expect(model.shouldCreateProjectPackage != initiallyPackaged)
            _ = try form.uiTapNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.gitToggle))
            #expect(model.newProjectSourceControl == .git)
            _ = try form.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.ProjectOpening.SourceControl.none"))
            #expect(model.newProjectSourceControl == nil)
            model.operationErrorMessage = "Location unavailable"
            _ = try form.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.Cancel"))
            #expect(!model.isCreatingNewProject && model.operationErrorMessage == nil)
        }

        private func checkKeyboardMenu(_ view: UIContainerView<AnyView>, model: ProjectOpeningViewModel) throws {
            let previousManager = UIWindowManager.shared ?? UIWindowManager()
            let present = ContextMenuPresentationCenter.present
            let dismiss = ContextMenuPresentationCenter.dismissAll
            let interaction = ContextMenuPresentationCenter.dismissForInteraction
            let deactivation = ContextMenuPresentationCenter.dismissForDeactivation
            let viewportChange = ContextMenuPresentationCenter.dismissForViewportChange
            let selectionKey = ContextMenuPresentationCenter.handleSelectionKey
            UIWindowManager.setShared(LauncherSnapshotWindowManager())
            defer {
                _ = ContextMenuPresentationCenter.dismissAll?()
                ContextMenuPresentationCenter.present = present
                ContextMenuPresentationCenter.dismissAll = dismiss
                ContextMenuPresentationCenter.dismissForInteraction = interaction
                ContextMenuPresentationCenter.dismissForDeactivation = deactivation
                ContextMenuPresentationCenter.dismissForViewportChange = viewportChange
                ContextMenuPresentationCenter.handleSelectionKey = selectionKey
                UIWindowManager.setShared(previousManager)
            }
            let window = UIWindow(frame: view.frame)
            window.addSubview(view)
            ContextMenuPlugin().setup(in: AppWorlds(main: World()))
            _ = try view.uiFocusNode(matching: .accessibilityIdentifier("AdaEditor.Enum.Toggle"))
            func event(_ key: KeyCode) -> KeyEvent {
                KeyEvent(window: window.id, keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false)
            }
            view.onKeyEvent(event(.enter))
            let handle = try #require(ContextMenuPresentationCenter.handleSelectionKey)
            try #require(handle(event(.arrowUp), window))
            try #require(handle(event(.enter), window))
            #expect(model.selectedTemplate == .adaScript)
            #expect(window.subviews.count == 1)
        }
    }

    @MainActor
    private final class LauncherSnapshotWindowManager: UIWindowManager {
        override func showWindow(_: UIWindow, isFocused _: Bool) {}
        override func closeWindow(_: UIWindow) {}
        override func resizeWindow(_: UIWindow, size _: Size) {}
    }
#endif
