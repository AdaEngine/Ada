@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorCanvasBoardView: View {
    let model: EditorCanvasDocumentModel
    var projectItems: [EditorProjectSidebarViewModel.Item] = []
    var onImportAssets: (([URL]) -> [URL])?
    var onOpenAsset: ((String, URL, EditorCanvasDocument.Kind) -> Void)?

    var author: EditorCanvasGenerationService.Author?
    var modelOptions: [EditorAgentConfigurationChoice] = []
    var currentModelName = "Codex"
    var modelIssue: String?
    var imageRoute: (() async throws -> EditorCanvasGenerationService.ImageRoute)?
    var imageRun: EditorCanvasGenerationService.Run?
    var resourceRoot: URL?
    var onGeneratedAsset: ((String) -> Void)?
    var onPreviewScene: ((String) -> Void)?

    @Environment(\.theme) private var theme
    @State private var confirmsDiscard = false
    @State private var showsAddMenu = false
    @State private var showsAssets = false
    @State private var assetKind: EditorCanvasDocument.Kind?
    @State private var assetQuery = ""
    @State private var importIssue: String?
    @State private var referenceTarget: String?
    @State private var assetTarget: String?
    @State private var paletteTarget: String?
    @State private var thumbnails: [URL: Thumbnail] = [:]

    private enum Thumbnail {
        case ready(Image)
        case unavailable
    }

    var body: some View {
        VStack(spacing: 0) {
            if let issue = model.issue {
                diagnostic(issue)
            }
            ZStack {
                board
                VStack {
                    Spacer(minLength: 0)
                    if showsAddMenu {
                        addMenu
                    }
                    toolbar
                }
                .padding(12)
                if showsAssets {
                    RectangleShape().fill(theme.editorColors.background.opacity(0.68))
                        .onTapGesture(perform: dismissMenus)
                    assetPicker
                }
                if let referenceTarget, let node = model.node(referenceTarget) {
                    RectangleShape().fill(theme.editorColors.background.opacity(0.68))
                        .onTapGesture(perform: dismissMenus)
                    referencePicker(node)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.ProjectCanvas")
        .keyboardShortcuts(showsAssets || showsAddMenu || referenceTarget != nil ? [KeyboardShortcutAction(.escape, action: dismissMenus)] : [])
        .onChange(of: model.selectedNote?.id) { _, selected in
            if selected != paletteTarget {
                paletteTarget = nil
            }
            if let selected, let node = model.node(selected), node.type.supportsComposer {
                revealComposer(node)
            }
        }
        .onDisappear {
            model.interaction.abort()
            confirmsDiscard = false
            dismissMenus()
        }
    }

    private var board: some View {
        let nodes = model.document?.nodes ?? []
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        let captureID = thumbnailCandidate(in: nodes)
        let activeModel = activeModelCard
        return ZStack(anchor: .topLeading) {
            EditorNodeCanvas(
                items: items,
                wires: model.wires,
                selection: model.selection,
                state: model.canvas,
                interaction: model.interaction,
                viewportSizeChanged: { model.viewportSize = $0 },
                cullsOffscreenNodes: true,
                drawsGridDots: true,
                interactiveCard: { item, zoom in
                    AnyView(card(item.id == activeModel?.id ? nil : byID[item.id], zoom: zoom, capturesThumbnail: item.id == captureID))
                }
            )
            if let activeModel {
                let bounds = cardBounds(activeModel)
                // The selected viewport must receive the pointer before the graph's drag surface.
                card(activeModel, zoom: model.canvas.zoom, capturesThumbnail: activeModel.id == captureID)
                    .offset(x: bounds.minX, y: bounds.minY)
            }
            if model.document?.nodes.isEmpty == true {
                Text(L10n.text("This Canvas is empty."))
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            if let node = model.selectedNote, !model.canvas.panMode {
                selectedControls(node)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask(RectangleShape())
    }

    @ViewBuilder private func card(_ node: EditorCanvasDocument.Node?, zoom: Float, capturesThumbnail: Bool) -> some View {
        if let node {
            let size = model.size(for: node)
            let selected = model.selectedNote?.id == node.id
            cardFace(node, size: size, selected: selected, zoom: zoom, capturesThumbnail: capturesThumbnail)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.Card.\(node.id)")
        }
    }

    @ViewBuilder private func selectedControls(_ node: EditorCanvasDocument.Node) -> some View {
        let zoom = model.canvas.zoom
        let bounds = cardBounds(node)
        let compact = bounds.width < 144
        let controlWidth: Float = node.type.isText ? 76 : 38
        let actionsRight = bounds.maxX + 8
        let outsideX = actionsRight + controlWidth <= model.viewportSize.width
            ? actionsRight : max(4, bounds.minX - controlWidth - 8)
        if node.type.supportsComposer {
            generationCard(node)
                .frame(width: panelWidth(for: node, zoom: zoom))
                .offset(x: bounds.minX, y: bounds.maxY + 8)
                .id(node.id)
        }
        if !model.isReadOnly {
            HStack(spacing: 2) {
                if node.type.isText {
                    textSizePicker(node)
                }
                iconButton("\u{E40A}", title: "Card color", identifier: "CardTint.\(node.id)", selected: paletteTarget == node.id) {
                    paletteTarget = paletteTarget == node.id ? nil : node.id
                }
            }
            .frame(width: controlWidth, height: 30, alignment: .trailing)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background))
            .offset(
                x: compact ? outsideX : bounds.maxX - controlWidth,
                y: bounds.minY
            )
        }
        if paletteTarget == node.id {
            palette(node)
                .offset(x: min(actionsRight, max(0, model.viewportSize.width - 252)), y: bounds.minY + 32)
        }
    }

    private func cardFace(
        _ node: EditorCanvasDocument.Node, size: Size, selected: Bool, zoom: Float, capturesThumbnail: Bool
    ) -> some View {
        let colors = theme.editorColors
        let accent = node.tint?.color(in: colors)
        let border = selected ? colors.blue : accent?.opacity(0.65) ?? colors.border
        return VStack(alignment: .leading, spacing: 5 * zoom) {
            HStack(spacing: 6 * zoom) {
                glyph(node.type.symbol, size: 15 * zoom)
                    .foregroundColor(accent ?? node.type.color(in: colors))
                    .allowsHitTesting(false)
                Text(L10n.tr(node.type.title))
                    .font(.system(size: Double(12 * zoom), weight: .semibold))
                    .foregroundColor(colors.text)
                    .allowsHitTesting(false)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4 * zoom)
            .frame(height: 22 * zoom)

            cardBody(node, zoom: zoom, selected: selected, capturesThumbnail: capturesThumbnail)
                .frame(width: size.width * zoom, height: (size.height - EditorCanvasDocument.titleHeight) * zoom, alignment: .topLeading)
                .background(RoundedRectangleShape(cornerRadius: 9).fill(colors.surfaceElevated))
                .overlay {
                    RoundedRectangleShape(cornerRadius: 9)
                        .fill(accent?.opacity(node.type.isText ? 0.12 : 0) ?? .clear)
                        .allowsHitTesting(false)
                }
                .overlay {
                    RoundedRectangleShape(cornerRadius: 9).stroke(border, lineWidth: selected ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .overlay(anchor: .bottomTrailing) {
                    if selected && node.type.isText && !model.isReadOnly {
                        RectangleShape().fill(colors.blue)
                            .frame(width: 8, height: 8)
                            .offset(x: 3, y: 3)
                            .allowsHitTesting(false)
                    }
                }
        }
        .frame(width: size.width * zoom, height: size.height * zoom, alignment: .topLeading)
    }

    private func textSizePicker(_ node: EditorCanvasDocument.Node) -> some View {
        let options: [DropDown<Text>.Option] = [
            .init(label: L10n.tr("Smaller text card"), value: "smaller"),
            .init(label: L10n.tr("Larger text card"), value: "larger"),
            .init(label: L10n.tr("Reset card size"), value: "reset"),
        ]
        return DropDown(
            selection: Binding(get: { "" }, set: { choice in
                let current = node.cardSize
                let step: Float = choice == "smaller" ? -40 : 40
                model.resizeText(node.id, to: choice == "reset" ? node.type.cardSize : Size(width: current.width + step, height: current.height + step))
            }),
            options: options,
            identifier: "AdaEditor.ProjectCanvas.TextSize.\(node.id)"
        ) { glyph("\u{E56B}", size: 14) }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
            .accessibilityLabel(L10n.tr("Resize text card"))
    }

    private func palette(_ node: EditorCanvasDocument.Node) -> some View {
        HStack(spacing: 3) {
            tintButton(nil, for: node)
            ForEach(EditorCanvasDocument.Tint.allCases, id: \.rawValue) { tint in
                tintButton(tint, for: node)
            }
        }
        .padding(5)
        .background(RoundedRectangleShape(cornerRadius: 7).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 7).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func tintButton(_ tint: EditorCanvasDocument.Tint?, for node: EditorCanvasDocument.Node) -> some View {
        Button {
            model.setTint(tint, for: node.id)
            paletteTarget = nil
        } label: {
            CircleShape().fill(tint?.color(in: theme.editorColors) ?? theme.editorColors.muted)
                .frame(width: 12, height: 12)
        }
        .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, selected: node.tint == tint))
        .accessibilityLabel(L10n.tr(tint?.title ?? "Default card color"))
        .accessibilityIdentifier("AdaEditor.ProjectCanvas.Tint.\(tint?.rawValue ?? "default")")
    }

    @ViewBuilder private func cardBody(
        _ node: EditorCanvasDocument.Node, zoom: Float, selected: Bool, capturesThumbnail: Bool
    ) -> some View {
        switch node.type {
        case .note, .text:
            TextEditor(
                L10n.text("Text"),
                text: Binding(
                    get: { model.document?.nodes.first { $0.id == node.id }?.text ?? node.text },
                    set: { model.editNote(node.id, text: $0) }
                ),
                showsLineNumbers: false,
                showsScrollIndicators: false,
                wrapsLines: true
            )
            .font(.system(size: Double(max(8, 13 * zoom))))
            .foregroundColor(theme.editorColors.text)
            .accentColor(theme.editorColors.blue)
            .textEditorColors(
                TextEditorColors(
                    background: .clear,
                    border: .clear,
                    focusedBorder: .clear,
                    gutter: .clear,
                    gutterRule: .clear,
                    currentLineBackground: .clear,
                    selection: theme.editorColors.blue.opacity(0.24)
                )
            )
            .textEditorEditable(!model.isReadOnly)
            .onContainedFocusChange { focused in
                if focused { model.selectCard(node.id) }
            }
            .padding(9 * zoom)
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.NoteText.\(node.id)")
        case .table:
            table(node, zoom: zoom)
        default:
            let url = model.assetURL(for: node)
            let thumbnail = url.flatMap { thumbnails[$0] }
            EditorCanvasAssetCard(
                node: node,
                url: url,
                zoom: zoom,
                onOpen: {
                    if let preview = previewAction(node) {
                        preview()
                    } else if let url, node.type == .video {
                        _ = EditorPlatformFileActions.openInDefaultApplication(url)
                    }
                },
                resourceRoot: resourceRoot,
                isActive: selected && !model.canvas.panMode,
                onSelect: node.type.supportsComposer ? { model.selectCard(node.id) } : nil,
                thumbnail: {
                    if case .ready(let image)? = thumbnail {
                        return image
                    }
                    return nil
                }(),
                thumbnailFailed: {
                    if case .unavailable? = thumbnail {
                        return true
                    }
                    return false
                }(),
                capturesThumbnail: capturesThumbnail,
                onThumbnail: { image in
                    if let url {
                        thumbnails[url] = image.map(Thumbnail.ready) ?? .unavailable
                    }
                }
            )
            .id(url?.path ?? node.id)
        }
    }

    private var activeModelCard: EditorCanvasDocument.Node? {
        guard !model.canvas.panMode, model.canvas.zoom >= 0.8, let node = model.selectedNote,
              node.type == .model, viewportBounds.intersects(cardBounds(node)), model.assetURL(for: node) != nil else {
            return nil
        }
        return node
    }

    private var viewportBounds: Rect {
        Rect(x: 0, y: 0, width: model.viewportSize.width, height: model.viewportSize.height)
    }

    private func thumbnailCandidate(in nodes: [EditorCanvasDocument.Node]) -> String? {
        guard model.canvas.zoom >= 0.8 else {
            return nil
        }
        let viewport = viewportBounds
        let selected = model.selectedNote?.id
        let candidates = nodes.filter { $0.id == selected } + nodes.filter { $0.id != selected }
        return candidates.first { node in
            guard node.type == .model else {
                return false
            }
            guard viewport.intersects(cardBounds(node)), let url = model.assetURL(for: node) else {
                return false
            }
            return thumbnails[url] == nil
        }?.id
    }

    private func cardBounds(_ node: EditorCanvasDocument.Node) -> Rect {
        let zoom = model.canvas.zoom
        let position = model.canvas.previewPositions[node.id] ?? Vector2(node.x, node.y)
        let origin = EditorNodeCanvasGeometry.normalizedPosition(position) * zoom + model.canvas.pan
        let size = model.size(for: node)
        return Rect(x: origin.x, y: origin.y, width: size.width * zoom, height: size.height * zoom)
    }

    private func panelWidth(for node: EditorCanvasDocument.Node, zoom: Float) -> Float {
        min(max(190, model.viewportSize.width - 32), max(256, min(420, node.cardSize.width * zoom)))
    }

    private func revealComposer(_ node: EditorCanvasDocument.Node) {
        let viewport = model.viewportSize
        guard viewport.width > 0, viewport.height > 0, !model.interaction.hasPointerCapture else {
            return
        }
        let zoom = model.canvas.zoom
        let bounds = cardBounds(node)
        let anchor = Vector2(bounds.minX, bounds.minY)
        let panel = panelWidth(for: node, zoom: zoom)
        let height = bounds.height + 240
        let target = Vector2(
            min(max(12, anchor.x), max(12, viewport.width - panel - 12)),
            min(max(12, anchor.y), max(12, viewport.height - height))
        )
        model.canvas.setPan(model.canvas.pan + target - anchor)
    }

    private func table(_ node: EditorCanvasDocument.Node, zoom: Float) -> some View {
        VStack(spacing: 5 * zoom) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 5 * zoom) {
                    ForEach(0..<2, id: \.self) { column in
                        let index = row * 2 + column
                        TextField(
                            "",
                            text: Binding(
                                get: {
                                    let cells = model.document?.nodes.first { $0.id == node.id }?.cells ?? []
                                    return cells.indices.contains(index) ? cells[index] : ""
                                },
                                set: { model.editCell(node.id, index: index, text: $0) }
                            )
                        )
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: Double(max(8, 12 * zoom))))
                        .padding(.horizontal, 5 * zoom)
                        .frame(height: 30 * zoom)
                        .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background))
                        .disabled(model.isReadOnly)
                        .accessibilityIdentifier("AdaEditor.ProjectCanvas.Cell.\(node.id).\(index)")
                    }
                }
            }
        }
        .padding(10 * zoom)
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            Button {
                showsAddMenu.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(verbatim: "+")
                    Text(L10n.tr("Add to Canvas"))
                }
            }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, selected: showsAddMenu, bordered: true))
            .disabled(model.isReadOnly)
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.AddElements")
            Button(L10n.tr("Pan")) { model.canvas.panMode.toggle() }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, selected: model.canvas.panMode))
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.Pan")
            zoomButton("−", title: "Zoom out", identifier: "ZoomOut", factor: 1 / 1.2)
            Button {
                zoom(by: 1 / model.canvas.zoom)
            } label: {
                Text(verbatim: "\(Int((model.canvas.zoom * 100).rounded()))%")
                    .frame(minWidth: 39)
            }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
            .accessibilityLabel(L10n.tr("Actual Size"))
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.ZoomReset")
            zoomButton("+", title: "Zoom in", identifier: "ZoomIn", factor: 1.2)
            Button(L10n.tr("Fit")) {
                model.canvas.fit(items, in: model.viewportSize)
            }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
            .accessibilityLabel(L10n.tr("Fit to View"))
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.ZoomFit")
        }
        .padding(4)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 8).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var addMenu: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(EditorCanvasDocument.Kind.allCases.filter { $0 != .asset && $0 != .note }, id: \.rawValue) { kind in
                menuButton(kind.title, icon: kind.symbol) {
                    showsAddMenu = false
                    switch kind {
                    case .text: model.addText()
                    case .table: model.addTable()
                    default:
                        if kind.supportsComposer { model.addMedia(kind) } else { showAssets(kind) }
                    }
                }
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.Add.\(kind.rawValue)")
            }
            menuButton("From Project Assets", icon: EditorProjectTreeIcon.folder) {
                showsAddMenu = false
                showAssets(nil)
            }
        }
        .frame(width: 208)
        .padding(6)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 8).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var assetPicker: some View {
        let candidates = projectItems.filter { item in
            guard !item.isFolder, !item.isSymbolicLink, let url = itemURL(item),
                  url.pathExtension.lowercased() != EditorCanvasDocument.fileExtension,
                  assetKind.map({ EditorCanvasDocument.Kind.assetKind(for: url) == $0 }) ?? true else {
                return false
            }
            return assetQuery.isEmpty || item.relativePath.localizedCaseInsensitiveContains(assetQuery)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.tr(assetKind?.title ?? "From Project Assets"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                iconButton("\u{E5CD}", title: "Close", identifier: "CloseAssets", action: dismissMenus)
            }
            EditorUIDesignerField(placeholder: "Search assets", text: $assetQuery)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.SearchAssets")
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if candidates.isEmpty {
                        Text(L10n.tr("No matching assets"))
                            .foregroundColor(theme.editorColors.muted)
                            .font(.system(size: 12))
                            .padding(8)
                    }
                    ForEach(Array(candidates.prefix(100)), id: \.id) { item in
                        let appearance = EditorProjectFileAppearance.resolve(for: item)
                        menuButton(item.relativePath, icon: appearance.symbol, verbatim: true) {
                            if let url = itemURL(item) {
                                applyAssets([url])
                            }
                            dismissMenus()
                        }
                        .accessibilityIdentifier("AdaEditor.ProjectCanvas.Asset.\(item.relativePath)")
                    }
                }
            }
            .frame(height: 230)
            if let onImportAssets {
                if let importIssue {
                    Text(L10n.tr(importIssue))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.controlWarning)
                }
                Button(L10n.tr("Import Assets...")) {
                    let filter = assetKind
                    let target = assetTarget
                    Task { @MainActor in
                        guard let selected = await ProjectOpenPicker.pickAssetImportURLs(), showsAssets, assetTarget == target else {
                            return
                        }
                        let sources = selected.filter { url in
                            filter.map { EditorCanvasDocument.Kind.assetKind(for: url) == $0 } ?? true
                        }
                        guard !sources.isEmpty else {
                            importIssue = "No matching assets"
                            return
                        }
                        let imported = onImportAssets(sources)
                        guard !imported.isEmpty else {
                            importIssue = "Unable to import Canvas assets."
                            return
                        }
                        applyAssets(imported)
                        dismissMenus()
                    }
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.ImportAssets")
            }
        }
        .padding(14)
        .frame(maxWidth: 465)
        .background(RoundedRectangleShape(cornerRadius: 10).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 10).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
        .padding(16)
        .accessibilityIdentifier("AdaEditor.ProjectCanvas.AssetPicker")
    }

    private func referencePicker(_ target: EditorCanvasDocument.Node) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L10n.tr("Link references")).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
                Button(L10n.tr("Done"), action: dismissMenus)
                    .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
            }
            let candidates = (model.document?.nodes ?? []).filter { $0.type.suppliesReference && $0.id != target.id }
            if candidates.isEmpty {
                Text(L10n.tr("Add text, a document, or an image to link it here."))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(candidates) { source in
                            let linked = target.inputs?.contains(source.id) == true
                            menuButton(referenceName(source), icon: linked ? "\u{E5CA}" : source.type.symbol, verbatim: true) {
                                if linked {
                                    model.disconnect(source.id, from: target.id)
                                } else {
                                    model.connect(source.id, to: target.id)
                                }
                            }
                            .disabled(model.isReadOnly)
                            .accessibilityIdentifier("AdaEditor.ProjectCanvas.Reference.\(source.id)")
                        }
                    }
                }
                .frame(height: 200)
            }
        }
        .padding(14)
        .frame(maxWidth: 420)
        .background(RoundedRectangleShape(cornerRadius: 10).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 10).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
        .padding(16)
        .accessibilityIdentifier("AdaEditor.ProjectCanvas.ReferencePicker")
    }

    private func referenceName(_ node: EditorCanvasDocument.Node) -> String {
        if let path = node.assetPath {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return node.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? L10n.tr(node.type.title)
    }

    private func generationCard(_ node: EditorCanvasDocument.Node) -> some View {
        EditorCanvasGenerationCard(
            model: model,
            node: node,
            modelOptions: modelOptions,
            currentModelName: currentModelName,
            modelIssue: modelIssue,
            loadImageRoute: imageRoute,
            onChooseReferences: { referenceTarget = node.id },
            onChooseAsset: { showAssets(node.type, for: node.id) },
            onGenerate: generationAction(node),
            onPreview: previewAction(node),
            onSave: node.draftScene == nil ? nil : {
                if let path = model.saveScene(node.id) {
                    onGeneratedAsset?(path)
                    if let saved = model.node(node.id), let url = model.assetURL(for: saved) {
                        onOpenAsset?(path, url, .scene)
                    }
                }
            }
        )
    }

    private func previewAction(_ node: EditorCanvasDocument.Node) -> (() -> Void)? {
        if let yaml = node.draftScene, model.assetURL(for: node) != nil, let onPreviewScene {
            return { onPreviewScene(yaml) }
        }
        if let url = model.assetURL(for: node), let path = node.assetPath, let onOpenAsset {
            return { onOpenAsset(path, url, node.type) }
        }
        return nil
    }

    private func generationAction(_ node: EditorCanvasDocument.Node) -> (() -> Void)? {
        switch node.type {
        case .image:
            imageRun.map { run in
                { model.generate(node.id, run: run) { [onGeneratedAsset] in onGeneratedAsset?($0) } }
            }
        case .model, .scene:
            author.map { author in
                { model.generate(node.id, author: author) { [onGeneratedAsset] in onGeneratedAsset?($0) } }
            }
        default: nil
        }
    }

    private func applyAssets(_ urls: [URL]) {
        if let target = assetTarget, let first = urls.first {
            model.attachAsset(first, to: target)
        } else {
            model.addAssets(urls)
        }
    }

    private func showAssets(_ kind: EditorCanvasDocument.Kind?, for target: String? = nil) {
        assetTarget = target
        assetQuery = ""
        importIssue = nil
        assetKind = kind
        showsAssets = true
    }

    private func dismissMenus() {
        referenceTarget = nil
        assetTarget = nil
        showsAssets = false
        showsAddMenu = false
    }

    private func itemURL(_ item: EditorProjectSidebarViewModel.Item) -> URL? {
        EditorViewModel.absoluteFilePath(from: item.id).map { URL(fileURLWithPath: $0) }
    }

    private func zoom(by factor: Float) {
        model.canvas.zoom(by: factor, around: [model.viewportSize.width / 2, model.viewportSize.height / 2])
    }

    private func zoomButton(_ label: String, title: String, identifier: String, factor: Float) -> some View {
        Button(action: { zoom(by: factor) }) {
            Text(verbatim: label).frame(minWidth: 12)
        }
        .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.ProjectCanvas.\(identifier)")
    }

    private func menuButton(_ title: String, icon: String, verbatim: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                glyph(icon)
                Text(verbatim: verbatim ? title : L10n.tr(title)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
    }

    private func iconButton(
        _ icon: String, title: String, identifier: String, selected: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { glyph(icon) }
            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, selected: selected))
            .accessibilityLabel(L10n.tr(title))
            .accessibilityIdentifier("AdaEditor.ProjectCanvas.\(identifier)")
    }

    private func glyph(_ code: String, size: Float = 17) -> some View {
        EditorShaderGraphSymbol(glyph: code, size: Double(size))
    }

    private func diagnostic(_ issue: String) -> some View {
        HStack(spacing: 8) {
            Text(L10n.tr(issue))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.controlWarning)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.Diagnostic")
            Spacer(minLength: 0)
            if confirmsDiscard {
                Button(L10n.tr("Discard Local Edits and Reload")) {
                    confirmsDiscard = false
                    model.reloadFromDisk(discardChanges: true)
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
                Button(L10n.tr("Cancel")) { confirmsDiscard = false }
                    .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
            } else {
                Button(L10n.tr("Reload from Disk")) {
                    if model.isDirty {
                        confirmsDiscard = true
                    } else {
                        model.reloadFromDisk()
                    }
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
            }
        }
        .padding(8)
    }

    private var items: [EditorNodeCanvasItem] {
        (model.document?.nodes ?? []).map { node in
            EditorNodeCanvasItem(
                id: node.id,
                title: node.type.title,
                position: [node.x, node.y],
                inputs: node.type.supportsComposer ? [.init(id: "context", title: "", type: "canvas-reference")] : [],
                outputs: node.type.suppliesReference ? [.init(id: "reference", title: "", type: "canvas-reference")] : [],
                cardSize: model.size(for: node),
                bodyStartsAt: EditorCanvasDocument.titleHeight,
                isResizable: node.type.isText && !model.isReadOnly
            )
        }
    }
}
