import Foundation

/// A scene edit that is still being dragged: visible in the viewport, not yet in history or autosave.
struct EditorScenePreview {
    var interaction: String
    var original: EditorSceneDocument
}

extension EditorWorkbenchViewModel {
    /// Shows an edit of the scene as it was before the drag. Every other scene edit, Undo and save end the drag first.
    func previewSceneEdit(id documentID: String, interaction: String, update: (inout EditorSceneModel) throws -> Void) throws {
        if let preview = scenePreview, preview.interaction != interaction || preview.original.id != documentID {
            endScenePreview()
        }
        guard let index = storedDocumentIndex(id: documentID), case let .scene(current) = storedDocument(at: index) else {
            return
        }
        let original = scenePreview?.original ?? current
        guard !original.isReadOnly, !original.isLoading, let before = original.sceneModel ?? EditorSceneFileLoader.model(from: original.content) else {
            throw EditorTweakProblem("The scene cannot be edited.")
        }
        var model = before
        try update(&model)
        var document = original
        if model != before {
            // Writing the whole scene as YAML is too slow for every step of a drag. JSON is also valid YAML,
            // and the end of the drag writes the scene's own format.
            // JSON cannot express infinity or NaN; a scene holding one takes the slower way.
            if let json = try? JSONEncoder().encode(model), let text = String(bytes: json, encoding: .utf8) {
                document.content = text
            } else {
                document.content = try model.encodedYAML(updatingEntitiesFrom: before, in: original.content)
            }
            document.sceneModel = model
            document.isDirty = true
            document.statusMessage = "Edited"
            document.errorMessage = nil
        }
        scenePreview = EditorScenePreview(interaction: interaction, original: original)
        openDocuments[index] = .scene(document)
        notifyActiveDocumentChangedIfNeeded(documentID: documentID)
    }

    /// Puts back the scene from before the drag.
    func cancelScenePreview() {
        guard let preview = scenePreview else {
            return
        }
        scenePreview = nil
        let id = preview.original.id
        guard let index = storedDocumentIndex(id: id), case .scene = storedDocument(at: index) else {
            return
        }
        openDocuments[index] = .scene(preview.original)
        notifyActiveDocumentChangedIfNeeded(documentID: id)
    }

    /// Ends the drag before another edit replaces the scene, and returns that edit in the scene's own format.
    /// The viewport encodes from the content it has cached, which during a drag is JSON.
    func endScenePreview(replacedBy document: EditorSceneDocument) -> EditorSceneDocument {
        let preview = scenePreview
        endScenePreview()
        guard let original = preview?.original, original.id == document.id,
            document.content.hasPrefix("{"), !original.content.hasPrefix("{"),
            let model = document.sceneModel,
            let before = original.sceneModel ?? EditorSceneFileLoader.model(from: original.content),
            let content = try? model.encodedYAML(updatingEntitiesFrom: before, in: original.content)
        else {
            return document
        }
        var rewritten = document
        rewritten.content = content
        return rewritten
    }

    /// Records the dragged edit as one history step.
    func endScenePreview() {
        guard let preview = scenePreview else {
            return
        }
        scenePreview = nil
        let id = preview.original.id
        guard let index = storedDocumentIndex(id: id), case .scene(var document) = storedDocument(at: index),
            document.content != preview.original.content,
            let model = document.sceneModel,
            let before = preview.original.sceneModel ?? EditorSceneFileLoader.model(from: preview.original.content)
        else {
            return
        }
        // Encoding cannot fail for a model that was just encoded; the JSON stays readable if it ever does.
        document.content = (try? model.encodedYAML(updatingEntitiesFrom: before, in: preview.original.content)) ?? document.content
        openDocuments[index] = .scene(document)
        recordSceneEdit(from: preview.original, to: document)
        notifyActiveDocumentChangedIfNeeded(documentID: id)
        onDocumentEdited?(id)
    }
}
