//
//  ProjectOpeningView.swift
//  AdaEngine
//

@_spi(AdaEngine) import AdaEngine

enum ProjectOpeningWindowConfiguration {
    static let isResizable = true
    static let hasShadow = true
}

enum ProjectOpeningAccessibility {
    static let sidebar = "AdaEditor.Launcher.Sidebar"
    static let explorer = "AdaEditor.Launcher.Explorer"
    static let detail = "AdaEditor.Launcher.Detail"
    static let search = "AdaEditor.Launcher.Search"
    static let createProject = "AdaEditor.Launcher.CreateProject"
    static let createHeader = "AdaEditor.Launcher.CreateHeader"
    static let createDescription = "AdaEditor.Launcher.CreateDescription"
    static let projectType = "AdaEditor.Launcher.ProjectType"
    static let projectName = "AdaEditor.Launcher.ProjectName"
    static let location = "AdaEditor.Launcher.Location"
    static let landingContent = "AdaEditor.Launcher.LandingContent"
    static let operationError = "AdaEditor.Launcher.OperationError"
    static let packageToggle = "AdaEditor.Launcher.PackageToggle"
    static let gitToggle = "AdaEditor.Launcher.GitToggle"
    static let createActions = "AdaEditor.Launcher.CreateActions"
}

struct ProjectOpeningView: View {
    @Environment(\.userInterfaceIdiom) private var userInterfaceIdiom

    let autoOpenLastProject: Bool
    let initiallyCreatingProject: Bool
    private let viewportHeight: Float?
    @State private var viewModel: ProjectOpeningViewModel
    @State private var didAttemptAutoOpenLastProject = false
    @State private var presentedSettingsSection: EditorSettingsSection?
    private let logoImage = ProjectOpeningAssets.loadAdaEngineLogo()
    private let theme = Theme.adaEditor

    private var layout: ProjectOpeningLayout { ProjectOpeningLayout(touch: userInterfaceIdiom != .desktop) }
    private var colors: EditorThemeColors { theme.editorColors }

