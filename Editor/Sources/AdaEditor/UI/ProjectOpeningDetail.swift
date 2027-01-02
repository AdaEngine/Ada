@_spi(AdaEngine) import AdaEngine

enum ProjectOpeningLandingSpec {
    static let primaryButtonTitles = ["Create new project", "Open project"]
    static let footerButtonTitles = ["Report issues", "Support", "Github"]
    static let logoSize: Float = 128
    static let primaryButtonWidth: Float = 220
    static let primaryButtonHeight = ProjectOpeningLayout.actionButtonHeight
    static let footerButtonHeight: Float = 28
}

enum ProjectOpeningLink {
    case documentation, issues, support, repository, lore

    @MainActor
    func open() {
        let repositoryURL = "https://github.com/AdaEngine/Ada"
        let address: String
        switch self {
        case .documentation:
            guard !EditorMenuCommandRouter.shared.perform(.showDocumentation) else {
                return
            }
            address = "https://docs.adaengine.org/adaengine/studioguide/"
        case .issues:
            address = repositoryURL + "/issues"
        case .support:
            address = repositoryURL + "/discussions"
        case .repository:
            guard !EditorMenuCommandRouter.shared.perform(.showSourceRepository) else {
                return
            }
            address = repositoryURL
        case .lore:
            address = EditorLoreInformation.documentationURL
        }

        guard let url = URL(string: address) else {
            return
        }
        _ = Application.shared?.openURL(url)
    }
}

struct ProjectOpeningLanding: View {
    let viewModel: ProjectOpeningViewModel
    let layout: ProjectOpeningLayout
    let logo: Image?
    let openProject: () -> Void
    var openLink: @MainActor (ProjectOpeningLink) -> Void = { $0.open() }
    @Environment(\.theme) private var theme

    private typealias Spec = ProjectOpeningLandingSpec
    private var colors: EditorThemeColors { theme.editorColors }

    var body: some View {
        VStack(alignment: .center, spacing: 0) {
            if let logo {
                logo.resizable()
                    .scaledToFit()
                    .frame(width: Spec.logoSize, height: Spec.logoSize)
                    .padding(.top, ProjectOpeningLayout.logoTopPadding)
                    .padding(.bottom, 8)
            }
            Text(verbatim: "Ada")
                .font(AdaEditorTitleFont.font(size: 24))
                .foregroundColor(colors.text)
            Text(L10n.text("Create a new game project or continue with an existing package."))
                .font(.system(size: layout.bodySize))
                .foregroundColor(colors.muted)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 24)
            if let error = viewModel.operationErrorMessage {
                errorNotice(error).padding(.bottom, 16)
            }
            VStack(spacing: 10) {
                ProjectOpeningButton(
                    title: L10n.tr(Spec.primaryButtonTitles[0]),
                    icon: "\u{E145}",
                    prominent: true,
                    height: Spec.primaryButtonHeight,
                    width: Spec.primaryButtonWidth
                ) {
                    viewModel.beginCreateNewProject()
                }
                .accessibilityIdentifier(ProjectOpeningAccessibility.createProject)
                ProjectOpeningButton(
                    title: L10n.tr(Spec.primaryButtonTitles[1]),
                    icon: "\u{E2C8}",
                    height: Spec.primaryButtonHeight,
                    width: Spec.primaryButtonWidth,
                    action: openProject
                )
                .accessibilityIdentifier("AdaEditor.Launcher.OpenProject")
            }
        }
        .accessibilityIdentifier(ProjectOpeningAccessibility.landingContent)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .overlay(anchor: .bottom) {
            footer.padding(.bottom, ProjectOpeningLayout.detailBottomPadding)
        }
    }

    private func errorNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: "\u{E000}")
                .font(AdaEditorMaterialSymbolFont.font(size: 18))
                .foregroundColor(colors.controlDestructive)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Unable to open project"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(colors.controlDestructive)
                Text(verbatim: message)
                    .font(.system(size: 12))
                    .foregroundColor(colors.text)
                    .lineLimit(4)
            }
        }
        .padding(12)
        .frame(maxWidth: 460, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius).fill(colors.surface))
        .accessibilityIdentifier(ProjectOpeningAccessibility.operationError)
    }

    @ViewBuilder
    private var footer: some View {
        if layout.touch {
            VStack(spacing: 8) {
                helpButtons
                communityButtons
            }
        } else {
            HStack(spacing: 8) {
                helpButtons
                communityButtons
            }
        }
    }

    private var helpButtons: some View {
        HStack(spacing: 8) {
            ProjectOpeningButton(title: L10n.text("Documentation"), height: Spec.footerButtonHeight) {
                openLink(.documentation)
            }
            .accessibilityIdentifier("AdaEditor.Documentation.Open")
            ProjectOpeningButton(title: L10n.tr(Spec.footerButtonTitles[0]), height: Spec.footerButtonHeight) {
                openLink(.issues)
            }
            .accessibilityIdentifier("AdaEditor.Launcher.Issues")
        }
    }

    private var communityButtons: some View {
        HStack(spacing: 8) {
            ProjectOpeningButton(title: L10n.tr(Spec.footerButtonTitles[1]), height: Spec.footerButtonHeight) {
                openLink(.support)
            }
            .accessibilityIdentifier("AdaEditor.Launcher.Support")
            ProjectOpeningButton(title: L10n.tr(Spec.footerButtonTitles[2]), height: Spec.footerButtonHeight) {
                openLink(.repository)
            }
            .accessibilityIdentifier("AdaEditor.Launcher.Repository")
        }
    }
}

