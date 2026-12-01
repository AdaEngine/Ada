@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

extension EditorWorkbenchViewModel {
    func prepareSceneDocument(id: String) {
        sceneDecodeTasks.removeValue(forKey: id)?.cancel()
        guard let document = sceneDocument(id: id), document.isLoading else {
            return
        }
        let content = document.content
        sceneDecodeTasks[id] = Task { @MainActor [weak self] in
            let result: Result<EditorSceneModel, Error>
            do { result = .success(try await Self.decodeSceneDocument(content)) } catch is CancellationError { return } catch { result = .failure(error) }
            guard !Task.isCancelled, let self, let index = self.openDocuments.firstIndex(where: { $0.id == id }),
                  case var .scene(current) = self.openDocuments[index], current.isLoading, current.content == content else { return }
            current.isLoading = false
            switch result {
            case let .success(model):
                current.sceneModel = model
                current.loadSummary = .init(entityCount: model.entities.count, warnings: [])
                current.errorMessage = nil
            case let .failure(error):
                current.errorMessage = error.localizedDescription
                current.loadSummary = .init(entityCount: 0, warnings: [error.localizedDescription])
            }
            self.sceneDecodeTasks[id] = nil
            // Preparation changes no authored data and must not enter Undo/history.
            self.openDocuments[index] = .scene(current)
            self.notifyActiveDocumentChangedIfNeeded(documentID: id)
        }
    }

    @concurrent
    nonisolated private static func decodeSceneDocument(_ content: String) async throws -> EditorSceneModel {
        try Task.checkCancellation()
        let stall = PerformanceStallProbe.begin()
        let model = try EditorSceneModel.decode(from: content)
        PerformanceStallProbe.end("Studio.SceneDecode", since: stall, bytes: content.utf8.count, count: model.entities.count)
        try Task.checkCancellation()
        return model
    }

    func sceneLines(for document: EditorSceneDocument) -> [String] {
        let lines = document.content.components(separatedBy: .newlines)
        return lines.isEmpty ? [""] : lines
    }

    func sceneLineBinding(documentID: String, lineIndex: Int) -> Binding<String> {
        Binding(
            get: {
                guard
                    let document = self.sceneDocument(id: documentID),
                    self.sceneLines(for: document).indices.contains(lineIndex)
                else {
                    return ""
                }

                return self.sceneLines(for: document)[lineIndex]
            },
            set: { newValue in
                self.updateSceneLine(documentID: documentID, lineIndex: lineIndex, value: newValue)
            }
        )
    }

    func textDocumentBinding(documentID: String) -> Binding<String> {
        Binding(
            get: {
                self.textDocument(id: documentID)?.content ?? ""
            },
            set: { newValue in
                guard self.textDocument(id: documentID)?.isReadOnly == false else {
                    return
                }
                self.updateTextDocument(id: documentID) { document in
                    document.content = newValue
                    document.activeSnippetPlaceholder = nil
                    document.focusedRange = nil
                    document.errorMessage = nil
                    document.isDirty = true
                    document.statusMessage = "Edited"
                }
                // A second document write per keystroke re-notifies every workbench observer; skip it
                // unless find-in-file needs its match selection refreshed.
                if self.textDocument(id: documentID)?.fileSearch.isPresented == true {
                    self.refreshFileSearchSelection(documentID: documentID)
                }
            }
        )
    }

    @discardableResult
    func saveActiveDocument() -> Bool {
        guard let activeDocument else {
            return false
        }

        return saveDocument(activeDocument)
    }

    @discardableResult
    func saveAllDocuments(includeAnimationDrafts: Bool = false) -> Bool {
        var didSaveAll = true
        for document in openDocuments where document.isDirty {
            if case let .asset(asset) = document, (asset.kind == .animationLibrary || asset.kind == .animationModifiers || asset.kind == .animationRig), !includeAnimationDrafts {
                didSaveAll = false
                continue
            }
            if !saveDocument(document) {
                didSaveAll = false
            }
        }
        return didSaveAll
    }