    init(
        autoOpenLastProject: Bool = true,
        initiallyCreatingProject: Bool = false,
        viewModel: ProjectOpeningViewModel = ProjectOpeningViewModel(),
        viewportHeight: Float? = nil
    ) {
        self.autoOpenLastProject = autoOpenLastProject
        self.initiallyCreatingProject = initiallyCreatingProject
        self.viewportHeight = viewportHeight
        self._viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        HStack(spacing: 0) {
            projectExplorer.frame(height: viewportHeight)
            projectDetail
                .frame(height: viewportHeight)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityIdentifier(ProjectOpeningAccessibility.detail)
        }
        .padding(.leading, layout.stripWidth)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        // Paint tooltips after the adjacent scroll content, including its text.
        .overlay(anchor: .leading) { sidebar.frame(height: viewportHeight) }
        .foregroundColor(colors.text)
        .background { colors.background.ignoresSafeArea() }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewModel.projectBeingRenamed != nil },
                set: { if !$0 { viewModel.cancelRenamingProject() } }
            )
        ) {
            ProjectOpeningRenameDialog(viewModel: viewModel).theme(theme)
        }
        #if os(iOS) || os(visionOS)
            .fullScreenCover(item: $presentedSettingsSection) { section in
                EditorSettingsWindowView(
                    viewModel: EditorSettingsWindowViewModel(
                        editorViewModel: viewModel.selectedProject.map { EditorViewModel(project: $0) },
                        selectedSection: section
                    ),
                    showsCloseButton: true
                )
                .theme(theme)
            }
        #endif
        .menuBar(
            EditorMenuBar.makeMenus(includesAssetStore: false),
            foregroundColor: colors.text,
            backgroundColor: colors.surface
        )
        .theme(theme)
        .onChange(of: viewModel.projectToOpenInEditorToken) { _, _ in
            guard let project = viewModel.consumeProjectToOpenInEditor() else {
                return
            }
            ProjectEditorLauncher.openEditor(for: project)
        }
        .onAppear {
            let owner = viewModel
            let settings = $presentedSettingsSection
            let didRouteIncomingProject = EditorProjectOpenURLRouter.shared.attach(owner)
            EditorMenuCommandRouter.shared.install(owner: owner) { [weak owner] command in
                guard let owner else {
                    return false
                }
                switch command {
                case .showSettings, .showProjectSettings:
                    Self.presentSettings(command == .showSettings ? .general : .project, for: owner, selection: settings)
                case .newProject:
                    owner.beginCreateNewProject()
                case .openProject:
                    Self.openProjectPicker(for: owner)
                case .closeEditorTab:
                    EditorMenuCommandRouter.shared.perform(.closeEditor)
                default:
                    return false
                }
                return true
            }
            if initiallyCreatingProject {
                viewModel.beginCreateNewProject()
            }
            if !didRouteIncomingProject {
                openLastProjectOnLaunchIfNeeded()
            }
        }
        .task {
            while !Task.isCancelled {
                await viewModel.refreshProjectAvailability()
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
            }
        }
        .onDisappear {
            EditorProjectOpenURLRouter.shared.detach(viewModel)
            EditorMenuCommandRouter.shared.uninstall(owner: viewModel)
        }
    }

    private func openLastProjectOnLaunchIfNeeded() {
        guard autoOpenLastProject, !didAttemptAutoOpenLastProject else {
            return
        }
        didAttemptAutoOpenLastProject = true
        Task { @MainActor in
            _ = await viewModel.openLastProjectIfAvailable()
        }
    }

    private static func openProjectPicker(for model: ProjectOpeningViewModel) {
        ProjectOpenPicker.presentProjectPicker { [weak model] url in
            if let url { model?.openProject(at: url) }
        }
    }

    private func presentSettings(_ section: EditorSettingsSection) {
        Self.presentSettings(section, for: viewModel, selection: $presentedSettingsSection)
    }

    private static func presentSettings(_ section: EditorSettingsSection, for model: ProjectOpeningViewModel, selection: Binding<EditorSettingsSection?>) {
        #if os(iOS) || os(visionOS)
            selection.wrappedValue = section
        #elseif os(macOS) || os(Windows) || os(Linux)
            EditorSettingsWindowController.open(project: model.selectedProject, selectedSection: section)
        #endif
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(ProjectOpeningSection.allCases, id: \.rawValue) { section in
                stripButton(section.rawValue, title: section.title, icon: section.icon, selected: viewModel.selectedSection == section) {
                    viewModel.selectSection(section)
                }
            }
            #if os(iOS)
                stripButton("mobile", title: "Mobile agent", icon: "\u{E65F}") {
                    MobileEditorPresentation.open()
                }
                .accessibilityIdentifier("AdaEditor.Launcher.MobileAgent")
            #endif
            Spacer(minLength: 0)
            stripButton("settings", title: "Settings", icon: "\u{E8B8}") {
                presentSettings(.general)
            }
        }
        .padding(.top, stripInset)
        .padding(.bottom, 6)
        .frame(width: layout.stripWidth)
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background(colors.surface)
        .overlay(anchor: .trailing) { colors.border.frame(width: 1).allowsHitTesting(false) }
        .accessibilityIdentifier(ProjectOpeningAccessibility.sidebar)
    }

    private var stripInset: Float {
        #if os(macOS)
        EditorWindowSafeAreaPolicy.dragRegionHeight
        #else
        5
        #endif
    }

    @ViewBuilder
    private func stripButton(_ id: String, title: String, icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        let item = EditorToolStripItem(identifier: "launcher.\(id)", title: title, icon: icon)
        if layout.touch {
            Button(action: action) {
                Text(verbatim: icon)
                    .font(AdaEditorMaterialSymbolFont.font(size: 22))
                    .foregroundColor(selected ? colors.controlInfo : colors.text)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .background(RoundedRectangleShape(cornerRadius: 5).fill(selected ? colors.blue.opacity(0.20) : .clear))
            .accessibilityLabel(L10n.tr(title))
            .accessibilityIdentifier("AdaEditor.ToolStrip.\(item.identifier)")
        } else {
            adaEditorStripButton(item, active: selected, theme: theme, accent: colors.controlInfo, action: action)
        }
    }
}

