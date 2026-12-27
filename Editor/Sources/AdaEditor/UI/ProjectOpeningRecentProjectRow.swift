@_spi(AdaEngine) import AdaEngine

struct ProjectOpeningRecentProjectRow: View {
    let project: EditorProjectReference
    let viewModel: ProjectOpeningViewModel

    var body: some View {
        let availability = viewModel.projectAvailability[project.path]
        let available = availability?.isAvailable == true
        ProjectOpeningListRow(
            title: project.name,
            subtitle: viewModel.abbreviatedPath(for: project),
            icon: available ? "\u{E2C7}" : "\u{E88E}",
            selected: viewModel.detailProject?.path == project.path,
            available: available,
            badge: availability?.containsSwiftCode == true ? L10n.text("SPM") : nil
        ) {
            viewModel.openRecentProject(project)
        }
        .contextMenu {
            Button(L10n.text("Rename…")) { viewModel.beginRenamingProject(project) }
            Divider()
            Button(L10n.text("Remove from Recent Projects"), role: .destructive) {
                viewModel.removeRecentProject(project)
            }
        }
        .accessibilityIdentifier("AdaEditor.Launcher.Project.\(project.id)")
    }
}
