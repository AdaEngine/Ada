extension EditorViewModel {
    var canRevealActiveDocumentInProjectTree: Bool {
        guard let path = workbench.activeDocumentRelativePath else {
            return false
        }
        return projectSidebar.revealableItem(relativePath: path) != nil
    }

    func revealActiveDocumentInProjectTree() {
        guard let path = workbench.activeDocumentRelativePath,
              projectSidebar.revealFile(relativePath: path) else { return }
        toolStrip.activeLeftTopTool = "fileTree"
        showLeftPanel = true
    }
}
