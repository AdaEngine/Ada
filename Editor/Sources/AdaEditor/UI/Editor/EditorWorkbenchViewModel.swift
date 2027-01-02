@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

@Observable
@MainActor
final class EditorWorkbenchViewModel {
    @ObservationIgnored var achievements: EditorAchievementCenter?
    @ObservationIgnored var achievementResourceRoot: URL?
    @ObservationIgnored var achievementAdaScriptProject = false
    @ObservationIgnored var achievementScriptEdits: Set<String> = []
    @ObservationIgnored var achievementRedos: Set<String> = []
    var aiPrompt: String
    var hoveredChip: String?
    var activeEditorTab: String
    var activeOutputTab: String
    @ObservationIgnored private var documentStorage: [EditorWorkbenchDocument]
    @ObservationIgnored var documentSaveStates: [String: EditorDocumentSaveState] = [:]
    // Observed like a stored property. A save that changes only the saved state bypasses it
    // (`storeSavedState(of:at:)`) and notifies `EditorDocumentSaveState` observers instead.
    var openDocuments: [EditorWorkbenchDocument] {
        get {
            access(keyPath: \.openDocuments)
            return documentStorage
        }
        set {
            withMutation(keyPath: \.openDocuments) { documentStorage = newValue }
            openDocumentsDidChange()
        }
        _modify {
            access(keyPath: \.openDocuments)
            _$observationRegistrar.willSet(self, keyPath: \.openDocuments)
            defer {
                _$observationRegistrar.didSet(self, keyPath: \.openDocuments)
                openDocumentsDidChange()
            }
            yield &documentStorage
        }
    }
    @ObservationIgnored var textSelections: [String: EditorTextSelection] = [:]
    var tileMapResourceRevision = 0
    var activeDocumentID: String {
        didSet { refreshActiveDocumentSummary() }
    }
    // The file tree observes the active path without subscribing to document text and diagnostics.
    private(set) var activeDocumentRelativePath: String?
    // The scene Inspector observes the document kind without subscribing to selection, dirty state and content.
    private(set) var activeDocumentIsScene = false
    var secondaryDocumentIDs: Set<String> = []
    var primarySelectedDocumentID: String?
    var secondarySelectedDocumentID: String?
    var focusedPane: EditorWorkbenchPane = .primary
    var filesBrowserPanes: Set<EditorWorkbenchPane> = []
    private(set) var assetStoreBrowseState: EditorAssetStoreBrowseState?
    private(set) var isAssetStoreSelected = false
    var retainedSceneDocumentIDs: [EditorWorkbenchPane: String] = [:]
    var codeColorPalette: EditorCodeColorPalette
    var codeFontSize: Double {
        didSet {
            if codeFontSize.isFinite, (8...48).contains(codeFontSize) {
                UserDefaults.standard.set(codeFontSize, forKey: "AdaEditor.editor.fontSize")
            }
        }
    }
    var codeFontFamily: EditorCodeFontFamily
    var codeFontWeight: EditorCodeFontWeight
    var keywordFontWeight: EditorCodeFontWeight
    var isPreviewEnabled: Bool
    var previewStatus: EditorPreviewStatus
    var uiCatalog: UICatalog = .standard
    var uiCatalogError: String?
    var entityPickerRequest: EditorEntityPickerRequest?
    var modifierPickerRequest: EditorModifierPickerRequest?
    @ObservationIgnored var uiExportLoader = EditorUIExportLoader()
    @ObservationIgnored var uiExportTask: Task<Void, Never>?
    @ObservationIgnored var uiSceneModels: [String: EditorUISceneModel] = [:]
    @ObservationIgnored var tileSourceModels: [String: EditorTileSourceEditorModel] = [:]
    @ObservationIgnored var tileMapModels: [String: EditorTileMapEditorModel] = [:]
    @ObservationIgnored var particleEffectModels: [String: EditorParticleEffectEditorModel] = [:]
    @ObservationIgnored var spriteAnimationModels: [String: EditorSpriteAnimationEditorModel] = [:]
    @ObservationIgnored var textureSettingsModels: [String: EditorTextureSettingsModel] = [:]
    @ObservationIgnored var shaderGraphModels: [String: EditorShaderGraphModel] = [:]
    @ObservationIgnored var canvasDocuments: [String: EditorCanvasDocumentModel] = [:]
    @ObservationIgnored var animationService: EditorAnimationAuthoringService?
    @ObservationIgnored var onRevealAnimationInspector: (() -> Void)?
    @ObservationIgnored var animationWorkspaces: [String: EditorAnimationAssetWorkspace] = [:]
    @ObservationIgnored var sceneUndoHistory: [String: [EditorSceneDocument]] = [:]
    @ObservationIgnored var sceneRedoHistory: [String: [EditorSceneDocument]] = [:]
    @ObservationIgnored var scenePreview: EditorScenePreview?
    @ObservationIgnored var sceneDecodeTasks: [String: Task<Void, Never>] = [:]
    var selectedPreviewID: String?
    let previewCanvas = EditorPreviewCanvas()
    var loadedPreview: EditorLoadedPreview? {
        didSet {
            if loadedPreview == nil { previewCanvas.stop() }
        }
    }

