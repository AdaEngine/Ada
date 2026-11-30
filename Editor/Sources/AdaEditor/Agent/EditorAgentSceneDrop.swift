import Foundation
import Math
import Observation

/// Coordinates hierarchy drags and the prompt mounted in the same project window.
@MainActor
@Observable
final class EditorAgentSceneDrop {
    struct Source: Equatable {
        let documentID: String
        let entityID: String
    }

    private struct Prompt {
        let id: UUID
        let frame: () -> Rect
        let insert: (EditorAgentSceneContext) -> Void
    }

    private struct Drag {
        let source: Source
        let promptID: UUID?
        var cancelled = false
    }

    private(set) var targetedPromptID: UUID?
    @ObservationIgnored private var prompt: Prompt?
    @ObservationIgnored private var drag: Drag?

    func registerPrompt(id: UUID, frame: @escaping () -> Rect, insert: @escaping (EditorAgentSceneContext) -> Void) {
        if prompt?.id != id {
            invalidateDraft()
        }
        prompt = Prompt(id: id, frame: frame, insert: insert)
    }

    func unregisterPrompt(id: UUID) {
        guard prompt?.id == id else {
            return
        }
        invalidateDraft()
        prompt = nil
    }

    func invalidateDraft() {
        if drag?.promptID != nil {
            drag?.cancelled = true
        }
        setTargetedPrompt(nil)
    }

    func invalidateSource(documentID: String) {
        guard drag?.source.documentID == documentID else {
            return
        }
        drag?.cancelled = true
        setTargetedPrompt(nil)
    }

    func begin(source: Source) {
        drag = Drag(source: source, promptID: prompt?.id)
        setTargetedPrompt(nil)
    }

    func update(source: Source, at location: Point) {
        guard drag?.source == source else {
            return
        }
        setTargetedPrompt(target(at: location)?.id)
    }

    /// A consumed drop must not also reparent the dragged row.
    func finish(source: Source, at location: Point, resolve: () -> EditorAgentSceneContext?) -> Bool {
        guard let drag, drag.source == source else {
            return false
        }
        defer { cancel(source: source) }
        if drag.cancelled {
            return true
        }
        guard let target = target(at: location) else {
            return false
        }
        if let context = resolve() {
            target.insert(context)
        }
        return true
    }

    func cancel(source: Source) {
        guard drag?.source == source else {
            return
        }
        drag = nil
        setTargetedPrompt(nil)
    }

    private func target(at location: Point) -> Prompt? {
        guard let drag, !drag.cancelled, let prompt, drag.promptID == prompt.id else {
            return nil
        }
        let frame = prompt.frame()
        return frame.width > 0 && frame.height > 0 && frame.contains(point: location) ? prompt : nil
    }

    private func setTargetedPrompt(_ id: UUID?) {
        if targetedPromptID != id {
            targetedPromptID = id
        }
    }
}
