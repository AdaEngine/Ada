@_spi(AdaEngine) import AdaEngine
import Observation

@Observable
@MainActor
final class EditorExamplesViewModel {
    var items: [EditorExampleCatalog.Item] = []
    var loading = false
    var downloading = false
    var message: String?
    var query = ""
    @ObservationIgnored private var initialLoad: Task<Void, Never>?
    private var preferredID: String?
    private let service: EditorExampleService

    init(service: EditorExampleService = .configured()) { self.service = service }

    var results: [EditorExampleCatalog.Item] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? items : items.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.tags.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    /// Keep a user's selection across searches, but only offer downloads for visible results.
    var selected: EditorExampleCatalog.Item? {
        get {
            let visible = results
            return visible.first { $0.id == preferredID } ?? visible.first
        }
        set { preferredID = newValue?.id }
    }

    func loadIfNeeded() async {
        // A quick return to Samples can arrive before the previous view's cancelled request unwinds.
        if let initialLoad { await initialLoad.value }
        guard initialLoad == nil, !Task.isCancelled, items.isEmpty, message == nil else {
            return
        }
        let request = Task {
            defer { initialLoad = nil }
            await refresh()
        }
        initialLoad = request
        await withTaskCancellationHandler {
            await request.value
        } onCancel: {
            request.cancel()
        }
    }

    func refresh() async {
        guard !Task.isCancelled, !loading, !downloading else {
            return
        }
        loading = true
        message = nil
        defer { loading = false }
        do {
            let catalog = try await service.load()
            try Task.checkCancellation()
            items = catalog.items
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else {
                return
            }
            message = error is URLError
                ? L10n.text("Could not load examples. Check your connection and refresh the catalog.")
                : error.localizedDescription
        }
    }

    func download(to parent: URL, open: @MainActor (URL) -> Void) async {
        guard let selected, !downloading, !loading else {
            return
        }
        downloading = true
        message = L10n.text("Downloading \(selected.title)…")
        defer { downloading = false }
        do {
            let destination = try await service.download(selected, to: parent)
            message = L10n.text("Downloaded \(selected.title).")
            open(destination)
        } catch { message = error.localizedDescription }
    }
}

struct EditorExamplesDetail: View {
    let model: EditorExamplesViewModel
    let supportsSwiftProjects: Bool
    var layout = ProjectOpeningLayout(touch: false)
    let openProject: @MainActor (URL) -> Void
    @Environment(\.theme) private var theme

    private var colors: EditorThemeColors { theme.editorColors }

    var body: some View {
        let selected = model.selected
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                if let selected {
                    description(selected)
                }
                if model.loading {
                    Text(L10n.text("Loading examples…"))
                        .font(.system(size: layout.bodySize))
                        .foregroundColor(colors.muted)
                        .accessibilityIdentifier("AdaEditor.Launcher.LoadingExamples")
                } else if let message = model.message {
                    Text(verbatim: message)
                        .font(.system(size: layout.bodySize))
                        .foregroundColor(model.downloading ? colors.controlInfo : colors.controlWarning)
                        .accessibilityIdentifier("AdaEditor.Launcher.ExampleStatus")
                } else if selected == nil {
                    Text(model.items.isEmpty ? L10n.text("No examples found") : L10n.text("Try another title or tag."))
                        .font(.system(size: layout.bodySize))
                        .foregroundColor(colors.muted)
                }
                if let selected {
                    HStack(spacing: ProjectOpeningLayout.actionButtonSpacing) {
                        ProjectOpeningButton(title: L10n.text("Download example"), icon: "\u{E2C4}", prominent: true, action: chooseDestination)
                            .disabled(model.downloading || model.loading || (selected.requiresSwift && !supportsSwiftProjects))
                            .accessibilityIdentifier("AdaEditor.Launcher.DownloadExample")
                        refreshButton
                    }
                } else {
                    refreshButton
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, ProjectOpeningLayout.detailPadding)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("AdaEditor.Launcher.ExamplesDetail")
    }

    private var refreshButton: some View {
        ProjectOpeningButton(title: L10n.text("Refresh catalog"), icon: "\u{E5D5}") {
            Task { await model.refresh() }
        }
        .disabled(model.loading || model.downloading)
        .accessibilityIdentifier("AdaEditor.Launcher.RefreshExamples")
    }

    private func description(_ item: EditorExampleCatalog.Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: item.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colors.text)
            Text(verbatim: item.description)
                .font(.system(size: layout.bodySize))
                .foregroundColor(colors.text.opacity(0.82))
            if !item.tags.isEmpty {
                Text(verbatim: item.tags.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundColor(colors.controlInfo)
            }
            if item.requiresSwift && !supportsSwiftProjects {
                Text(L10n.text("This example contains Swift code and requires Ada Studio standalone."))
                    .font(.system(size: layout.bodySize))
                    .foregroundColor(colors.controlWarning)
            } else {
                Text(L10n.text("Download an editable copy into a folder of your choice and open it in Ada Studio."))
                    .font(.system(size: layout.bodySize))
                    .foregroundColor(colors.muted)
            }
            if item.tags.contains("visionOS") {
                Text(L10n.text("Requires visionOS 26 and Xcode. Follow the project's README to run the immersive host."))
                    .font(.system(size: layout.bodySize))
                    .foregroundColor(colors.muted)
                    .accessibilityIdentifier("AdaEditor.Launcher.VisionOSRequirements")
            }
        }
    }

    private func chooseDestination() {
        ProjectOpenPicker.presentProjectLocationPicker { result in
            switch result {
            case let .selected(parent):
                Task { await model.download(to: parent, open: openProject) }
            case .cancelled:
                break
            case let .unavailable(message):
                model.message = message
            }
        }
    }
}
