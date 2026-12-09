import Foundation

/// Checks used before an agent's tweak group is stored.
extension EditorTweaksViewModel {
    /// What every control of the group refers to, in the open scene or in the stored one.
    func bindings(of group: EditorTweakGroup) throws -> [EditorTweakBinding] {
        let model = try sceneModel(atRelativePath: group.scene)
        let scripts = scripts()
        return group.controls.map { EditorTweakResolver.resolve($0, in: model, scripts: scripts) }
    }

    /// The group as it will be stored. Fails as a whole when any control cannot be used.
    func checked(_ group: EditorTweakGroup) throws -> (group: EditorTweakGroup, bindings: [EditorTweakBinding]) {
        try group.validate()
        let bindings = try bindings(of: group)
        var stored = group
        for (index, binding) in bindings.enumerated() {
            if case let .broken(problem) = binding.state {
                throw EditorTweakProblem("Control \(group.controls[index].id): \(problem.message)")
            }
            if stored.controls[index].component != nil {
                stored.controls[index].component = binding.typeName
            }
        }
        return (stored, bindings)
    }

    /// Checks the text an agent is about to write to `Tweaks/<name>.tweak`.
    func checkFile(_ text: String, name: String) throws {
        try store?.checkDestination(name: name)
        _ = try checked(EditorTweakGroup.parse(text))
    }

    private func sceneModel(atRelativePath path: String) throws -> EditorSceneModel {
        if let document = workbench.activeSceneDocument, document.relativePath == path, let model = document.sceneModel {
            return model
        }
        if case let .scene(document)? = workbench.openDocuments.first(where: { $0.relativePath == path }), let model = document.sceneModel {
            return model
        }
        guard let root = store?.projectURL.resolvingSymlinksInPath().standardizedFileURL else {
            throw EditorTweakProblem("Open a project to use tweaks.")
        }
        let url = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/"), let content = try? String(contentsOf: url, encoding: .utf8),
            let model = EditorSceneFileLoader.model(from: content)
        else {
            throw EditorTweakProblem("The scene could not be read: \(path)")
        }
        return model
    }
}