private extension ProjectOpeningView {
    var projectExplorer: some View {
        explorerContent
            .frame(width: layout.listWidth)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(colors.surfaceElevated)
            .overlay(anchor: .trailing) { colors.border.frame(width: 1).allowsHitTesting(false) }
            .accessibilityIdentifier(ProjectOpeningAccessibility.explorer)
    }

    var explorerContent: AnyView {
        switch viewModel.selectedSection {
        case .projects: AnyView(projectsExplorer)
        case .templates: AnyView(templatesExplorer)
        case .samples: AnyView(samplesExplorer)
        }
    }

    var explorerHeader: some View {
        Text(explorerTitle)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(colors.text)
            .lineLimit(1)
            .padding(.leading, explorerTitleInset)
            .frame(width: layout.listWidth, height: layout.headerHeight, alignment: .leading)
            .modifier(EditorWorkspaceHeader())
    }

    var explorerTitleInset: Float {
        #if os(macOS)
        62
        #else
        12
        #endif
    }

    var explorerTitle: String {
        switch viewModel.selectedSection {
        case .projects: L10n.text("Recent Projects")
        case .templates: L10n.text("Project Templates")
        case .samples: L10n.text("Examples & Sample Games")
        }
    }

    func search(_ placeholder: String, text: Binding<String>, identifier: String) -> some View {
        EditorHierarchySearchField(
            placeholder: placeholder,
            identifier: identifier,
            clearIdentifier: identifier + ".Clear",
            height: layout.fieldHeight,
            text: text
        )
        .frame(width: layout.listWidth - 32)
        .padding(.leading, 16)
        .padding(.top, 10)
        .padding(.bottom, ProjectOpeningLayout.searchBottomPadding)
    }