    @ObservationIgnored
    var onActiveDocumentChanged: (() -> Void)?
    @ObservationIgnored
    var onActiveDocumentWillChange: (() -> Void)?
    @ObservationIgnored
    var onDocumentEdited: ((String) -> Void)?
    @ObservationIgnored
    var navigationHistory: [String]
    @ObservationIgnored
    var navigationHistoryIndex: Int

    init(
        aiPrompt: String = "",
        hoveredChip: String? = nil,
        activeEditorTab: String = "Main.ascn",
        activeOutputTab: String = "Problems",
        openDocuments: [EditorWorkbenchDocument] = [],
        activeDocumentID: String = "scene:Assets/Scenes/Main.ascn",
        codeColorPalette: EditorCodeColorPalette = .godot,
        codeFontSize: Double = 14,
        codeFontFamily: EditorCodeFontFamily = .firaCode,
        codeFontWeight: EditorCodeFontWeight = .medium,
        keywordFontWeight: EditorCodeFontWeight = .bold,
        isPreviewEnabled: Bool = true,
        previewStatus: EditorPreviewStatus = .hidden,
        selectedPreviewID: String? = nil,
        loadedPreview: EditorLoadedPreview? = nil
    ) {
        self.aiPrompt = aiPrompt
        self.hoveredChip = hoveredChip
        self.activeEditorTab = activeEditorTab
        self.activeOutputTab = activeOutputTab
        self.documentStorage = openDocuments
        self.activeDocumentID = activeDocumentID
        self.activeDocumentRelativePath = openDocuments.first { $0.id == activeDocumentID }?.relativePath
        self.activeDocumentIsScene = Self.isScene(openDocuments.first { $0.id == activeDocumentID })
        self.codeColorPalette = codeColorPalette
        self.codeFontSize = codeFontSize
        self.codeFontFamily = codeFontFamily
        self.codeFontWeight = codeFontWeight
        self.keywordFontWeight = keywordFontWeight
        self.isPreviewEnabled = isPreviewEnabled
        self.previewStatus = previewStatus
        self.selectedPreviewID = selectedPreviewID
        self.loadedPreview = loadedPreview
        if openDocuments.contains(where: { $0.id == activeDocumentID }) {
            self.navigationHistory = [activeDocumentID]
            self.navigationHistoryIndex = 0
        } else {
            self.navigationHistory = []
            self.navigationHistoryIndex = -1
        }
        EditorUpdateCenter.shared.register(self)
        EditorCloudPreferences.shared.register(self)
        for case let .scene(document) in openDocuments where document.isLoading {
            prepareSceneDocument(id: document.id)
        }
        rememberScenePresentation(in: .primary)
    }

    var aiPromptBinding: Binding<String> {
        Binding(get: { self.aiPrompt }, set: { self.aiPrompt = $0 })
    }

    func setActiveDocumentChangedHandler(_ handler: @escaping () -> Void) {
        onActiveDocumentChanged = handler
    }

    func setActiveDocumentWillChangeHandler(_ handler: @escaping () -> Void) {
        onActiveDocumentWillChange = handler
    }

    @ObservationIgnored var onSourceDocumentSaved: ((String) -> Void)?

    func setDocumentEditedHandler(_ handler: @escaping (String) -> Void) {
        onDocumentEdited = handler
    }

    private func openDocumentsDidChange() {
        if previewCanvas.placement == .detached, let id = loadedPreview?.documentID, storedDocument(id: id) == nil {
            loadedPreview = nil
        }
        refreshActiveDocumentSummary()
        synchronizeSaveStates()
    }

