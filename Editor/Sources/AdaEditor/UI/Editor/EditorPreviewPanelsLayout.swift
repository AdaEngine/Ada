@_spi(AdaEngine) import AdaEngine
import Observation

@Observable
@MainActor
final class EditorPreviewResizeState {
    private(set) var width = EditorPreviewSplitLayout.defaultPreviewWidth
    @ObservationIgnored private var dragStart: Float?

    func visibleWidth(_ available: Float) -> Float {
        min(width, max(0, available - EditorPreviewSplitLayout.dividerWidth - 48))
    }

    func resize(translation: Float, availableWidth: Float) {
        let start = dragStart ?? visibleWidth(availableWidth)
        dragStart = start
        width = max(260, min(start - translation, availableWidth - EditorPreviewSplitLayout.dividerWidth - 48))
    }

    func endDrag() {
        dragStart = nil
    }
}

struct EditorPreviewPanelsLayout: Layout {
    let state: EditorPreviewResizeState

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard subviews.count == 3 else {
            return
        }
        let previewWidth = state.visibleWidth(bounds.width)
        let divider = min(bounds.width, EditorPreviewSplitLayout.dividerWidth)
        let editorWidth = max(0, bounds.width - divider - previewWidth)
        let hitSize = AdaEngineStyleLayoutSpec.dividerHitSize
        let positions = [Float(0), editorWidth + divider, editorWidth - (hitSize - divider) / 2]
        for (index, width) in [editorWidth, previewWidth, hitSize].enumerated() {
            var childProposal = proposal
            childProposal.width = width
            childProposal.height = bounds.height
            subviews[index].place(at: Point(bounds.minX + positions[index], bounds.minY), anchor: .topLeading, proposal: childProposal)
        }
    }
}
