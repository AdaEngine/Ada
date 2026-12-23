@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

/// The saved state of one open document, observed apart from `EditorWorkbenchViewModel.openDocuments`.
///
/// A successful save changes only this state. Views that show it (a tab's dirty marker) read it here,
/// so saving does not invalidate the views that render the document itself (scene editor, hierarchy, Inspector).
@Observable
@MainActor
final class EditorDocumentSaveState {
    private(set) var isDirty: Bool

    init(isDirty: Bool) {
        self.isDirty = isDirty
    }

    /// Notifies observers only when the value changes.
    func update(isDirty: Bool) {
        if self.isDirty != isDirty {
            self.isDirty = isDirty
        }
    }
}

extension EditorWorkbenchViewModel {
    /// The observable saved state of an open document. Reading it does not observe `openDocuments`.
    func saveState(for documentID: String) -> EditorDocumentSaveState {
        if let state = documentSaveStates[documentID] {
            return state
        }
        let state = EditorDocumentSaveState(isDirty: storedDocument(id: documentID)?.isDirty ?? false)
        documentSaveStates[documentID] = state
        return state
    }

    func synchronizeSaveStates() {
        guard !documentSaveStates.isEmpty else {
            return
        }
        for (documentID, state) in documentSaveStates {
            guard let document = storedDocument(id: documentID) else {
                documentSaveStates[documentID] = nil
                continue
            }
            state.update(isDirty: document.isDirty)
        }
    }

    @discardableResult
    func saveSceneDocument(id documentID: String) -> Bool {
        if scenePreview?.original.id == documentID {
            endScenePreview()
        }
        guard let index = storedDocumentIndex(id: documentID), case let .scene(current) = storedDocument(at: index) else {
            return false
        }
        if current.isLoading || current.previewOwner != nil {
            return !current.isDirty
        }

        var saved = current
        let didSave = Self.writeSceneDocument(&saved)
        if didSave, saved.differsOnlyInSavedState(from: current) {
            // Intentionally neither notifies `openDocuments` nor calls `onActiveDocumentChanged`:
            // the content is unchanged, and views of the saved state observe `EditorDocumentSaveState`.
            storeSavedState(of: .scene(saved), at: index)
        } else {
            updateSceneDocument(id: documentID) { $0 = saved }
        }
        if didSave {
            recordAchievementSave(scene: saved, previousContent: current.lastSavedContent)
        }
        return didSave
    }

    private static func writeSceneDocument(_ document: inout EditorSceneDocument) -> Bool {
        guard !document.isReadOnly else {
            document.statusMessage = "Save blocked: file is read-only"
            document.errorMessage = document.errorMessage ?? "Symbolic-link scene files are read-only in the editor."
            return false
        }
        guard let absolutePath = document.absolutePath else {
            document.statusMessage = "Sample scene cannot be saved"
            return false
        }

        do {
            // Preparation and authored edits keep this validated model with its content.
            // Autosaving a selection must not decode the large geometry payload again.
            let sceneModel = try document.sceneModel ?? EditorSceneModel.decode(from: document.content)
            if let lastSavedContent = document.lastSavedContent {
                let currentDiskContent = try String(contentsOf: URL(fileURLWithPath: absolutePath), encoding: .utf8)
                guard currentDiskContent == lastSavedContent else {
                    document.statusMessage = "Save blocked: file changed on disk"
                    document.errorMessage = "Reload the scene before overwriting external changes."
                    return false
                }
            }

            try document.content.write(to: URL(fileURLWithPath: absolutePath), atomically: true, encoding: .utf8)
            document.sceneModel = sceneModel
            let loadSummary = EditorSceneLoadSummary(entityCount: sceneModel.entities.count, warnings: [])
            if document.loadSummary != loadSummary {
                document.loadSummary = loadSummary
            }
            document.lastSavedContent = document.content
            document.isDirty = false
            document.errorMessage = nil
            document.statusMessage = "Saved"
            return true
        } catch {
            document.statusMessage = "Save blocked"
            document.errorMessage = error.localizedDescription
            return false
        }
    }

    /// Applies an edit made by a scene viewport to the open document.
    ///
    /// - Parameter base: The document the viewport rendered and edited. A save since then changes only the
    ///   saved state, which views do not observe, so an edit of the current content keeps the newer saved content.
    func applySceneViewportEdit(_ document: EditorSceneDocument, base: EditorSceneDocument? = nil) {
        var document = document
        if let base, let stored = sceneDocument(id: document.id), base.content == stored.content,
            document.lastSavedContent == base.lastSavedContent {
            document.lastSavedContent = stored.lastSavedContent
        } else if let previous = document.lastSavedContent, let saved = sceneDocument(id: document.id)?.lastSavedContent,
            previous != saved, EditorSceneModel.onlyEditorStateChanged(from: previous, to: saved) {
            // Selection can autosave while the viewport still holds the previous document.
            document.lastSavedContent = saved
        }
        replaceSceneDocument(document)
    }
}

extension EditorSceneDocument {
    /// Whether the documents differ only in what a save changes: the saved content, the dirty flag and the status.
    func differsOnlyInSavedState(from other: EditorSceneDocument) -> Bool {
        var normalized = self
        normalized.lastSavedContent = other.lastSavedContent
        normalized.isDirty = other.isDirty
        normalized.statusMessage = other.statusMessage
        return normalized == other
    }
}