    var projectsExplorer: some View {
        let projects = viewModel.filteredRecentProjects
        return VStack(alignment: .leading, spacing: 0) {
            explorerHeader
            search(L10n.text("Search projects…"), text: viewModel.searchQueryBinding, identifier: ProjectOpeningAccessibility.search)
            if let error = viewModel.recentProjectError, viewModel.projectBeingRenamed == nil {
                Text(verbatim: error)
                    .font(.system(size: 12))
                    .foregroundColor(colors.controlDestructive)
                    .padding(.horizontal, 12)
            }
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(projects) { project in
                        ProjectOpeningRecentProjectRow(project: project, viewModel: viewModel)
                    }
                    if projects.isEmpty {
                        emptyList(viewModel.recentProjects.isEmpty ? L10n.text("No recent projects") : L10n.text("No matching projects"))
                    }
                }
            }
            .frame(width: layout.listWidth)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .layoutPriority(1)
            colors.border.frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                ProjectOpeningButton(
                    title: layout.touch ? L10n.text("Open Package") : L10n.text("Open Existing Package"),
                    icon: "\u{E2C8}",
                    height: layout.fieldHeight,
                    expands: true,
                    action: { Self.openProjectPicker(for: viewModel) }
                )
                .accessibilityIdentifier("AdaEditor.Launcher.OpenPackage")
                Text(verbatim: viewModel.existingProjectPath.isEmpty ? L10n.text("Choose an Ada project folder or .adaproject package") : viewModel.existingProjectPathDisplayText)
                    .font(.system(size: layout.touch ? 12 : 11))
                    .foregroundColor(colors.muted)
                    .lineLimit(2)
            }
            .padding(12)
        }
    }

    var templatesExplorer: some View {
        VStack(alignment: .leading, spacing: 0) {
            explorerHeader
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.availableTemplates, id: \.rawValue) { template in
                        ProjectOpeningListRow(
                            title: template.displayName,
                            subtitle: L10n.tr(template.summary),
                            icon: "\u{E86F}",
                            selected: viewModel.isCreatingNewProject && viewModel.selectedTemplate == template,
                            wraps: true
                        ) {
                            viewModel.beginCreateNewProject(template: template)
                        }
                        .accessibilityIdentifier("AdaEditor.Launcher.Template.\(template.rawValue)")
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    var samplesExplorer: some View {
        let examples = viewModel.examples
        let results = examples.results
        let selected = examples.selected?.id
        return VStack(alignment: .leading, spacing: 0) {
            explorerHeader
            search(
                L10n.text("Search examples and tags"),
                text: Binding(get: { examples.query }, set: { examples.query = $0 }),
                identifier: "AdaEditor.Launcher.ExampleSearch"
            )
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { item in
                        ProjectOpeningListRow(
                            title: item.title,
                            subtitle: item.tags.prefix(4).joined(separator: " · "),
                            icon: item.kind == "sample" ? "\u{E037}" : "\u{E86F}",
                            selected: selected == item.id
                        ) {
                            examples.selected = item
                        }
                        .accessibilityIdentifier("AdaEditor.Launcher.Example.\(item.id)")
                    }
                    if !examples.loading && results.isEmpty && !examples.items.isEmpty {
                        emptyList(L10n.text("No examples found"))
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .task { await examples.loadIfNeeded() }
    }

    func emptyList(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundColor(colors.muted)
            .padding(.horizontal, 16)
            .padding(.top, 8)
    }
}

private extension ProjectOpeningView {
    var detailTitle: String {
        if viewModel.isCreatingNewProject {
            return L10n.text("New Project")
        }
        if viewModel.selectedSection == .samples {
            guard let item = viewModel.examples.selected else {
                return L10n.text("Examples & Sample Games")
            }
            return item.kind == "sample" ? L10n.text("Sample Game") : L10n.text("Example")
        }
        return viewModel.detailProject == nil ? L10n.text("Ada Studio") : L10n.text("Active Project")
    }

    @ViewBuilder
    var projectDetail: some View {
        if layout.touch && viewModel.isCreatingNewProject {
            NavigationStack {
                detailContent
                    .navigationTitle(detailTitle)
                    .navigationTitleFont(.system(size: 20, weight: .bold))
                    .navigationTitlePosition(.leading)
                    .navigationBarColor(colors.background)
                    .navigationBarTrailingItems { accountActions }
            }
        } else if !viewModel.isCreatingNewProject && viewModel.selectedSection != .samples && viewModel.detailProject == nil {
            ProjectOpeningLanding(viewModel: viewModel, layout: layout, logo: logoImage, openProject: { Self.openProjectPicker(for: viewModel) })
                .overlay(anchor: .top) { detailHeader }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                detailHeader
                detailContent
            }
        }
    }

    var detailHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(detailTitle)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colors.text)
                .lineLimit(1)
                .accessibilityIdentifier(viewModel.isCreatingNewProject ? "AdaUI.NavigationBar.Title" : "AdaEditor.Launcher.DetailHeading")
            Spacer(minLength: 0)
            accountActions
        }
        .padding(.horizontal, 12)
        .frame(height: layout.headerHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(EditorWorkspaceHeader())
    }

    var accountActions: some View {
        HStack(spacing: 6) {
            EditorUpdateButton()
            #if os(macOS) || os(Windows)
                if !layout.touch {
                    ProjectOpeningButton(title: L10n.text("Join a session"), height: 26) { EditorSessionRouter.open() }
                        .accessibilityIdentifier("AdaEditor.Launcher.JoinSession")
                }
            #endif
            EditorAICreditsBadge(framedHeight: layout.touch ? 44 : 26, onOpen: { presentSettings(.general) })
        }
    }

    @ViewBuilder
    var detailContent: some View {
        if viewModel.isCreatingNewProject {
            ProjectOpeningCreation(viewModel: viewModel, layout: layout)
        } else if viewModel.selectedSection == .samples {
            EditorExamplesDetail(model: viewModel.examples, supportsSwiftProjects: viewModel.supportsSwiftProjects, layout: layout) { url in
                viewModel.openProject(at: url)
                if let error = viewModel.operationErrorMessage { viewModel.examples.message = error }
            }
        } else if let project = viewModel.detailProject {
            ProjectOpeningMetadata(viewModel: viewModel, project: project)
        }
    }
}
