@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

struct EditorSceneLoadingProgress: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case document, collecting, resources, objects }
    var phase: Phase = .collecting
    var completed = 0
    var total = 0
    var resourceName: String?

    var fractionCompleted: Float? {
        phase == .resources && total > 0 ? Float(completed) / Float(total) : nil
    }
}

/// Only the progress strip observes resource changes. The viewport and its
/// scene graph remain mounted throughout a load.
@MainActor
@Observable
final class EditorSceneProgressState {
    var value = EditorSceneLoadingProgress()
}

struct EditorSceneLoadingIndicator: View {
    let state: EditorSceneProgressState

    var body: some View {
        EditorSceneLoadingProgressView(progress: state.value)
    }
}

struct EditorSceneLoadingProgressView: View {
    let progress: EditorSceneLoadingProgress
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            strip(width: geometry.size.width)
        }
        .frame(height: 36)
        .allowsHitTesting(false)
        .accessibilityLabel(title + ". " + L10n.tr("View only"))
        .accessibilityIdentifier("AdaEditor.SceneViewport.Loading")
    }

    private func strip(width: Float) -> some View {
        let compact = width < 500
        let tiny = width < 260
        let fraction = progress.fractionCompleted.map { min(1, max(0, $0)) }
        return VStack(spacing: 0) {
            theme.editorColors.border.frame(width: width, height: 1)
            HStack(spacing: compact ? 6 : 12) {
                Text(tiny ? shortTitle : title)
                    .font(.system(size: compact ? 12 : 13))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                    .accessibilityIdentifier("AdaEditor.SceneViewport.Loading.Phase")
                if width >= 600, let name = progress.resourceName, progress.phase == .resources {
                    Text(verbatim: name)
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                        .lineLimit(1)
                        .frame(width: max(0, width - 465), alignment: .leading)
                        .accessibilityIdentifier("AdaEditor.SceneViewport.Loading.Asset")
                }
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Text("\u{E897}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.muted)
                    if !compact { Text(L10n.tr("View only")).font(.system(size: 13)).foregroundColor(theme.editorColors.text) }
                }
                .accessibilityIdentifier("AdaEditor.SceneViewport.Loading.Lock")
            }
            .padding(.horizontal, compact ? 8 : 14)
            .frame(width: width, height: 32)
            ZStack(anchor: .leading) {
                theme.editorColors.border.frame(width: width, height: 3)
                if let fraction {
                    theme.editorColors.blue.frame(width: width * fraction, height: 3)
                        .accessibilityIdentifier("AdaEditor.LoadingProgress.Fill")
                }
            }
            .frame(width: width, height: 3)
            .accessibilityIdentifier("AdaEditor.LoadingProgress.Bar")
        }
        .background(theme.editorColors.surface)
    }

    private var shortTitle: String {
        if progress.fractionCompleted != nil {
            return "\(progress.completed) / \(progress.total)"
        }
        return L10n.tr("Loading…")
    }

    private var title: String {
        switch progress.phase {
        case .document: L10n.text("Reading scene data…")
        case .collecting: L10n.text("Finding scene resources…")
        case .resources where progress.total > 0: L10n.text("Loading resources · \(progress.completed) of \(progress.total)")
        case .resources: L10n.text("Finding scene resources…")
        case .objects: L10n.text("Creating scene objects…")
        }
    }
}
