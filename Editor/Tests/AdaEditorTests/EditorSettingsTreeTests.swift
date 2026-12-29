@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@Suite("Settings tree", .serialized)
@MainActor
struct EditorSettingsTreeTests {
    #if os(macOS) || os(Windows)
        @Test("Graphics belongs to global settings even before opening a project")
        func globalGraphicsPage() {
            for context in [nil, EditorViewModel(project: nil)] {
                let settings = EditorSettingsWindowViewModel(editorViewModel: context, selectedSection: .general)
                #expect(settings.pages(in: .general).contains("GRAPHICS"))
                #expect(!settings.pages(in: .project).contains("GRAPHICS"))
            }
        }
    #endif

    #if os(macOS) || os(Windows) || os(Linux)
        @Test("Image provider settings are reachable with an open project")
        func imageGenerationPage() async throws {
            if unsafe RenderEngine.shared == nil {
                unsafe RenderEngine.configurations.preferredBackend = .headless
                RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "ImageProviderSettings")))
            }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("ImageProviderSettings-\(UUID())", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let project = try EditorProjectStore(storageURL: root.appendingPathComponent("projects.json"))
                .createProject(named: "ImageProvider", at: root, template: .adaScript)
            let model = EditorSettingsWindowViewModel(editorViewModel: EditorViewModel(project: project), selectedSection: .agent)
            let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
            container.frame = Rect(x: 0, y: 0, width: 1000, height: 720)
            container.bounds.size = container.frame.size
            container.layoutIfNeeded()
            let page = UINodeSelector.accessibilityIdentifier("AdaEditor.Settings.Page.\(EditorSettingsPage.imageGeneration)")
            _ = try container.uiScrollToNode(matching: page)
            _ = try container.uiTapNode(matching: page)
            for _ in 0..<10 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
            #expect(model.selectedPage == EditorSettingsPage.imageGeneration)
            #expect(model.scopeTitle == project.name)
            _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.ImageGeneration.Provider"))
        }
    #endif

    @Test("Space-dot controls are reachable from the settings sidebar", arguments: [false, true])
    func opensEditorDisplay(hasProjectContext: Bool) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "EditorDisplayNavigation")))
        }
        let model = EditorSettingsWindowViewModel(
            editorViewModel: hasProjectContext ? EditorViewModel(project: nil) : nil,
            selectedSection: .general
        )
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1_000, height: 720)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Page.\(EditorSettingsPage.editorDisplay)"))
        for _ in 0..<10 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        #expect(model.selectedPage == EditorSettingsPage.editorDisplay)
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.SpaceMarkers"))
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.IndentationGuides"))
    }

    @Test("Nested selection filters the settings page and sections can collapse")
    func selectsAndCollapses() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SettingsTree")))
        }
        let model = EditorSettingsWindowViewModel(editorViewModel: EditorViewModel(project: nil), selectedSection: .general)
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1000, height: 720)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Page.EDITOR FONT"))
        for _ in 0..<10 {
            await Task.yield()
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
        #expect(model.selectedPage == "EDITOR FONT")
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.APPEARANCE")).isEmpty)
        let group = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.EDITOR FONT"))
        #expect(group.absoluteFrame.minX < 250)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Section.General"))
        for _ in 0..<10 {
            await Task.yield()
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
        #expect(model.collapsedSections.contains(.general))
        #expect(model.selectedPage == "EDITOR FONT")
        #expect(model.selectedSection == .general)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Settings.Page.EDITOR FONT")).isEmpty)
        model.searchText = "syntax"
        #expect(model.filteredSections == [.general])
        #expect(model.visiblePages(in: .general) == ["SYNTAX APPEARANCE"])
    }

    @Test("Changing sections clears nested selection without resetting drafts")
    func preservesDrafts() {
        let model = EditorSettingsWindowViewModel(editorViewModel: EditorViewModel(project: nil), selectedSection: .general)
        model.codeFontSize = 19
        model.selectPage("EDITOR FONT", in: .general)
        model.selectPage("CONTEXT", in: .agent)
        #expect(model.selectedSection == .agent)
        #expect(model.showsPage("CONTEXT"))
        #expect(!model.showsPage("PERMISSIONS"))
        model.selectedSection = .general
        #expect(model.selectedPage == "ADA CLOUD")
        #expect(model.codeFontSize == 19)
    }

    @Test("Settings presentation can target the runtime entry page")
    func targetsRuntimeEntryPage() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("RuntimeEntrySettings-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let project = try EditorProjectStore(storageURL: rootURL.appendingPathComponent("projects.json"))
            .createProject(named: "RuntimeEntry", at: rootURL, template: .adaScript)
        let editor = EditorViewModel(project: project)
        let model = EditorSettingsWindowViewModel(
            editorViewModel: editor,
            selectedSection: .project,
            selectedPage: EditorSettingsPage.runtimeEntry
        )

        #expect(model.selectedSection == .project)
        #expect(model.selectedPage == EditorSettingsPage.runtimeEntry)
        #expect(model.showsPage(EditorSettingsPage.runtimeEntry))
    }

    @Test("Collapsible headers only change expansion, including during search")
    func headersDoNotNavigate() {
        let model = EditorSettingsWindowViewModel(editorViewModel: nil, selectedSection: .general)
        #expect(model.selectedPage == "ADA CLOUD")
        model.activateSection(.agent)
        #expect(model.collapsedSections.contains(.agent))
        #expect(model.selectedSection == .general)
        #expect(model.selectedPage == "ADA CLOUD")
        model.activateSection(.agent)
        #expect(!model.collapsedSections.contains(.agent))
        #expect(model.selectedPage == "ADA CLOUD")
        model.searchText = "agent"
        model.activateSection(.agent)
        #expect(model.collapsedSections.contains(.agent))
        model.activateSection(.notifications)
        #expect(model.selectedSection == .notifications)
        #expect(model.selectedPage == nil)
    }

    @Test("No-project Cloud and Appearance occupy separate pages")
    func noProjectPagesDoNotOverlap() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "CloudSettingsLayout")))
        }
        let model = EditorSettingsWindowViewModel(editorViewModel: nil, selectedSection: .general)
        model.searchText = "Ada Cloud"
        #expect(model.filteredSections == [.general])
        #expect(model.visiblePages(in: .general) == ["ADA CLOUD"])
        model.searchText = ""
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1000, height: 720)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let card = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Cloud.AccountCard"))
        let signedIn = EditorCloudAccount.shared.accountID != nil
        let signIn = UINodeSelector.accessibilityIdentifier("AdaEditor.Cloud.SignIn")
        let identity = UINodeSelector.accessibilityIdentifier("AdaEditor.Cloud.AccountIdentity")
        let title = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.ADA CLOUD"))
        #expect(card.absoluteFrame.minY >= title.absoluteFrame.maxY)
        #expect(container.uiFindNodes(matching: signIn).count == (!signedIn && EditorCloudAccount.supportsSignIn ? 1 : 0))
        #expect(container.uiFindNodes(matching: identity).count == (signedIn ? 1 : 0))
        if signedIn || EditorCloudAccount.supportsSignIn {
            let content = try container.uiNode(matching: signedIn ? identity : signIn)
            #expect(content.absoluteFrame.minY >= card.absoluteFrame.minY)
            #expect(content.absoluteFrame.maxY <= card.absoluteFrame.maxY)
        }
        #expect(card.absoluteFrame.size.height > 90)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.APPEARANCE")).isEmpty)
        model.selectPage("APPEARANCE", in: .general)
        for _ in 0..<10 {
            await Task.yield()
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
        #expect(container.uiFindNodes(matching: signIn).isEmpty)
        #expect(container.uiFindNodes(matching: identity).isEmpty)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Cloud.AccountCard")).isEmpty)
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.APPEARANCE"))
    }

    @Test("Project context stays pinned to the bottom of the settings sidebar")
    func projectContextStaysAtSidebarBottom() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SettingsSidebarLayout")))
        }
        let model = EditorSettingsWindowViewModel(editorViewModel: EditorViewModel(project: nil), selectedSection: .general)
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1000, height: 720)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        let context = try container.uiNode(
            matching: .accessibilityIdentifier(EditorSettingsWindowView.sidebarContextAccessibilityIdentifier)
        )
        #expect(abs(context.absoluteFrame.maxY - container.bounds.height) < 0.5)
    }

    @Test("Project settings pages start at the same vertical position")
    func projectPagesStayTopAligned() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SettingsPageAlignment")))
        }
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsPageAlignment-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let project = try EditorProjectStore(storageURL: rootURL.appendingPathComponent("projects.json"))
            .createProject(named: "SettingsPageAlignment", at: rootURL, template: .adaScript)
        let model = EditorSettingsWindowViewModel(editorViewModel: EditorViewModel(project: project), selectedSection: .project)
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1000, height: 720)
        container.bounds.size = container.frame.size

        let extensionInstaller = UINodeSelector.accessibilityIdentifier("studio.native-extensions.install")
        func showPage(_ page: String) async {
            model.selectPage(page, in: .project)
            for _ in 0..<10 {
                await Task.yield()
                container.update(1.0 / 60.0)
                container.layoutIfNeeded()
            }
        }

        var pageTopPositions: [Float] = []
        for page in ["PROJECT", "FEATURE PLUGINS", "BUILD FILE SELECTION", "RUN DESTINATION"] {
            await showPage(page)
            let group = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Group.\(page)"))
            pageTopPositions.append(group.absoluteFrame.minY)
            #expect(container.uiFindNodes(matching: extensionInstaller).isEmpty)
        }

        let firstPageTop = try #require(pageTopPositions.first)
        #expect(pageTopPositions.allSatisfy { abs($0 - firstPageTop) < 1 })

        #if (os(Windows) && arch(x86_64)) || (os(Linux) && arch(x86_64)) || os(macOS)
            #expect(model.pages(in: .project).contains(EditorSettingsPage.nativeExtensions))
            await showPage(EditorSettingsPage.nativeExtensions)
            _ = try container.uiNode(matching: extensionInstaller)
        #endif
    }
}
