@_spi(AdaEngine) import AdaEngine

struct ProjectOpeningRenameDialog: View {
    let viewModel: ProjectOpeningViewModel
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    private var hasName: Bool {
        !viewModel.renamedProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let colors = theme.editorColors
        let shape = RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
        ZStack(anchor: .center) {
            Color.black.opacity(0.54)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("Rename Project"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colors.text)
                Text(L10n.text("Choose a display name. The project folder stays in its current location."))
                    .font(.system(size: 12))
                    .foregroundColor(colors.muted)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.text("Project name"))
                        .font(.system(size: 12))
                        .foregroundColor(colors.text)
                    ProjectOpeningTextField(
                        label: L10n.text("Project name"),
                        placeholder: L10n.text("Project name"),
                        text: viewModel.renamedProjectNameBinding,
                        invalid: !hasName || viewModel.recentProjectError != nil,
                        onSubmit: save
                    )
                    .accessibilityIdentifier("AdaEditor.Launcher.Rename.Name")
                }
                if let error = viewModel.recentProjectError {
                    Text(verbatim: error)
                        .font(.system(size: 12))
                        .foregroundColor(colors.controlDestructive)
                }
                HStack(spacing: ProjectOpeningLayout.actionButtonSpacing) {
                    Spacer(minLength: 0)
                    ProjectOpeningButton(title: L10n.text("Cancel"), action: viewModel.cancelRenamingProject)
                        .accessibilityIdentifier("AdaEditor.Launcher.Rename.Cancel")
                    ProjectOpeningButton(title: L10n.text("Rename"), prominent: true, action: save)
                        .disabled(!hasName)
                        .accessibilityIdentifier("AdaEditor.Launcher.Rename.Save")
                }
            }
            .padding(20)
            .frame(maxWidth: 420)
            .background(shape.fill(colors.surface))
            .overlay { shape.stroke(colors.border, lineWidth: 1).allowsHitTesting(false) }
            .accessibilityIdentifier("AdaEditor.Launcher.Rename.Dialog")
        }
        .keyboardShortcuts([KeyboardShortcutAction(.escape, action: viewModel.cancelRenamingProject)])
        .onAppear { viewProxy.focusFirstControl() }
    }

    private func save() {
        if hasName { viewModel.renameRecentProject() }
    }
}
