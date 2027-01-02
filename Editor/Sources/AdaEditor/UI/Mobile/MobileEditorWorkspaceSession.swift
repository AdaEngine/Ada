import Foundation
import Observation

/// Owns the authoring session independently of the visible tab and the player.
@MainActor
@Observable
final class MobileEditorWorkspaceSession {
    private(set) var directory: URL?
    private(set) var workbench: EditorWorkbenchViewModel?
    private(set) var problem: String?
    let inspector = EditorInspectorSidebarViewModel()
    let viewport = EditorSceneViewportModel()
    private(set) var assets: URL?
    var presentedDocumentID: String?
    var showsProperties = false
    var showsGame = false

    @discardableResult
    func openProject(at directory: URL) -> Bool {
        guard saveIfNeeded() else {
            return false
        }
        self.directory = directory
        assets = nil
        workbench = nil
        presentedDocumentID = nil
        inspector.selectEntity(nil)
        showsProperties = false
        showsGame = false
        do {
            let metadata = try ProjectSystem.loadProject(at: directory)
            assets = directory.appendingPathComponent(metadata.paths.assets ?? "Assets", isDirectory: true)
            guard let entry = metadata.runtime.entry.scene, !entry.isEmpty else {
                problem = L10n.text("This project has no entry scene. Choose a scene in Files.")
                return false
            }
            return openScene(relativePath: entry)
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    /// Links in agent output can use absolute paths. Only expose files in this project.
    func projectPath(for reference: String) -> String? {
        guard let directory else {
            return nil
        }
        return Self.projectPath(for: reference, directory: directory, assets: assets)
    }

    static func projectPath(for reference: String, directory: URL, assets: URL? = nil) -> String? {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let url: URL
        if EditorHostTools.isAbsolutePath(reference) {
            url = URL(fileURLWithPath: reference)
        } else if reference.hasPrefix("@res://"), let assets {
            url = assets.appendingPathComponent(String(reference.dropFirst("@res://".count)))
        } else {
            url = directory.appendingPathComponent(reference)
        }
        let candidate = url.standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.path.hasPrefix(root.path + "/"),
              (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return nil
        }
        let relative = String(candidate.path.dropFirst(root.path.count + 1))
        guard !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else {
            return nil
        }
        return relative
    }

    static func stageAttachments(_ files: [URL], paths: [String], in project: URL, commit: () throws -> Void) throws {
        guard files.count == paths.count else { throw CocoaError(.fileWriteInvalidFileName) }
        guard !files.isEmpty else {
            try commit()
            return
        }
        let directory = try attachmentDirectory(in: project)
        var copies: [URL] = []
        do {
            for (file, path) in zip(files, paths) {
                let name = URL(fileURLWithPath: path).lastPathComponent
                let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard path == "Assets/AgentAttachments/\(name)", !name.hasPrefix("."),
                      info.isRegularFile == true, info.isSymbolicLink != true else {
                    throw CocoaError(.fileReadNoPermission)
                }
                let destination = directory.appendingPathComponent(name)
                try FileManager.default.copyItem(at: file, to: destination)
                copies.append(destination)
            }
            try commit()
        } catch {
            for copy in copies { try? FileManager.default.removeItem(at: copy) }
            throw error
        }
    }

    static func attachmentDirectory(in root: URL) throws -> URL {
        let manager = FileManager.default
        let project = root.standardizedFileURL.resolvingSymlinksInPath()
        var target = project
        for component in ["Assets", "AgentAttachments"] {
            target = target.appendingPathComponent(component, isDirectory: true)
            if !manager.fileExists(atPath: target.path) {
                try manager.createDirectory(at: target, withIntermediateDirectories: false)
            }
            guard target.resolvingSymlinksInPath().path == target.path,
                  try target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        return target
    }

    @discardableResult
    func openScene(relativePath: String, discardingUnsavedEdits: Bool = false) -> Bool {
        guard let directory, discardingUnsavedEdits || saveIfNeeded() else {
            return false
        }
        let url = directory.appendingPathComponent(relativePath)
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard !relativePath.hasPrefix("/"), !relativePath.split(separator: "/").contains(".."),
              resolved.path.hasPrefix(root.path + "/"), SceneDocumentFormat.isSceneFile(url),
              FileManager.default.isReadableFile(atPath: url.path) else {
            problem = L10n.text("Scene unavailable. Choose a scene in Files.")
            return false
        }
        let item = EditorProjectSidebarViewModel.Item(
            id: url.path,
            disclosure: "",
            icon: "",
            title: url.lastPathComponent,
            relativePath: relativePath,
            level: 0,
            isActive: true,
            isFolder: false,
            isSymbolicLink: resolved != root.appendingPathComponent(relativePath).standardizedFileURL,
            kind: .scene
        )
        guard case let .scene(scene) = EditorViewModel.document(for: item) else {
            return false
        }
        guard scene.errorMessage == nil, scene.isLoading || scene.sceneModel != nil else {
            problem = scene.errorMessage ?? scene.loadSummary.warnings.first ?? L10n.text("Scene editor unavailable")
            return false
        }
        let model = workbench ?? EditorWorkbenchViewModel()
        if !discardingUnsavedEdits, let existing = model.sceneDocument(id: scene.id),
           existing.errorMessage == nil, existing.lastSavedContent == scene.content {
            model.selectDocument(id: scene.id)
        } else {
            model.open(.scene(scene))
            model.sceneUndoHistory[scene.id] = nil
            model.sceneRedoHistory[scene.id] = nil
        }
        if workbench == nil {
            workbench = model
            model.setActiveDocumentChangedHandler { [weak self, weak model] in
                guard let self, let model, model === self.workbench,
                      let scene = model.activeSceneDocument, !scene.isLoading, scene.sceneModel == nil else {
                    return
                }
                self.problem = scene.errorMessage ?? L10n.text("Scene editor unavailable")
            }
            model.setDocumentEditedHandler { [weak self, weak model] id in
                guard let self, let model, model === self.workbench else {
                    return
                }
                self.save(model, id: id)
            }
        }
        showsProperties = false
        showsGame = false
        problem = nil
        return true
    }

    func refreshAfterAgentEdit() {
        guard let directory else {
            return
        }
        guard let scene = workbench?.activeSceneDocument else {
            openProject(at: directory)
            return
        }
        guard !scene.isDirty, !scene.isLoading else {
            return
        }
        let properties = showsProperties
        let preview = showsGame
        openScene(relativePath: scene.relativePath)
        showsProperties = properties
        showsGame = preview
    }

    /// Building Play can yield to another edit or a scene change, including a failed autosave.
    func matchesPlaySource(_ prepared: EditorSceneDocument?) -> Bool {
        guard let current = workbench?.activeSceneDocument else {
            return prepared == nil
        }
        return current.id == prepared?.id && !current.isDirty && current.errorMessage == nil
            && current.content == prepared?.content && current.lastSavedContent == prepared?.lastSavedContent
    }

    func saveIfNeeded() -> Bool {
        guard let workbench, let current = workbench.activeSceneDocument,
              current.isDirty else { return true }
        return save(workbench, id: current.id)
    }

    @discardableResult
    private func save(_ model: EditorWorkbenchViewModel, id: String) -> Bool {
        let saved = model.saveSceneDocument(id: id)
        problem = saved ? nil : model.sceneDocument(id: id)?.errorMessage ?? L10n.text("Unable to save scene")
        return saved
    }
}