    func storedDocumentIndex(id documentID: String) -> Int? {
        documentStorage.firstIndex { $0.id == documentID }
    }

    /// Reads an open document without observing `openDocuments`.
    func storedDocument(id documentID: String) -> EditorWorkbenchDocument? {
        documentStorage.first { $0.id == documentID }
    }

    func storedDocument(at index: Int) -> EditorWorkbenchDocument {
        documentStorage[index]
    }

    /// Stores a document whose save changed only its saved state, without invalidating views of `openDocuments`.
    func storeSavedState(of document: EditorWorkbenchDocument, at index: Int) {
        documentStorage[index] = document
        synchronizeSaveStates()
    }

    private func refreshActiveDocumentSummary() {
        let path = openDocuments.first { $0.id == activeDocumentID }?.relativePath
        if activeDocumentRelativePath != path {
            activeDocumentRelativePath = path
        }
        let isScene = Self.isScene(openDocuments.first { $0.id == activeDocumentID })
        if activeDocumentIsScene != isScene {
            activeDocumentIsScene = isScene
        }
    }

    private static func isScene(_ document: EditorWorkbenchDocument?) -> Bool {
        if case .scene? = document {
            return true
        }
        return false
    }

    var activeDocument: EditorWorkbenchDocument? {
        openDocuments.first { $0.id == activeDocumentID }.map(applyingTextSelection)
    }

    var activeSceneDocument: EditorSceneDocument? {
        guard case let .scene(document)? = activeDocument else {
            return nil
        }

        return document
    }

    func open(_ document: EditorWorkbenchDocument) {
        endScenePreview()
        if let index = openDocuments.firstIndex(where: { $0.id == document.id }) {
            if case let .asset(asset) = openDocuments[index], asset.kind == .canvas {
                selectDocument(id: document.id)
                return
            }
            if case let .asset(asset) = document, asset.kind == .animationLibrary,
                let model = try? animationService?.open(asset.relativePath), model.isDirty {
                selectDocument(id: document.id)
                return
            }
            if case let .asset(asset) = document, asset.kind == .animationModifiers,
                let draft = try? animationService?.openModifiers(asset.relativePath), draft.isDirty {
                selectDocument(id: document.id); return
            }
            if case let .asset(asset) = document, asset.kind == .animationRig,
                let draft = try? animationService?.openRig(asset.relativePath), draft.isDirty {
                selectDocument(id: document.id); return
            }
            if let graph = shaderGraphModels[document.id] {
                if graph.isDirty {
                    selectDocument(id: document.id)
                    return
                }
                graph.reload()
            }
            if case let .scene(current) = openDocuments[index], let owner = current.previewOwner,
               case var .scene(incoming) = document {
                incoming.previewOwner = owner
                openDocuments[index] = .scene(incoming)
            } else {
                openDocuments[index] = document
            }
        } else {
            openDocuments.append(document)
            if isSplit, focusedPane == .secondary {
                secondaryDocumentIDs.insert(document.id)
            }
        }

        textSelections.removeValue(forKey: document.id)
        selectDocument(id: document.id)
        prepareSceneDocument(id: document.id)
    }

    func moveDocument(id: String, toIndex destinationIndex: Int) {
        guard
            let sourceIndex = openDocuments.firstIndex(where: { $0.id == id }),
            openDocuments.indices.contains(destinationIndex),
            sourceIndex != destinationIndex
        else {
            return
        }

        let document = openDocuments.remove(at: sourceIndex)
        openDocuments.insert(document, at: destinationIndex)
    }

    func selectDocument(id: String) {
        selectDocument(id: id, recordsNavigation: true)
    }

    func openAssetStore() {
        focusPane(.primary)
        filesBrowserPanes.remove(.primary)
        if assetStoreBrowseState == nil {
            assetStoreBrowseState = EditorAssetStoreBrowseState()
        }
        isAssetStoreSelected = true
    }

    func deselectAssetStore() {
        isAssetStoreSelected = false
    }

    func closeAssetStore() {
        guard assetStoreBrowseState != nil else {
            return
        }
        let restoresPrimaryDocument = isAssetStoreSelected && focusedPane == .primary
        assetStoreBrowseState = nil
        deselectAssetStore()
        if restoresPrimaryDocument {
            focusPane(.primary)
        }
    }

