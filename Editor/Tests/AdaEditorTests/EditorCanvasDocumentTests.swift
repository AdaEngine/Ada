import Foundation
import Testing

@testable import AdaEditor

@Suite("Canvas documents")
@MainActor
struct EditorCanvasDocumentTests {
    @Test func newFileCreatesTwoBoardsWithIndependentTabsBesideAScene() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CanvasDocuments-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorProjectStore(storageURL: directory.appendingPathComponent("projects.json"))
        let project = try store.createProject(named: "Island", at: directory)
        let root = URL(fileURLWithPath: project.path, isDirectory: true)
        let model = EditorViewModel(project: project)
        let boardTemplate = try #require(
            EditorNewFileGroup.allCases.flatMap(\.templates).first { $0.fileExtension == "canvas" },
            "The New File menu must offer a Canvas document."
        )

        model.presentNewFileDialog(kind: .scene)
        model.newFileName = "Harbor"
        try #require(model.createNewFile())
        let scene = try #require(model.workbench.activeDocument)
        #expect(scene.title == "Harbor.ascn")

        var tabs: [String] = []
        for title in ["Lighthouse.canvas", "Lighting.canvas"] {
            model.presentNewFileDialog(kind: boardTemplate)
            model.newFileName = title
            try #require(model.createNewFile())
            let active = try #require(model.workbench.activeDocument)
            #expect(active.title == title)
            guard case .asset(let asset) = active else {
                Issue.record("Canvas must open in the native document editor.")
                return
            }
            #expect(asset.kind.rawValue == "canvas")
            let url = root.appendingPathComponent(active.relativePath)
            let content = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            #expect(content["version"] as? Int == 1)
            #expect((content["nodes"] as? [Any])?.isEmpty == true)
            tabs.append(active.id)
        }

        let first = try #require(model.projectSidebar.items.first { $0.title == "Lighthouse.canvas" })
        let count = model.workbench.openDocuments.count
        model.openProjectItem(first)
        #expect(model.workbench.activeDocument?.id == tabs.first)
        #expect(model.workbench.openDocuments.count == count)
        #expect(model.workbench.openDocuments.contains { $0.id == scene.id })
        #expect(model.workbench.saveActiveDocument())
        #expect(model.workbench.saveAllDocuments())
        model.workbench.closeDocument(id: try #require(tabs.first))
        model.openProjectItem(first)
        #expect(model.workbench.activeDocument?.title == "Lighthouse.canvas")
        #expect(model.workbench.openDocuments.count == count)
    }
}
