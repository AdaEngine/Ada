import Foundation
import Observation

/// The state of the Tweaks tab: the project's tweak files and their effect on the open scene.
@Observable
@MainActor
final class EditorTweaksViewModel {
    private(set) var files: [EditorTweakStore.File] = []
    private(set) var hasUnseenGroups = false
    private(set) var problem: EditorTweakProblem?
    var isVisible = false {
        didSet {
            guard isVisible, !oldValue else {
                return
            }
            hasUnseenGroups = false
            reload()
        }
    }

    @ObservationIgnored let workbench: EditorWorkbenchViewModel
    @ObservationIgnored let store: EditorTweakStore?
    @ObservationIgnored let scripts: () -> [EditorScriptableObjectDescriptor]
    @ObservationIgnored private var pickTask: Task<Void, Never>?

    init(
        workbench: EditorWorkbenchViewModel,
        projectURL: URL?,
        scripts: @escaping () -> [EditorScriptableObjectDescriptor] = { [] }
    ) {
        self.workbench = workbench
        self.store = projectURL.map(EditorTweakStore.init)
        self.scripts = scripts
    }

    func reload() {
        files = store?.load() ?? []
    }

    /// The open scene when it is the group's scene.
    func sceneDocument(for group: EditorTweakGroup) -> EditorSceneDocument? {
        guard let document = workbench.activeSceneDocument, document.relativePath == group.scene else {
            return nil
        }
        return document
    }

    /// Nil while another scene is open.
    func binding(for control: EditorTweakControl, in group: EditorTweakGroup) -> EditorTweakBinding? {
        guard let model = sceneDocument(for: group)?.sceneModel else {
            return nil
        }
        return EditorTweakResolver.resolve(control, in: model, scripts: scripts())
    }

    /// The value from before a running drag, so a field can tell its own preview from an outside change. Nil when mixed or unusable.
    func committedValue(of control: EditorTweakControl, in group: EditorTweakGroup) -> String? {
        guard let document = sceneDocument(for: group) else {
            return nil
        }
        var model = document.sceneModel
        if let original = workbench.scenePreview?.original, original.id == document.id {
            model = original.sceneModel ?? EditorSceneFileLoader.model(from: original.content)
        }
        guard let model, case let .ready(value) = EditorTweakResolver.resolve(control, in: model, scripts: scripts()).state else {
            return nil
        }
        return value
    }

    /// Reads the tweak files again after an outside change, such as a pull or a hand edit.
    func projectFilesDidChange(_ paths: [String]) {
        let directory = EditorTweakStore.directoryName
        guard paths.contains(where: { $0.isEmpty || $0 == directory || $0.hasPrefix("\(directory)/") }) else {
            return
        }
        reload()
    }

    /// Whether the group's scene was renamed or deleted, as opposed to not being open.
    func isSceneMissing(_ group: EditorTweakGroup) -> Bool {
        guard let store, sceneDocument(for: group) == nil else {
            return false
        }
        return !FileManager.default.fileExists(atPath: store.projectURL.appendingPathComponent(group.scene).path)
    }

    /// A value that is still being dragged. Fields the viewport cannot update in place wait for `commit`.
    func preview(_ value: String, control: EditorTweakControl, in group: EditorTweakGroup) {
        guard let binding = binding(for: control, in: group), !binding.isScript,
            EditorSceneLiveEdits.inPlaceTypes.contains(binding.typeName)
        else {
            return
        }
        write(value, control: control, in: group)
    }

    /// The final value of a drag, typed entry, toggle, choice or colour: one Undo step.
    func commit(_ value: String, control: EditorTweakControl, in group: EditorTweakGroup) {
        write(value, control: control, in: group)
        finishInteraction()
    }

    func finishInteraction() {
        workbench.endScenePreview()
    }

    /// Drops a drag that was cancelled, restoring the scene.
    func cancelInteraction() {
        pickTask?.cancel()
        workbench.cancelScenePreview()
    }

    /// A colour from the system picker. The macOS panel keeps reporting while the user drags in it,
    /// so there the step is recorded after the colour stops changing.
    func pick(_ value: String, control: EditorTweakControl, in group: EditorTweakGroup) {
        #if os(macOS)
            pickTask?.cancel()
            preview(value, control: control, in: group)
            let content = sceneDocument(for: group)?.content
            pickTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                // Any other change since, Undo included, wins over the pending colour.
                guard !Task.isCancelled, let self, self.sceneDocument(for: group)?.content == content else {
                    return
                }
                self.commit(value, control: control, in: group)
            }
        #else
            commit(value, control: control, in: group)
        #endif
    }

    /// The editor has single selection, so each call selects the next object the control changes.
    func selectNextTarget(of control: EditorTweakControl, in group: EditorTweakGroup) {
        guard let document = sceneDocument(for: group), let targets = binding(for: control, in: group)?.targets, !targets.isEmpty else {
            return
        }
        let selected = document.sceneModel?.editor?.selectedEntity
        let next = selected.flatMap(targets.firstIndex).map { ($0 + 1) % targets.count } ?? 0
        workbench.selectSceneEntity(documentID: document.id, entityID: targets[next])
    }

    func save(_ group: EditorTweakGroup, name: String) throws {
        guard let store else {
            throw EditorTweakProblem("Open a project to use tweaks.")
        }
        try store.save(group, name: name)
        didSaveGroup()
    }

    /// Shows a group that was just written, badging the tab while it is closed.
    func didSaveGroup() {
        reload()
        if !isVisible {
            hasUnseenGroups = true
        }
    }

    func remove(name: String) {
        do {
            try store?.remove(name: name)
            problem = nil
        } catch let problem as EditorTweakProblem {
            self.problem = problem
        } catch {
            self.problem = EditorTweakProblem("The tweak file could not be removed.")
        }
        reload()
    }

    /// Drops one control from its file, and the file with its last control. Scene values stay.
    func removeControl(_ id: String, name: String) {
        reload()
        guard let store, var group = files.first(where: { $0.name == name })?.group else {
            return
        }
        group.controls.removeAll { $0.id == id }
        guard !group.controls.isEmpty else {
            remove(name: name)
            return
        }
        do {
            try store.save(group, name: name)
            problem = nil
        } catch let problem as EditorTweakProblem {
            self.problem = problem
        } catch {
            self.problem = EditorTweakProblem("The tweak file could not be changed.")
        }
        reload()
    }

    private func write(_ value: String, control: EditorTweakControl, in group: EditorTweakGroup) {
        guard let document = sceneDocument(for: group) else {
            return
        }
        let scripts = scripts()
        do {
            try workbench.previewSceneEdit(id: document.id, interaction: "\(group.title)/\(control.id)/\(control.field)") { model in
                try EditorTweakWriter.apply(value, control: control, to: &model, scripts: scripts)
            }
            problem = nil
        } catch let problem as EditorTweakProblem {
            self.problem = problem
        } catch {
            self.problem = EditorTweakProblem("The scene cannot be edited.")
        }
    }
}
