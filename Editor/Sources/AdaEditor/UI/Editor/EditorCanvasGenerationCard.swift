@_spi(AdaEngine) import AdaEngine

struct EditorCanvasGenerationCard: View {
    let model: EditorCanvasDocumentModel
    let node: EditorCanvasDocument.Node
    let modelOptions: [EditorAgentConfigurationChoice]
    let currentModelName: String
    let modelIssue: String?
    var loadImageRoute: (() async throws -> EditorCanvasGenerationService.ImageRoute)?
    var onChooseReferences: () -> Void
    var onChooseAsset: () -> Void
    var onGenerate: (() -> Void)?
    var onPreview: (() -> Void)?
    var onSave: (() -> Void)?

    @Environment(\.theme) private var theme
    @State private var imageRoute: EditorCanvasGenerationService.ImageRoute?
    @State private var imageIssue: String?
    @State private var showsImageOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                action(referenceSummary, id: "PickReferences", perform: onChooseReferences)
                action("Choose Asset", id: "ChooseAsset", perform: onChooseAsset)
                    .disabled(model.isReadOnly || model.isGenerating(node.id))
            }
            prompt
            HStack(spacing: 5) {
                provider
                if node.type == .image && imageRoute != nil {
                    action("Settings", id: "GenerationSettings") { showsImageOptions.toggle() }
                }
                if node.type == .image, loadImageRoute != nil, !model.isGenerating(node.id) {
                    Button {
                        Task { await refreshImageRoute() }
                    } label: {
                        EditorShaderGraphSymbol(glyph: "\u{E5D5}", size: 16)
                    }
                    .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
                    .accessibilityLabel(L10n.tr("Refresh"))
                }
                Spacer(minLength: 0)
                if model.isGenerating(node.id) {
                    action("Cancel", id: "CancelGeneration") { model.cancelGeneration(node.id) }
                } else {
                    Button { onGenerate?() } label: {
                        EditorShaderGraphSymbol(glyph: "\u{E163}", size: 18)
                    }
                    .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, selected: ready, bordered: true))
                    .accessibilityLabel(L10n.tr("Generate"))
                    .accessibilityIdentifier("AdaEditor.ProjectCanvas.Generate.\(node.id)")
                    .disabled(!ready)
                }
            }
            if showsImageOptions, let imageRoute {
                imageOptions(imageRoute)
            }
            if node.draftScene != nil {
                HStack(spacing: 5) {
                    if let onPreview {
                        action("Preview", id: "PreviewResult", perform: onPreview)
                    }
                    if let onSave {
                        action("Save Scene", id: "SaveScene", perform: onSave)
                            .disabled(model.isGenerating(node.id) || model.isReadOnly)
                    }
                }
            }
            if let status {
                ScrollView {
                    Text(verbatim: L10n.tr(status))
                        .font(.system(size: 11))
                        .foregroundColor(model.generationIssues[node.id] == nil ? theme.editorColors.muted : theme.editorColors.controlWarning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 32)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.GenerationStatus.\(node.id)")
            }
        }
        .padding(9)
        .background(RoundedRectangleShape(cornerRadius: 9).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 9).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
        .task { @MainActor in
            await refreshImageRoute()
        }
    }

    private func refreshImageRoute() async {
        guard node.type == .image, let loadImageRoute else {
            return
        }
        do {
            imageRoute = try await loadImageRoute()
            imageIssue = nil
        } catch {
            imageRoute = nil
            imageIssue = error.localizedDescription
        }
    }

    private var prompt: some View {
        TextEditor(
            L10n.tr("Describe what to generate"),
            text: Binding(get: { model.node(node.id)?.text ?? node.text }, set: { model.editPrompt(node.id, text: $0) }),
            showsLineNumbers: false,
            showsScrollIndicators: false,
            wrapsLines: true
        )
        .font(.system(size: 13))
        .foregroundColor(theme.editorColors.text)
        .textEditorColors(
            TextEditorColors(
                background: theme.editorColors.background,
                border: theme.editorColors.border,
                focusedBorder: theme.editorColors.blue,
                gutter: .clear,
                gutterRule: .clear,
                currentLineBackground: .clear,
                selection: theme.editorColors.blue.opacity(0.24)
            )
        )
        .textEditorEditable(!model.isReadOnly)
        .frame(height: 66)
        .accessibilityIdentifier("AdaEditor.ProjectCanvas.GenerationPrompt.\(node.id)")
    }

    @ViewBuilder private var provider: some View {
        if node.type == .model || node.type == .scene {
            if modelOptions.isEmpty {
                providerLabel(currentModelName)
            } else {
                let active = modelOptions.first { $0.id == node.modelID }?.name ?? currentModelName
                let options: [DropDown<Text>.Option] = [.init(label: L10n.tr("Project default"), value: "")]
                    + modelOptions.map { .init(label: $0.name, value: $0.id) }
                picker(active, value: node.modelID ?? "", options: options, id: "GenerationModel") {
                    model.setModel($0.isEmpty ? nil : $0, for: node.id)
                }
            }
        } else if let imageRoute {
            providerLabel(imageRoute.label)
        } else {
            providerLabel(L10n.tr("No generator"))
        }
    }

    private func providerLabel(_ title: String) -> some View {
        Text(verbatim: title)
            .foregroundColor(theme.editorColors.muted)
            .font(.system(size: 11))
            .lineLimit(1)
    }

    private func imageOptions(_ route: EditorCanvasGenerationService.ImageRoute) -> some View {
        let sizes: [DropDown<Text>.Option] = [.init(label: L10n.tr("Project default"), value: "")]
            + EditorCanvasGenerationService.imageSizes.map { .init(label: $0, value: $0) }
        let qualities: [DropDown<Text>.Option] = [.init(label: L10n.tr("Project default"), value: "")]
            + EditorCanvasGenerationService.imageQualities.map { .init(label: qualityLabel($0), value: $0) }
        return HStack(spacing: 5) {
            picker(node.imageSize ?? route.size, value: node.imageSize ?? "", options: sizes, id: "GenerationSize") {
                model.setImageSize($0.isEmpty ? nil : $0, for: node.id)
            }
            picker(qualityLabel(node.imageQuality ?? route.quality), value: node.imageQuality ?? "", options: qualities, id: "GenerationQuality") {
                model.setImageQuality($0.isEmpty ? nil : $0, for: node.id)
            }
        }
    }

    private func qualityLabel(_ quality: String) -> String {
        switch quality {
        case "low": L10n.tr("Low quality")
        case "medium": L10n.tr("Medium quality")
        case "high": L10n.tr("High quality")
        default: quality
        }
    }

    private func picker(
        _ title: String,
        value: String,
        options: [DropDown<Text>.Option],
        id: String,
        change: @escaping (String) -> Void
    ) -> some View {
        DropDown(
            selection: Binding(get: { value }, set: change),
            options: options,
            identifier: "AdaEditor.ProjectCanvas.\(id).\(node.id)"
        ) {
            HStack(spacing: 3) {
                Text(verbatim: title).lineLimit(1)
                EditorShaderGraphSymbol(glyph: "\u{E5CF}", size: 14)
            }
        }
        .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
        .disabled(model.isReadOnly || model.isGenerating(node.id))
    }

    private var referenceSummary: String {
        let count = node.inputs?.count ?? 0
        return count == 0 ? L10n.tr("Link references") : "\(L10n.tr("References")) · \(count)"
    }

    private var ready: Bool {
        guard !model.isReadOnly, onGenerate != nil, availabilityIssue == nil else {
            return false
        }
        return !node.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !(node.inputs ?? []).isEmpty
    }

    private var availabilityIssue: String? {
        switch node.type {
        case .audio, .video: "No compatible generation provider is configured."
        case .image: imageIssue ?? imageRoute?.issue ?? (imageRoute == nil ? "Checking image provider…" : nil)
        case .scene, .model: modelIssue ?? (onGenerate == nil ? "Select Codex in Agent Settings to generate from Canvas." : nil)
        default: nil
        }
    }

    private var status: String? {
        if model.isGenerating(node.id) {
            return "Generating…"
        }
        return model.generationIssues[node.id] ?? availabilityIssue
    }

    private func action(_ label: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Text(verbatim: L10n.tr(label)).lineLimit(1) }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.\(id).\(node.id)")
    }
}