struct ProjectOpeningMetadata: View {
    let viewModel: ProjectOpeningViewModel
    let project: EditorProjectReference
    @Environment(\.theme) private var theme

    private var colors: EditorThemeColors { theme.editorColors }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: project.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colors.text)
                Text(L10n.text("No render preview available"))
                    .font(.system(size: 12))
                    .foregroundColor(colors.muted)
                    .frame(height: ProjectOpeningLayout.previewHeight)
                    .frame(maxWidth: .infinity)
                    .background(colors.surfaceElevated)
                VStack(alignment: .leading, spacing: 1) {
                    row(L10n.text("Engine Version"), viewModel.engineVersion(for: project))
                    row(L10n.text("Build Core"), viewModel.supportsSwiftProjects ? "AdaScript / SwiftPM" : "AdaScript")
                    row(L10n.text("Project Path"), viewModel.abbreviatedPath(for: project))
                    row(L10n.text("Metadata"), L10n.text("Ready"))
                    row(L10n.text("Last Opened"), viewModel.lastOpenedText(for: project))
                }
                .background(colors.border)
                Text(verbatim: L10n.tr(viewModel.statusMessage))
                    .font(.system(size: 12))
                    .foregroundColor(viewModel.validationDiagnostics.isEmpty ? colors.muted : colors.controlWarning)
                ForEach(viewModel.validationDiagnostics) { diagnostic in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: [diagnostic.code, diagnostic.fieldPath].compactMap { $0 }.joined(separator: " · "))
                            .foregroundColor(colors.controlWarning)
                        Text(verbatim: diagnostic.message)
                        Text(verbatim: diagnostic.recoverySuggestion)
                            .foregroundColor(colors.muted)
                    }
                    .font(.system(size: 12))
                }
            }
            .frame(maxWidth: ProjectOpeningLayout.detailContentWidth, alignment: .leading)
            .padding(ProjectOpeningLayout.detailPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundColor(colors.muted)
            Spacer(minLength: 0)
            Text(verbatim: value)
                .foregroundColor(colors.text)
                .lineLimit(1)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: ProjectOpeningLayout.detailRowHeight)
        .frame(maxWidth: .infinity)
        .background(colors.background)
    }
}