    func closeFocusedEditorTab() {
        if isAssetStoreSelected && focusedPane == .primary {
            closeAssetStore()
        } else {
            closeDocument(id: activeDocumentID)
        }
    }

    @discardableResult
    func navigateBack() -> Bool {
        navigateHistory(step: -1)
    }

    @discardableResult
    func navigateForward() -> Bool {
        navigateHistory(step: 1)
    }

    func selectDocument(id: String, recordsNavigation: Bool) {
        guard let document = openDocuments.first(where: { $0.id == id }) else {
            return
        }

        rememberScenePresentation(in: .primary)
        rememberScenePresentation(in: .secondary)

        if activeDocumentID != document.id {
            onActiveDocumentWillChange?()
            if recordsNavigation {
                recordNavigation(to: document.id)
            }
            activeDocumentID = document.id
        }

        activeEditorTab = document.title
        let selectedPane = pane(for: document.id)
        focusedPane = selectedPane
        if selectedPane == .primary {
            deselectAssetStore()
            primarySelectedDocumentID = document.id
        } else {
            secondarySelectedDocumentID = document.id
        }
        rememberScenePresentation(in: selectedPane)
        onActiveDocumentChanged?()
    }

    func recordNavigation(to documentID: String) {
        if navigationHistory.indices.contains(navigationHistoryIndex), navigationHistory[navigationHistoryIndex] == documentID {
            return
        }

        let firstForwardIndex = navigationHistoryIndex + 1
        if navigationHistory.indices.contains(firstForwardIndex) {
            navigationHistory.removeSubrange(firstForwardIndex...)
        }
        navigationHistory.append(documentID)
        navigationHistoryIndex = navigationHistory.count - 1
    }

    func navigateHistory(step: Int) -> Bool {
        var candidateIndex = navigationHistoryIndex + step
        while navigationHistory.indices.contains(candidateIndex) {
            let documentID = navigationHistory[candidateIndex]
            if documentID != activeDocumentID, openDocuments.contains(where: { $0.id == documentID }) {
                navigationHistoryIndex = candidateIndex
                selectDocument(id: documentID, recordsNavigation: false)
                return true
            }
            candidateIndex += step
        }
        return false
    }

    func closeDocument(id documentID: String) {
        endScenePreview()
        if let workspace = animationWorkspaces[documentID], workspace.timeline.hasUnkeyedPose || workspace.rigUnkeyed != nil {
            let message = L10n.tr("Insert or discard the unkeyed pose first.")
            workspace.timeline.error = message
            if workspace.rigUnkeyed != nil { workspace.error = message }
            return
        }
        guard let closingIndex = openDocuments.firstIndex(where: { $0.id == documentID }) else {
            return
        }

        let closingDocument = openDocuments[closingIndex]
        if case var .asset(asset) = closingDocument, (asset.kind == .animationLibrary || asset.kind == .animationModifiers || asset.kind == .animationRig), asset.isDirty {
            asset.errorMessage = L10n.tr("Save the animation draft explicitly or discard it before closing.")
            openDocuments[closingIndex] = .asset(asset)
            return
        }
        if case let .git(document) = closingDocument {
            document.close()
        }
        if closingDocument.isDirty, !saveDocument(closingDocument) {
            return
        }
        sceneDecodeTasks.removeValue(forKey: documentID)?.cancel()

        let wasActiveDocument = activeDocumentID == documentID
        let closingPane = pane(for: documentID)
        if wasActiveDocument {
            onActiveDocumentWillChange?()
        }
        openDocuments.remove(at: closingIndex)
        textSelections.removeValue(forKey: documentID)
        uiSceneModels.removeValue(forKey: documentID)
        tileSourceModels.removeValue(forKey: documentID)
        tileMapModels.removeValue(forKey: documentID)
        particleEffectModels.removeValue(forKey: documentID)?.cancelPreview()
        spriteAnimationModels.removeValue(forKey: documentID)?.cancelPreview()
        textureSettingsModels.removeValue(forKey: documentID)
        shaderGraphModels.removeValue(forKey: documentID)
        canvasDocuments.removeValue(forKey: documentID)?.cancelGenerations()
        animationWorkspaces.removeValue(forKey: documentID)?.cancel()
        if case let .asset(asset) = closingDocument, asset.kind == .animationLibrary { try? animationService?.close(asset.relativePath) }
        releaseUnreferencedModifierDocuments()
        sceneUndoHistory.removeValue(forKey: documentID)
        sceneRedoHistory.removeValue(forKey: documentID)
        reconcilePanes()

        guard wasActiveDocument else {
            return
        }

        guard !openDocuments.isEmpty else {
            activeDocumentID = ""
            activeEditorTab = ""
            onActiveDocumentChanged?()
            return
        }

        let storeWasSelected = isAssetStoreSelected
        let nextDocument = (isSplit ? selectedDocument(in: closingPane) : nil) ?? openDocuments[min(closingIndex, openDocuments.count - 1)]
        selectDocument(id: nextDocument.id, recordsNavigation: false)
        if storeWasSelected, assetStoreBrowseState != nil {
            isAssetStoreSelected = true
        }
    }

