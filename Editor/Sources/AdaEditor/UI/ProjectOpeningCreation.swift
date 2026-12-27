@_spi(AdaEngine) import AdaEngine

struct ProjectOpeningCreation: View {
    let viewModel: ProjectOpeningViewModel
    let layout: ProjectOpeningLayout
    var openLink: @MainActor (ProjectOpeningLink) -> Void = { $0.open() }
    @Environment(\.theme) private var theme

    private var colors: EditorThemeColors { theme.editorColors }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: true) {
                fields
                    .frame(maxWidth: 700, alignment: .leading)
                    .padding(.horizontal, ProjectOpeningLayout.detailPadding)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            colors.border.frame(height: 1)
            footer
                .padding(.horizontal, ProjectOpeningLayout.detailPadding)
                .padding(.vertical, ProjectOpeningLayout.detailBottomPadding)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .keyboardShortcuts([KeyboardShortcutAction(.escape, action: cancel)])
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("Ada Studio will create a folder for the project in the location you choose."))
                .font(.system(size: layout.bodySize))
                .foregroundColor(colors.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(ProjectOpeningAccessibility.createDescription)

            field(L10n.text("Project Name")) {
                ProjectOpeningTextField(
                    label: L10n.text("Project Name"),
                    placeholder: "",
                    text: viewModel.projectNameBinding,
                    invalid: !viewModel.hasValidProjectName
                )
                .accessibilityIdentifier("AdaEditor.Launcher.ProjectName.Input")
            }
            .accessibilityIdentifier(ProjectOpeningAccessibility.projectName)

            field(L10n.text("Location")) { location }
                .accessibilityIdentifier(ProjectOpeningAccessibility.location)

            field(L10n.text("Project Type")) {
                EditorEnumField(
                    cases: viewModel.availableTemplates.map(\.displayName),
                    selection: viewModel.projectTemplateBinding,
                    localizesValues: false
                )
                .accessibilityLabel(L10n.text("Project Type"))
            }
            .accessibilityIdentifier(ProjectOpeningAccessibility.projectType)

            field(L10n.text("Project folder")) {
                Toggle(
                    L10n.text("Create .adaproject package"),
                    isOn: Binding(
                        get: { viewModel.shouldCreateProjectPackage },
                        set: { viewModel.shouldCreateProjectPackage = $0 }
                    )
                )
                .toggleStyle(ProjectPackageSwitch(theme: theme, height: layout.fieldHeight))
                .accessibilityIdentifier(ProjectOpeningAccessibility.packageToggle)
            }

            if viewModel.supportsSwiftProjects {
                field(L10n.text("Version control")) {
                    HStack(spacing: ProjectOpeningLayout.actionButtonSpacing) {
                        choice(nil, title: L10n.text("None"), id: "AdaEditor.ProjectOpening.SourceControl.none")
                        choice(.git, title: L10n.text("Git"), id: ProjectOpeningAccessibility.gitToggle)
                        choice(.lore, title: L10n.text("Lore"), id: "AdaEditor.ProjectOpening.SourceControl.lore")
                    }
                    if viewModel.newProjectSourceControl == .lore {
                        loreHelp
                    }
                }
            }
        }
        .disabled(viewModel.isCreatingRepository)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: layout.touch ? 14 : 12))
                .foregroundColor(colors.text)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var location: some View {
        let shape = RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
        let empty = viewModel.projectLocation.isEmpty
        return HStack(spacing: 8) {
            Text(verbatim: empty ? L10n.text("Choose a folder") : viewModel.projectLocationDisplayText)
                .font(.system(size: layout.bodySize))
                .foregroundColor(empty ? colors.muted : colors.text)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: layout.fieldHeight)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(colors.surfaceElevated))
                .overlay { shape.stroke(colors.border, lineWidth: 1).allowsHitTesting(false) }
            ProjectOpeningButton(title: L10n.text("Browse…"), height: layout.fieldHeight) {
                ProjectOpenPicker.presentProjectLocationPicker { viewModel.applyProjectLocationPickerResult($0) }
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("AdaEditor.Launcher.Browse")
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func choice(_ provider: EditorSourceControlProvider?, title: String, id: String) -> some View {
        ProjectOpeningButton(
            title: title,
            selected: viewModel.newProjectSourceControl == provider,
            height: layout.fieldHeight,
            width: layout.touch ? 88 : 76
        ) {
            viewModel.newProjectSourceControl = provider
        }
        .disabled(viewModel.isCreatingRepository || !(provider?.isAvailable ?? true))
        .accessibilityIdentifier(id)
    }

    private var loreHelp: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("Lore is open source version control from Epic Games for code and large game assets."))
                .font(.system(size: 12))
                .foregroundColor(colors.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            ProjectOpeningButton(title: L10n.text("What is Lore?"), height: layout.fieldHeight) {
                openLink(.lore)
            }
            .accessibilityIdentifier("AdaEditor.ProjectOpening.Lore.LearnMore")
        }
        .padding(.top, 4)
        .accessibilityIdentifier("AdaEditor.Lore.Introduction")
    }

    @ViewBuilder
    private var footer: some View {
        if layout.touch || viewModel.operationErrorMessage != nil {
            VStack(alignment: .leading, spacing: 8) {
                status
                actions.frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                status
                actions
            }
        }
    }

    private var status: some View {
        let valid = viewModel.hasValidProjectName
        let message = valid ? L10n.tr(viewModel.statusMessage) : L10n.text("Enter a project name.")
        return Text(verbatim: message)
            .font(.system(size: 12))
            .foregroundColor(valid && viewModel.operationErrorMessage == nil ? colors.muted : colors.controlDestructive)
            .lineLimit(4)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("AdaEditor.Launcher.CreationStatus")
    }

    private var actions: some View {
        HStack(spacing: ProjectOpeningLayout.actionButtonSpacing) {
            ProjectOpeningButton(title: L10n.text("Cancel"), action: cancel)
                .disabled(viewModel.isCreatingRepository)
                .accessibilityIdentifier("AdaEditor.Launcher.Cancel")
            ProjectOpeningButton(title: L10n.text("Create Project"), prominent: true) {
                viewModel.createBlankTemplateProject()
            }
            .disabled(!viewModel.canCreateProject)
            .accessibilityIdentifier("AdaEditor.Launcher.Create")
        }
        .accessibilityIdentifier(ProjectOpeningAccessibility.createActions)
    }

    private func cancel() {
        guard !viewModel.isCreatingRepository else {
            return
        }
        viewModel.selectSection(viewModel.selectedSection)
        viewModel.statusMessage = "Project creation cancelled."
    }
}

/// Keep the switch alongside its label, with the same focus and press feedback as other rows.
private struct ProjectPackageSwitch: ToggleStyle {
    let theme: Theme
    let height: Float

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let active = configuration.isOn.wrappedValue
        Button { configuration.isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 8) {
                CircleShape().fill(Color.white)
                    .frame(width: 16, height: 16)
                    .frame(width: 32, height: 20, alignment: active ? .trailing : .leading)
                    .padding(.horizontal, 2)
                    .background(CapsuleShape().fill(active ? colors.blue : colors.muted.opacity(0.55)))
                configuration.label
                    .font(.system(size: 13))
                    .foregroundColor(colors.text)
            }
            .frame(height: height)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
    }
}