    @discardableResult
    func saveActiveDocumentIfNeeded() -> Bool {
        guard let activeDocument, activeDocument.isDirty else {
            return false
        }
        if case let .asset(asset) = activeDocument, (asset.kind == .animationLibrary || asset.kind == .animationModifiers || asset.kind == .animationRig) {
            return false
        }

        return saveDocument(activeDocument)
    }

    var activeDocumentSaveFailureDescription: String? {
        switch activeDocument {
        case let .scene(document):
            document.statusMessage ?? document.errorMessage
        case let .text(document),
            let .ui(document):
            document.statusMessage ?? document.errorMessage
        case .git:
            nil
        case let .asset(document):
            document.errorMessage ?? ((document.kind == .animationLibrary || document.kind == .animationModifiers || document.kind == .animationRig) && document.isDirty
                ? L10n.tr("Save the animation draft explicitly before continuing.") : nil)
        case nil:
            nil
        }
    }

    @discardableResult
    func saveDocument(_ document: EditorWorkbenchDocument) -> Bool {
        switch document {
        case let .scene(document):
            return saveSceneDocument(id: document.id)
        case let .ui(document):
            for sceneID in uiSceneModels[document.id]?.bindingSceneDocumentIDs ?? [] {
                if let scene = sceneDocument(id: sceneID), scene.isDirty, !saveSceneDocument(id: sceneID) {
                    updateTextDocument(id: document.id) { $0.statusMessage = "Unable to save the scene containing this UI's script bindings." }
                    return false
                }
            }
            return saveTextDocument(id: document.id)
        case let .text(document):
            return saveTextDocument(id: document.id)
        case let .asset(document):
            if document.kind == .animationLibrary {
                return (try? animationService?.open(document.relativePath))?.save() ?? false
            }
            if document.kind == .animationRig {
                guard !animationWorkspaces.values.contains(where: { $0.rigDocument?.relativePath == document.relativePath && $0.rigWireDraft != nil }),
                      let draft = try? animationService?.openRig(document.relativePath) else { return false }
                do { try draft.save(expectedRevision: draft.revision); return true } catch { return false }
            }
            if document.kind == .animationModifiers {
                do {
                    let draft = try animationService?.openModifiers(document.relativePath)
                    try draft?.save(expectedRevision: draft?.revision ?? "")
                    return draft != nil
                } catch {
                    return false
                }
            }
            return document.kind == .shaderGraph && shaderGraphModel(for: document).save()
        case .git:
            return false
        }
    }

    func appendSceneLine(documentID: String) {
        updateSceneDocument(id: documentID) { document in
            guard !document.isLoading else {
                return
            }
            guard !document.isReadOnly else {
                document.statusMessage = "Edit blocked: file is read-only"
                return
            }
            document.content += document.content.hasSuffix("\n") ? "" : "\n"
            document.content += "  "
            document.isDirty = true
            document.statusMessage = "Edited"
            document.loadSummary = EditorSceneFileLoader.summary(from: document.content)
            document.sceneModel = EditorSceneFileLoader.model(from: document.content)
        }
    }

