@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite("Studio launcher theme", .serialized)
struct ProjectOpeningThemeTests {
    private let model: ProjectOpeningViewModel

    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "LauncherTheme")))
        }
        let registry = FileManager.default.temporaryDirectory.appendingPathComponent("LauncherTheme-\(UUID()).json")
        model = ProjectOpeningViewModel(store: EditorProjectStore(storageURL: registry, distribution: .standalone))
    }

    @Test("The start window draws the same panels and compact controls as the workspace")
    func workspaceChrome() throws {
        let container = mount()
        let sidebar = try container.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.sidebar))
        let search = try container.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.search))
        let create = try container.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.createProject))
        let metrics = AdaEngineStyleLayoutMetrics(size: container.bounds.size)
        #expect(sidebar.absoluteFrame.width == metrics.toolStripWidth)
        #expect((26...32).contains(search.absoluteFrame.height))
        #expect((26...32).contains(create.absoluteFrame.height))
        checkSurfaces(container)
    }

    @Test("The form header and account actions align without taking space from the last field")
    func creationHeaderAndActions() throws {
        model.beginCreateNewProject()
        let container = mount()
        let header = try container.uiNode(matching: .accessibilityIdentifier("AdaUI.NavigationBar.Title")).absoluteFrame
        let credits = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Cloud.AICredits.Counter")).absoluteFrame
        let actions = try container.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.createActions)).absoluteFrame
        let name = try container.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.projectName)).absoluteFrame
        #expect(abs(header.midY - credits.midY) <= 1)
        #expect(credits.minX > header.maxX)
        #expect(name.height <= 56)
        #expect(actions.height <= 32)
        if model.newProjectSourceControl == .lore {
            let help = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectOpening.Lore.LearnMore"))
            #expect(help.absoluteFrame.maxY < actions.minY)
        }
        checkSurfaces(container)
    }

    @Test("The full Templates tooltip fits outside the tool strip without moving the explorer")
    func sectionTooltip() async throws {
        let container = mount()
        let explorerID = UINodeSelector.accessibilityIdentifier(ProjectOpeningAccessibility.explorer)
        let explorer = try container.uiNode(matching: explorerID).absoluteFrame
        let button = UINodeSelector.accessibilityIdentifier("AdaEditor.ToolStrip.launcher.templates")
        let target = try container.uiNode(matching: button).absoluteFrame
        let pointer = Point(target.midX, target.midY)
        container.onMouseEvent(MouseEvent(window: .empty, button: .none, mousePosition: pointer, phase: .changed, modifierKeys: [], time: 0))
        let tooltip = UINodeSelector.accessibilityIdentifier("AdaEditor.ToolStrip.Tooltip.launcher.templates")
        for _ in 0..<12 where container.uiFindNodes(matching: tooltip).isEmpty {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        let frame = try container.uiNode(matching: tooltip).absoluteFrame
        #expect(frame.minX >= explorer.minX)
        #expect(frame.width > target.width)
        #expect(frame.maxX <= explorer.maxX)
        #expect(try container.uiNode(matching: explorerID).absoluteFrame == explorer)
        _ = try container.uiTapNode(matching: button)
        #expect(model.selectedSection == .templates)
    }

    @Test("Examples keep project search geometry and use a compact pair of actions")
    func catalogChrome() throws {
        let projects = mount()
        let search = try projects.uiNode(matching: .accessibilityIdentifier(ProjectOpeningAccessibility.search))
        let sample = example("Arena", tag: "2D")
        model.examples.items = [sample]
        model.examples.selected = sample
        model.selectSection(.samples)
        let catalog = mount()
        let field = try catalog.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.ExampleSearch"))
        let download = try catalog.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.DownloadExample"))
        let refresh = try catalog.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.RefreshExamples"))
        #expect(field.absoluteFrame == search.absoluteFrame)
        #expect(download.absoluteFrame.midY == refresh.absoluteFrame.midY)
        #expect(download.absoluteFrame.maxX < refresh.absoluteFrame.minX)
        #expect((26...32).contains(download.absoluteFrame.height))
        checkSurfaces(catalog)
    }

    @Test("The visible sample, selected row and download target stay in sync when filtering")
    func filteringExamples() {
        let arena = example("Arena", tag: "2D")
        let tower = example("Tower", tag: "3D")
        model.examples.items = [arena, tower]
        model.examples.selected = arena
        model.selectSection(.samples)
        model.examples.query = "3d"
        #expect(model.examples.selected?.id == tower.id)
        model.examples.query = "missing"
        #expect(model.examples.selected == nil)
        let empty = mount()
        #expect(empty.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Launcher.DownloadExample")).isEmpty)
        model.examples.query = ""
        #expect(model.examples.selected?.id == arena.id)
    }

    @Test("Keyboard selection in the launcher uses the shared project type menu")
    func projectTypeKeyboard() throws {
        var menu: ContextMenuPresentation?
        let previous = ContextMenuPresentationCenter.present
        ContextMenuPresentationCenter.present = { menu = $0 }
        defer { ContextMenuPresentationCenter.present = previous }
        model.beginCreateNewProject()
        let container = mount()
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Enum.Toggle")
        _ = try container.uiFocusNode(matching: selector)
        container.onKeyEvent(KeyEvent(window: RID(), keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
        #expect(menu?.items.filter(\.isSelected).map(\.title) == [model.selectedTemplate.displayName])
        let swift = try #require(menu?.items.first { $0.title == EditorProjectTemplate.adaScriptWithSwift.displayName }?.action)
        swift()
        #expect(model.selectedTemplate == .adaScriptWithSwift)
    }

    @Test("Touch targets in the shared tablet layout have at least 44 points")
    func tabletLayout() throws {
        model.beginCreateNewProject()
        let container = UIContainerView(
            rootView: ProjectOpeningView(autoOpenLastProject: false, viewModel: model).environment(\.userInterfaceIdiom, .pad)
        )
        container.frame = Rect(x: 0, y: 0, width: 834, height: 1194)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        for id in [
            ProjectOpeningAccessibility.search, ProjectOpeningAccessibility.packageToggle, "AdaEditor.Enum.Toggle",
            ProjectOpeningAccessibility.gitToggle, ProjectOpeningAccessibility.createActions, "AdaEditor.Cloud.AICredits.Counter",
        ] {
            let frame = try container.uiNode(matching: .accessibilityIdentifier(id)).absoluteFrame
            #expect(frame.width >= 44 && frame.height >= 44, "\(id) has frame \(frame)")
        }
    }

    private func example(_ title: String, tag: String) -> EditorExampleCatalog.Item {
        EditorExampleCatalog.Item(
            id: title.lowercased(),
            kind: "sample",
            title: title,
            description: "A complete game.",
            path: "Samples/\(title)",
            preview: "Assets/Previews/\(title).png",
            archive: "\(title).zip",
            tags: ["AdaScript", tag, "Desktop"]
        )
    }

    private func mount() -> UIContainerView<ProjectOpeningView> {
        let container = UIContainerView(rootView: ProjectOpeningView(autoOpenLastProject: false, viewModel: model))
        container.frame = Rect(x: 0, y: 0, width: 1024, height: 700)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        return container
    }

    private func checkSurfaces<Content: View>(_ container: UIContainerView<Content>) {
        let graphics = UIGraphicsContext()
        container.draw(in: container.bounds, with: graphics)
        let commands = graphics.getDrawCommands()
        let fills: [Color] = commands.compactMap { command in
            switch command {
            case let .drawPath(_, _, .fill(color)), let .drawQuad(_, _, color): color
            default: nil
            }
        }
        let colors = Theme.adaEditor.editorColors
        #expect(fills.contains(colors.background))
        #expect(fills.contains(colors.surfaceElevated))
        #expect(!fills.contains(AdaColorPalette.window))
        #expect(!fills.contains(AdaColorPalette.accentViolet))
        let drawsGlass = commands.contains { command in
            if case .drawGlassRect = command {
                return true
            }
            return false
        }
        #expect(!drawsGlass)
    }
}
