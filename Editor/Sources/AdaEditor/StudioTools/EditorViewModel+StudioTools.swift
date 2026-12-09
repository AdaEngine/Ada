import Foundation

extension EditorViewModel {
    func startStudioTools() {
        guard EditorStudioToolsPlatform.current != nil, let projectURL else {
            return
        }
        if !toolStrip.rightTools.contains(where: { $0.identifier == "studioTools" }) {
            toolStrip.rightTools.append(.init(identifier: "studioTools", title: "Studio Tools", icon: "\u{E869}"))
        }
        studioTools.open(projectURL: projectURL, editor: self)
        #if os(Windows) || os(Linux)
        Task { await extensions.reload() }
        #endif
    }

    func scheduleStudioToolReload(documentID: String) {
        guard let document = workbench.openDocuments.first(where: { $0.id == documentID }), document.relativePath.hasPrefix("Tools/") else {
            return
        }
        studioTools.scheduleReload()
    }

    func presentSceneInspectorForSelection() {
        // Tools and tweaks remain available while selecting entities or refreshing a scene.
        // The Inspector button and explicit menu command still open Inspector.
        guard !["studioTools", "tweaks"].contains(toolStrip.activeRightTool), studioTool(for: toolStrip.activeRightTool) == nil else {
            return
        }
        presentSceneInspector()
    }
}