    @discardableResult
    func saveSceneDocument(id documentID: String) -> Bool {
        if let document = sceneDocument(id: documentID), document.isLoading {
            return !document.isDirty
        }
        let previousContent = sceneDocument(id: documentID)?.lastSavedContent
        var didSave = false
        updateSceneDocument(id: documentID) { document in
            guard !document.isReadOnly else {
                document.statusMessage = "Save blocked: file is read-only"
                document.errorMessage = document.errorMessage ?? "Symbolic-link scene files are read-only in the editor."
                return
            }
            guard let absolutePath = document.absolutePath else {
                document.statusMessage = "Sample scene cannot be saved"
                return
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
                        return
                    }
                }

                try document.content.write(to: URL(fileURLWithPath: absolutePath), atomically: true, encoding: .utf8)
                document.sceneModel = sceneModel
                document.loadSummary = .init(entityCount: sceneModel.entities.count, warnings: [])
                document.lastSavedContent = document.content
                document.isDirty = false
                document.errorMessage = nil
                document.statusMessage = "Saved"
                didSave = true
            } catch {
                document.statusMessage = "Save blocked"
                document.errorMessage = error.localizedDescription
            }
        }
        if didSave, let saved = sceneDocument(id: documentID) {
            recordAchievementSave(scene: saved, previousContent: previousContent)
        }
        return didSave
    }

    @discardableResult
    func saveTextDocument(id documentID: String) -> Bool {
        let previousContent = textDocument(id: documentID)?.lastSavedContent
        var didSave = false
        updateTextDocument(id: documentID) { document in
            guard !document.isReadOnly else {
                document.statusMessage = "Save blocked: file is read-only"
                document.errorMessage = document.errorMessage ?? "The file could not be decoded as UTF-8 and will not be overwritten."
                return
            }
            guard let absolutePath = document.absolutePath else {
                document.statusMessage = "Sample file cannot be saved"
                return
            }

            do {
                if let lastSavedContent = document.lastSavedContent {
                    let currentDiskContent = try String(contentsOf: URL(fileURLWithPath: absolutePath, isDirectory: false), encoding: .utf8)
                    guard currentDiskContent == lastSavedContent else {
                        document.statusMessage = "Save blocked: file changed on disk"
                        document.errorMessage = "Reload the file before overwriting external changes."
                        return
                    }
                }

                try document.content.write(to: URL(fileURLWithPath: absolutePath, isDirectory: false), atomically: true, encoding: .utf8)
                document.lastSavedContent = document.content
                document.isDirty = false
                document.errorMessage = nil
                document.statusMessage = "Saved"
                didSave = true
            } catch {
                document.statusMessage = "Save failed: \(error.localizedDescription)"
                document.errorMessage = error.localizedDescription
            }
        }
        if didSave, let saved = textDocument(id: documentID) {
            recordAchievementSave(text: saved, previousContent: previousContent)
            if let path = saved.absolutePath, saved.content != previousContent {
                onSourceDocumentSaved?(path)
            }
        }
        return didSave
    }

    func applySceneViewportEdit(_ document: EditorSceneDocument) {
        var document = document
        // Selection can autosave while the viewport still holds the previous document.
        if let previous = document.lastSavedContent, let saved = sceneDocument(id: document.id)?.lastSavedContent,
            previous != saved, EditorSceneModel.onlyEditorStateChanged(from: previous, to: saved) {
            document.lastSavedContent = saved
        }
        replaceSceneDocument(document)
    }

    func replaceSceneDocument(_ document: EditorSceneDocument) {
        guard let index = openDocuments.firstIndex(where: { $0.id == document.id }) else {
            return
        }

        guard case var .scene(previousDocument) = openDocuments[index] else {
            return
        }
        guard !previousDocument.isReadOnly else {
            previousDocument.statusMessage = "Edit blocked: file is read-only"
            previousDocument.errorMessage = previousDocument.errorMessage ?? "Symbolic-link scene files are read-only in the editor."
            openDocuments[index] = .scene(previousDocument)
            notifyActiveDocumentChangedIfNeeded(documentID: document.id)
            return
        }

        recordSceneEdit(from: previousDocument, to: document)
        if document.statusMessage == "AdaScript field edited", document.content != previousDocument.content {
            achievementScriptEdits.insert(document.id)
        }
        openDocuments[index] = .scene(document)
        prepareSceneDocument(id: document.id)
        notifyActiveDocumentChangedIfNeeded(documentID: document.id)
        if document.isDirty,
            document.content != previousDocument.content || document.sceneModel != previousDocument.sceneModel || !previousDocument.isDirty {
            onDocumentEdited?(document.id)
        }
    }

    func addEntity(to documentID: String) {
        updateSceneModelDocument(id: documentID, status: "Entity added") { model in
            _ = model.addEntity()
        }
    }

    func selectSceneEntity(documentID: String, entityID: String?) {
        updateSceneEditorState(id: documentID, status: "Selected") { model in
            model.selectEntity(entityID)
        }
    }

    func toggleSceneEntityExpanded(documentID: String, entityID: String) {
        updateSceneEditorState(id: documentID, status: "Hierarchy updated") { model in
            model.toggleEntityExpanded(entityID)
        }
    }

    private func updateSceneEditorState(id: String, status: String, update: (inout EditorSceneModel) -> Void) {
        updateSceneDocument(id: id) { document in
            guard !document.isLoading, !document.isReadOnly,
                var model = document.sceneModel ?? EditorSceneFileLoader.model(from: document.content) else { return }
            let previous = model.editor
            update(&model)
            guard previous != model.editor else {
                return
            }
            do {
                document.content = try model.encodedYAML(updatingEditorStateIn: document.content)
                document.sceneModel = model
                document.isDirty = true
                document.statusMessage = status
                document.errorMessage = nil
            } catch {
                document.statusMessage = "Scene encode failed"
                document.errorMessage = error.localizedDescription
            }
        }
    }

    func addSceneEntity(documentID: String, parentID: String?) {
        updateSceneModelDocument(id: documentID, status: "Entity added") { model in
            _ = model.addEntity(name: "Entity", parentID: parentID)
        }
    }

    func addSceneGroup(documentID: String, parentID: String?) {
        updateSceneModelDocument(id: documentID, status: L10n.text("Group added")) { model in
            _ = model.addEntity(name: L10n.text("Group"), parentID: parentID)
        }
    }

    func presentEntityPicker(documentID: String, parentID: String?) {
        guard sceneDocument(id: documentID)?.isReadOnly == false else {
            return
        }
        entityPickerRequest = EditorEntityPickerRequest(documentID: documentID, parentID: parentID)
    }

    func addSceneEntity(
        documentID: String,
        parentID: String?,
        template: EditorSceneEntityTemplate
    ) {
        if template == .character3D || template == .humanoidRig {
            entityPickerRequest = nil
            Task { await addStarterHumanoid(documentID: documentID, parentID: parentID, template: template) }
            return
        }
        updateSceneModelDocument(id: documentID, status: "\(template.title) added") { model in
            let entity = model.addEntity(template: template, parentID: parentID)
            if template == .csgGroup {
                _ = model.renameEntity(entity.id, to: L10n.text("CSG Group"))
                if let box = model.csgBoxes(in: entity.id).first {
                    _ = model.renameEntity(box.id, to: L10n.text("CSG Box"))
                }
            }
        }
        entityPickerRequest = nil
    }

    func addStarterHumanoid(documentID: String, parentID: String?, template: EditorSceneEntityTemplate) async {
        guard let scene = sceneDocument(id: documentID), !scene.isReadOnly, !scene.isLoading else {
            return
        }
        do {
            let placement = try await placeStarterHumanoid(documentID: documentID, parentID: parentID, template: template)
            if let path = placement.humanoid.rigPath, let rig = try animationService?.openRig(path) {
                selectDocument(id: "asset:\(rig.relativePath)")
            }
        } catch {
            updateSceneDocument(id: documentID) { scene in
                scene.statusMessage = L10n.tr("Unable to add starter humanoid")
                scene.errorMessage = error.localizedDescription
            }
        }
    }

    func placeStarterHumanoid(
        documentID: String,
        parentID: String?,
        template: EditorSceneEntityTemplate,
        checkScene: ((EditorSceneDocument) throws -> Void)? = nil
    ) async throws -> (entityID: String, humanoid: EditorStarterHumanoid, document: EditorSceneDocument) {
        guard let service = animationService else { throw CocoaError(.fileNoSuchFile) }

        func validateDestination() throws {
            guard animationService === service, let scene = sceneDocument(id: documentID), !scene.isReadOnly, !scene.isLoading,
                  let model = scene.sceneModel, parentID.map({ id in model.entities.contains { $0.id == id } }) ?? true else {
                throw AnimationAuthoringError(.conflict, itemID: documentID, message: L10n.tr("The chosen scene location is no longer available."))
            }
            try checkScene?(scene)
        }

        try validateDestination()
        let humanoid = try await service.prepareStarterHumanoid(rigged: template == .humanoidRig, validateDestination: validateDestination)
        try validateDestination()
        var entityID: String?
        updateSceneModelDocument(id: documentID, status: L10n.tr("Starter humanoid added")) { model in
            let entity = model.addEntity(template: template, parentID: parentID)
            guard let index = model.entities.firstIndex(where: { $0.id == entity.id }) else {
                return
            }
            model.entities[index].components[EditorBuiltInComponentType.model3DSource] = humanoid.payload
            _ = model.renameEntity(entity.id, to: L10n.tr(template.title))
            entityID = entity.id
        }
        guard let entityID, let scene = sceneDocument(id: documentID),
              scene.sceneModel?.entities.contains(where: { $0.id == entityID }) == true else {
            let message = sceneDocument(id: documentID)?.errorMessage ?? L10n.tr("Unable to add starter humanoid")
            throw AnimationAuthoringError(.conflict, itemID: documentID, message: message)
        }
        return (entityID, humanoid, scene)
    }

    func renameSceneEntity(documentID: String, entityID: String, name: String) {
        updateSceneModelDocument(id: documentID, status: "Entity renamed") { model in
            _ = model.renameEntity(entityID, to: name)
        }
    }

    func setSceneEntityEnabled(documentID: String, entityID: String, isEnabled: Bool) {
        updateSceneModelDocument(id: documentID, status: isEnabled ? "Entity shown" : "Entity hidden") { model in
            _ = model.setEntityEnabled(entityID, isEnabled: isEnabled)
        }
    }

    func deleteSceneEntity(documentID: String, entityID: String) {
        updateSceneModelDocument(id: documentID, status: "Entity deleted") { model in
            _ = model.deleteEntity(entityID)
        }
    }

    func duplicateSceneEntity(documentID: String, entityID: String) {
        updateSceneModelDocument(id: documentID, status: "Entity duplicated") { model in
            _ = model.duplicateEntity(entityID)
        }
    }

    @discardableResult
    func copySceneEntity(documentID: String, entityID: String) -> Bool {
        guard
            let model = sceneDocument(id: documentID)?.sceneModel,
            let payload = model.clipboardPayload(for: entityID)
        else {
            return false
        }
        UIClipboard.setString(payload)
        return true
    }

    @discardableResult
    func pasteSceneEntity(documentID: String, parentID: String?) -> Bool {
        guard
            let payload = UIClipboard.getString(),
            EditorSceneModel.canPasteEntityPayload(payload)
        else {
            return false
        }
        var didPaste = false
        updateSceneModelDocument(id: documentID, status: "Entity pasted") { model in
            didPaste = model.pasteEntity(from: payload, parentID: parentID) != nil
        }
        return didPaste
    }

    func reparentSceneEntity(documentID: String, entityID: String, parentID: String) {
        updateSceneModelDocument(id: documentID, status: "Entity reparented") { model in
            _ = model.reparentEntity(entityID, to: parentID)
        }
    }

    func addComponent(typeName: String, toSelectedEntityIn documentID: String) {
        updateSceneModelDocument(id: documentID, status: "Component added") { model in
            guard let selectedEntityID = model.editor?.selectedEntity else {
                return
            }
            model.addComponent(typeName: typeName, to: selectedEntityID)
        }
    }

    func removeComponent(typeName: String, fromSelectedEntityIn documentID: String) {
        updateSceneModelDocument(id: documentID, status: "Component removed") { model in
            guard let selectedEntityID = model.editor?.selectedEntity else {
                return
            }
            model.removeComponent(typeName: typeName, from: selectedEntityID)
        }
    }

    func updateComponentField(
        typeName: String,
        field: EditorComponentField,
        value: String,
        inSelectedEntityOf documentID: String
    ) {
        updateSceneModelDocument(id: documentID, status: "Edited") { model in
            guard let selectedEntityID = model.editor?.selectedEntity else {
                return
            }
            model.updateField(typeName: typeName, field: field, value: value, in: selectedEntityID)
        }
    }

    func sceneDocument(id documentID: String) -> EditorSceneDocument? {
        guard case let .scene(document)? = openDocuments.first(where: { $0.id == documentID }) else {
            return nil
        }

        return document
    }

    func textDocument(id documentID: String) -> EditorTextDocument? {
        switch openDocuments.first(where: { $0.id == documentID }).map(applyingTextSelection) {
        case let .text(document),
            let .ui(document):
            return document
        default: return nil
        }
    }

    func updateSceneLine(documentID: String, lineIndex: Int, value: String) {
        updateSceneDocument(id: documentID) { document in
            guard !document.isLoading else {
                return
            }
            guard !document.isReadOnly else {
                document.statusMessage = "Edit blocked: file is read-only"
                return
            }
            var lines = document.content.components(separatedBy: .newlines)
            guard lines.indices.contains(lineIndex) else {
                return
            }

            lines[lineIndex] = value
            document.content = lines.joined(separator: "\n")
            document.isDirty = true
            document.statusMessage = "Edited"
            document.errorMessage = nil
            document.loadSummary = EditorSceneFileLoader.summary(from: document.content)
            document.sceneModel = EditorSceneFileLoader.model(from: document.content)
        }
    }

    func updateSceneModelDocument(id documentID: String, status: String, update: (inout EditorSceneModel) -> Void) {
        updateSceneDocument(id: documentID) { document in
            guard !document.isLoading else {
                return
            }
            guard !document.isReadOnly else {
                document.statusMessage = "Edit blocked: file is read-only"
                return
            }
            guard let previous = document.sceneModel ?? EditorSceneFileLoader.model(from: document.content) else {
                document.statusMessage = "Scene model unavailable"
                return
            }

            var model = previous
            update(&model)

            do {
                document.content = try model.encodedYAML(updatingEntitiesFrom: previous, in: document.content)
                document.sceneModel = model
                document.loadSummary = EditorSceneLoadSummary(entityCount: model.entities.count, warnings: [])
                document.isDirty = true
                document.statusMessage = status
                document.errorMessage = nil
            } catch {
                document.statusMessage = "Scene encode failed"
                document.errorMessage = error.localizedDescription
            }
        }
    }

    func updateSceneDocument(id documentID: String, update: (inout EditorSceneDocument) -> Void) {
        guard let index = openDocuments.firstIndex(where: { $0.id == documentID }) else {
            return
        }

        guard case var .scene(document) = openDocuments[index] else {
            return
        }

        let previousDocument = document
        let previousContent = document.content
        let wasDirty = document.isDirty
        update(&document)
        recordSceneEdit(from: previousDocument, to: document)
        openDocuments[index] = .scene(document)
        notifyActiveDocumentChangedIfNeeded(documentID: documentID)
        if document.isDirty, document.content != previousContent || !wasDirty {
            onDocumentEdited?(documentID)
        }
    }

    func updateTextDocument(id documentID: String, update: (inout EditorTextDocument) -> Void) {
        guard let index = openDocuments.firstIndex(where: { $0.id == documentID }) else {
            return
        }

        guard var document = textDocument(id: documentID) else {
            return
        }
        let isUI: Bool
        if case .ui = openDocuments[index] {
            isUI = true
        } else {
            isUI = false
        }

        let previous = document
        update(&document)
        if document.content != previous.content {
            document.semanticTokens = []
        }
        guard document != previous else {
            return
        }
        textSelections[documentID] = EditorTextSelection(range: document.selectionRange, text: document.selectedText)
        openDocuments[index] = isUI ? .ui(document) : .text(document)
        notifyActiveDocumentChangedIfNeeded(documentID: documentID)
        if document.isDirty, document.content != previous.content || !previous.isDirty {
            onDocumentEdited?(documentID)
        }
    }

    /// Only accept token coordinates for the exact text used by the language service.
    func applySemanticTokens(_ tokens: [EditorSemanticToken], documentID: String, source: String) {
        guard textDocument(id: documentID)?.content == source else {
            return
        }
        updateTextDocument(id: documentID) { $0.semanticTokens = tokens }
    }

    func notifyActiveDocumentChangedIfNeeded(documentID: String) {
        guard activeDocumentID == documentID else {
            return
        }

        onActiveDocumentChanged?()
    }
}
