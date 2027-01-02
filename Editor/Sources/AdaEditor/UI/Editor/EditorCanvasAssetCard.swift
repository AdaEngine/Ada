@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorCanvasDocument.Kind {
    var title: String {
        switch self {
        case .note, .text: "Text"
        case .table: "Table"
        case .document: "Document"
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .model: "3D model"
        case .scene: "Scene"
        case .asset: "Asset"
        }
    }

    var symbol: String {
        switch self {
        case .note, .text: "\u{E24B}"
        case .table: "\u{E8F1}"
        case .document: EditorProjectTreeIcon.article
        case .image: EditorProjectTreeIcon.image
        case .video: "\u{E04F}"
        case .audio: EditorProjectTreeIcon.audioFile
        case .model: EditorProjectTreeIcon.mesh
        case .scene: EditorProjectTreeIcon.scene
        case .asset: EditorProjectTreeIcon.description
        }
    }

    func color(in colors: EditorThemeColors) -> Color {
        switch self {
        case .note, .text, .document, .asset: colors.muted
        case .table, .image, .video: colors.controlInfo
        case .scene, .model: colors.purple
        case .audio: EditorProjectFileAppearance.audio.color(in: colors)
        }
    }
}

extension EditorCanvasDocument.Tint {
    var title: String {
        switch self {
        case .blue: "Blue card color"
        case .green: "Green card color"
        case .amber: "Amber card color"
        case .purple: "Purple card color"
        case .rose: "Rose card color"
        }
    }

    func color(in colors: EditorThemeColors) -> Color {
        switch self {
        case .blue: colors.controlInfo
        case .green: colors.controlPositive
        case .amber: colors.controlWarning
        case .purple: colors.controlInspect
        case .rose: colors.controlDestructive
        }
    }
}

struct EditorCanvasAssetCard: View {
    let node: EditorCanvasDocument.Node
    let url: URL?
    let zoom: Float
    let onOpen: () -> Void
    var resourceRoot: URL?
    var isActive = false
    var onSelect: (() -> Void)?
    var thumbnail: Image?
    var thumbnailFailed = false
    var capturesThumbnail = false
    var onThumbnail: ((Image?) -> Void)?

    @Environment(\.theme) private var theme
    @State private var preview: Preview?
    @State private var audio = EditorAudioPreviewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let url {
                if let onSelect, !isActive {
                    assetPreview.onTapGesture(perform: onSelect)
                } else {
                    assetPreview
                }
                HStack(spacing: 4) {
                    Text(verbatim: url.lastPathComponent)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .foregroundColor(theme.editorColors.text)
                    Spacer(minLength: 0)
                    if zoom >= 0.6 {
                        Button(L10n.tr("Open")) { onOpen() }
                            .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors))
                            .accessibilityIdentifier("AdaEditor.ProjectCanvas.OpenAsset.\(node.id)")
                    }
                }
            } else if node.assetPath == nil, let onSelect {
                emptyPreview.onTapGesture(perform: onSelect)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.tr("Asset file is unavailable."))
                        .foregroundColor(theme.editorColors.controlWarning)
                    Text(verbatim: node.assetPath ?? "")
                        .foregroundColor(theme.editorColors.muted)
                        .lineLimit(2)
                }
                .font(.system(size: 12))
            }
        }
        .padding(8 * zoom)
        .task {
            guard let url else {
                return
            }
            let loaded = await Self.loadPreview(url: url, kind: node.type)
            guard !Task.isCancelled else {
                return
            }
            await MainActor.run { preview = loaded }
        }
        .onChange(of: zoom < 0.6) { _, compact in
            if compact {
                audio.stop()
            }
        }
        .onDisappear { audio.stop() }
    }

    private var emptyPreview: some View {
        VStack(spacing: 6) {
            EditorShaderGraphSymbol(glyph: node.type.symbol, size: 27)
                .foregroundColor(node.type.color(in: theme.editorColors))
            Text(L10n.tr("No asset yet"))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RectangleShape().fill(Color.clear))
    }

    @ViewBuilder private var assetPreview: some View {
        if let url, node.type == .model {
            if zoom >= 0.8 && (isActive || capturesThumbnail) {
                EditorStudioModelPreview(
                    file: url,
                    interactive: isActive,
                    resourceRoot: resourceRoot,
                    capture: capturesThumbnail ? { onThumbnail?($0) } : nil,
                    onFailure: { onThumbnail?(nil) }
                )
                .frame(maxWidth: .infinity)
                .frame(height: (node.cardSize.height - EditorCanvasDocument.titleHeight - 16) * zoom - 36)
                .allowsHitTesting(isActive)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.ModelPreview.\(node.id)")
            } else if thumbnailFailed {
                Text(L10n.tr("Preview unavailable"))
                    .foregroundColor(theme.editorColors.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let thumbnail {
                thumbnail.resizable()
                    .aspectRatio(Float(thumbnail.width) / Float(max(1, thumbnail.height)), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EditorShaderGraphSymbol(glyph: node.type.symbol, size: 27)
                    .foregroundColor(node.type.color(in: theme.editorColors))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if case let .image(image) = preview {
            image.resizable()
                .aspectRatio(Float(image.width) / Float(max(1, image.height)), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(height: 131 * zoom)
                .mask(RoundedRectangleShape(cornerRadius: 6))
                .allowsHitTesting(false)
                .accessibilityIdentifier("AdaEditor.ProjectCanvas.ImagePreview.\(node.id)")
        } else if case let .document(text) = preview {
            ScrollView {
                Text(verbatim: text)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 75 * zoom)
        } else if node.type == .audio && zoom >= 0.6 {
            HStack(spacing: 4) {
                Button(L10n.tr(audio.state == .playing ? "Pause" : "Listen")) {
                    audio.togglePlayback(path: url?.path)
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
                .disabled(audio.state == .loading)
                Text(L10n.tr(audio.errorKey ?? audio.statusKey))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(2)
            }
        } else {
            VStack(spacing: 4) {
                EditorShaderGraphSymbol(glyph: node.type.symbol, size: 26)
                    .foregroundColor(node.type.color(in: theme.editorColors))
                if case .unavailable? = preview, node.type == .image {
                    Text(L10n.tr("Unable to load image preview."))
                        .font(.system(size: 11))
                        .foregroundColor(theme.editorColors.muted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
    }

    private enum Preview: Sendable {
        case image(Image)
        case document(String)
        case unavailable
    }

    @concurrent private static func loadPreview(url: URL, kind: EditorCanvasDocument.Kind) async -> Preview? {
        switch kind {
        case .image:
            return (try? Image(contentsOf: url)).map(Preview.image) ?? .unavailable
        case .document:
            guard let file = try? FileHandle(forReadingFrom: url) else {
                return .unavailable
            }
            defer { try? file.close() }
            let data = (try? file.read(upToCount: 4096)) ?? Data()
            return .document(String(bytes: data, encoding: .utf8) ?? "")
        default:
            return nil
        }
    }
}