    func discardDocuments(atOrBelow relativePath: String) {
        animationService?.discardDocuments(atOrBelow: relativePath)
        let discardedIDs = openDocuments.compactMap { document -> String? in
            document.relativePath == relativePath || document.relativePath.hasPrefix("\(relativePath)/") ? document.id : nil
        }
        guard !discardedIDs.isEmpty else {
            return
        }

        let discardedIDSet = Set(discardedIDs)
        let wasActiveDocumentDiscarded = discardedIDSet.contains(activeDocumentID)
        openDocuments.removeAll { discardedIDSet.contains($0.id) }
        textSelections = textSelections.filter { !discardedIDSet.contains($0.key) }
        uiSceneModels = uiSceneModels.filter { !discardedIDSet.contains($0.key) }
        tileSourceModels = tileSourceModels.filter { !discardedIDSet.contains($0.key) }
        tileMapModels = tileMapModels.filter { !discardedIDSet.contains($0.key) }
        for id in discardedIDSet {
            animationWorkspaces.removeValue(forKey: id)?.cancel()
            particleEffectModels.removeValue(forKey: id)?.cancelPreview()
            spriteAnimationModels.removeValue(forKey: id)?.cancelPreview()
            canvasDocuments.removeValue(forKey: id)?.cancelGenerations()
        }
        textureSettingsModels = textureSettingsModels.filter { !discardedIDSet.contains($0.key) }
        shaderGraphModels = shaderGraphModels.filter { !discardedIDSet.contains($0.key) }
        sceneUndoHistory = sceneUndoHistory.filter { !discardedIDSet.contains($0.key) }
        sceneRedoHistory = sceneRedoHistory.filter { !discardedIDSet.contains($0.key) }
        navigationHistory.removeAll { discardedIDSet.contains($0) }
        navigationHistoryIndex = min(navigationHistoryIndex, navigationHistory.count - 1)
        reconcilePanes()

        guard wasActiveDocumentDiscarded else {
            return
        }
        guard let nextDocument = openDocuments.first else {
            activeDocumentID = ""
            activeEditorTab = ""
            onActiveDocumentChanged?()
            return
        }
        selectDocument(id: nextDocument.id, recordsNavigation: false)
    }

    func closeOtherDocuments(keeping documentID: String) {
        closeDocuments(withIDs: documents(in: pane(for: documentID)).filter { $0.id != documentID }.map(\.id))
    }

    func closeDocumentsToLeft(of documentID: String) {
        let documents = documents(in: pane(for: documentID))
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else {
            return
        }
        closeDocuments(withIDs: documents[..<index].map(\.id))
    }

    func closeDocumentsToRight(of documentID: String) {
        let documents = documents(in: pane(for: documentID))
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else {
            return
        }
        closeDocuments(withIDs: documents[documents.index(after: index)...].map(\.id))
    }

    func closeCleanDocuments() {
        closeDocuments(withIDs: openDocuments.lazy.filter { !$0.isDirty }.map(\.id))
    }

    func closeAllDocuments() {
        closeDocuments(withIDs: openDocuments.map(\.id))
    }

    func closeDocuments<S: Sequence>(withIDs documentIDs: S) where S.Element == String {
        for documentID in documentIDs {
            closeDocument(id: documentID)
        }
    }

    func increaseCodeFontSize() {
        codeFontSize = min(codeFontSize + 1, 28)
    }

    func decreaseCodeFontSize() {
        codeFontSize = max(codeFontSize - 1, 8)
    }

    func resetCodeFontSize() {
        codeFontSize = 14
    }
}
