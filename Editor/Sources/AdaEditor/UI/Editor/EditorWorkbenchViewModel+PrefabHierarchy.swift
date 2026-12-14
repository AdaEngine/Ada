import Foundation

extension EditorWorkbenchViewModel {
    func setSceneEntityColor(documentID: String, entityID: String, color: EditorSceneHierarchyColor?) {
        guard let entity = sceneDocument(id: documentID)?.sceneModel?.entities.first(where: { $0.id == entityID }),
              entity.hierarchyColor != color?.rawValue else {
            return
        }
        updateSceneModelDocument(id: documentID, status: L10n.tr("Entity color changed")) { model in
            guard let index = model.entities.firstIndex(where: { $0.id == entityID }) else {
                return
            }
            model.entities[index].hierarchyColor = color?.rawValue
        }
    }

    /// Resolves from the authored instance and opens its source through normal workbench navigation.
    @discardableResult
    func openPrefabScene(
        documentID: String,
        entityID: String,
        projectRootURL: URL?,
        resourceRootURL: URL?,
        canActivate: @MainActor () -> Bool = { true }
    ) async throws -> String? {
        guard !Task.isCancelled, canActivate() else {
            return nil
        }
        guard let owner = sceneDocument(id: documentID),
              let entity = owner.sceneModel?.entities.first(where: { $0.id == entityID }),
              let reference = entity.prefabSceneReference else {
            return nil
        }
        let sourceURL = owner.absolutePath.map { URL(fileURLWithPath: $0) }
        guard let projectRootURL, let resourceRootURL,
              let url = EditorSceneFileLoader.resolveSceneReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL),
              let relativePath = Self.prefabRelativePath(url, inside: projectRootURL),
              Self.prefabRelativePath(url, inside: resourceRootURL) != nil else {
            throw EditorPrefabSceneError(reference: reference)
        }
        if let sourceURL, sourceURL.resolvingSymlinksInPath().standardizedFileURL == url {
            return documentID
        }
        if let existing = focusOpenPrefab(at: url) {
            return existing
        }

        let item = EditorProjectSidebarViewModel.Item(
            id: url.path,
            disclosure: "",
            icon: "",
            title: url.lastPathComponent,
            relativePath: relativePath,
            level: 0,
            isActive: false,
            isFolder: false,
            kind: .scene
        )
        let startingTab = activeDocumentID
        let candidate = await Self.loadPrefab(item)
        guard !Task.isCancelled, canActivate(), activeDocumentID == startingTab,
              let currentOwner = sceneDocument(id: documentID), currentOwner.absolutePath == owner.absolutePath,
              currentOwner.sceneModel?.entities.first(where: { $0.id == entityID })?.prefabSceneReference == reference else {
            return nil
        }
        if let existing = focusOpenPrefab(at: url) {
            return existing
        }
        guard let candidate else {
            throw EditorPrefabSceneError(reference: reference)
        }
        if sceneDocument(id: candidate.id)?.isDirty == true {
            return focusPrefabTab(id: candidate.id)
        }
        filesBrowserPanes.remove(focusedPane)
        open(candidate)
        return candidate.id
    }

    private func focusOpenPrefab(at url: URL) -> String? {
        reusableSceneID(at: url).map { focusPrefabTab(id: $0) }
    }

    /// The VR scene list and the project tree can assign different IDs to the same file.
    func reusableSceneID(at url: URL) -> String? {
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        return openDocuments.first(where: { document in
            guard case let .scene(scene) = document, let path = scene.absolutePath else {
                return false
            }
            let canReuse = scene.isDirty || (!scene.isLoading && scene.errorMessage == nil && scene.sceneModel != nil)
            return canReuse && URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL == target
        })?.id
    }

    private func focusPrefabTab(id: String) -> String {
        filesBrowserPanes.remove(pane(for: id))
        selectDocument(id: id)
        return id
    }

    @concurrent
    private static func loadPrefab(_ item: EditorProjectSidebarViewModel.Item) async -> EditorWorkbenchDocument? {
        guard !Task.isCancelled, case var .scene(scene) = EditorViewModel.document(for: item), scene.errorMessage == nil else {
            return nil
        }
        if scene.isLoading, let model = EditorSceneFileLoader.model(from: scene.content) {
            scene.sceneModel = model
            scene.loadSummary = EditorSceneLoadSummary(entityCount: model.entities.count, warnings: [])
            scene.isLoading = false
        }
        guard scene.sceneModel != nil else {
            return nil
        }
        return .scene(scene)
    }

    private static func prefabRelativePath(_ url: URL, inside root: URL) -> String? {
        let rootComponents = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let pathComponents = url.pathComponents
        guard pathComponents.count > rootComponents.count, pathComponents.starts(with: rootComponents) else {
            return nil
        }
        return pathComponents.dropFirst(rootComponents.count).joined(separator: "/")
    }
}

private struct EditorPrefabSceneError: LocalizedError {
    let errorDescription: String?

    @MainActor
    init(reference: String) {
        errorDescription = L10n.text("Could not open prefab \(reference). Check that its scene file is readable and inside the project assets.")
    }
}
