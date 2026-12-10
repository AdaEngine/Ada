import Foundation

extension EditorViewModel {
    var tweaks: EditorTweaksViewModel {
        if let tweaksStorage {
            return tweaksStorage
        }
        let model = EditorTweaksViewModel(workbench: workbench, projectURL: projectURL) { [weak self] in
            self?.inspectorSidebar.scriptableObjectCatalog ?? []
        }
        tweaksStorage = model
        return model
    }

    /// Opens Agent Chat with an unsent request, keeping anything already typed.
    func draftAgentRequest(_ request: String) {
        let typed = agent.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        agent.prompt = typed.isEmpty ? request : "\(typed)\n\n\(request)"
        presentAgentForAnnotation()
    }

    func openScene(atRelativePath path: String) {
        guard let item = projectSidebar.items.first(where: { !$0.isFolder && $0.relativePath == path }) else {
            return
        }
        openProjectItem(item)
    }
}
