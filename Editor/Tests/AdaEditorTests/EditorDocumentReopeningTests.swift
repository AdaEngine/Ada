import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Project document reopening")
struct EditorDocumentReopeningTests {
    @Test("Reopening an edited file preserves edits and detects an external write when saving")
    func reopeningPreservesEdits() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let viewModel = fixture.viewModel
        viewModel.openProjectItem(fixture.item)
        let id = viewModel.workbench.activeDocumentID
        #expect(!id.isEmpty)
        viewModel.workbench.textDocumentBinding(documentID: id).wrappedValue = "// Unsaved edit\n"
        try "// External write\n".write(to: fixture.file, atomically: true, encoding: .utf8)

        viewModel.openProjectItem(fixture.item)

        let document = try #require(viewModel.workbench.textDocument(id: id))
        #expect(document.content == "// Unsaved edit\n")
        #expect(document.lastSavedContent == "// Original\n")
        #expect(document.isDirty)
        #expect(viewModel.workbench.openDocuments.count == 1)
        #expect(viewModel.workbench.saveActiveDocument() == false)
        #expect(try String(contentsOf: fixture.file, encoding: .utf8) == "// External write\n")
        #expect(viewModel.workbench.textDocument(id: id)?.content == "// Unsaved edit\n")
    }

    @Test("Raw and ordinary tabs remain distinct when opening the same file again")
    func rawTabDoesNotReplaceOrdinaryTab() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let viewModel = fixture.viewModel
        viewModel.openProjectItem(fixture.item)
        let normalID = viewModel.workbench.activeDocumentID
        viewModel.openProjectItemAsRaw(fixture.item)
        #expect(viewModel.workbench.activeDocumentID != normalID)
        viewModel.openProjectItem(fixture.item)
        #expect(viewModel.workbench.activeDocumentID == normalID)
        #expect(viewModel.workbench.openDocuments.count == 2)
    }

    @Test("A clean tab refreshes external changes when reopened from the tree")
    func reopeningCleanFileRefreshesDiskChanges() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        fixture.viewModel.openProjectItem(fixture.item)
        try "// Updated externally\n".write(to: fixture.file, atomically: true, encoding: .utf8)
        fixture.viewModel.openProjectItem(fixture.item)
        let id = fixture.viewModel.workbench.activeDocumentID
        #expect(fixture.viewModel.workbench.textDocument(id: id)?.content == "// Updated externally\n")
        #expect(fixture.viewModel.workbench.textDocument(id: id)?.isDirty == false)
    }

    @Test("Reopening retries an unreadable file after its UTF-8 contents are repaired")
    func reopeningRetriesReadFailure() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try Data([0xFF, 0xFE, 0x80]).write(to: fixture.file)
        fixture.viewModel.openProjectItem(fixture.item)
        let id = fixture.viewModel.workbench.activeDocumentID
        #expect(fixture.viewModel.workbench.textDocument(id: id)?.errorMessage != nil)
        try "// Repaired\n".write(to: fixture.file, atomically: true, encoding: .utf8)
        fixture.viewModel.openProjectItem(fixture.item)
        let document = try #require(fixture.viewModel.workbench.textDocument(id: id))
        #expect(document.content == "// Repaired\n")
        #expect(document.errorMessage == nil)
        #expect(document.isReadOnly == false)
    }

    @Test("Reopening unchanged scene bytes preserves the prepared scene and load warnings")
    func reopeningUnchangedScenePreservesPreparation() throws {
        let model = EditorSceneModel.default(projectName: "Prepared")
        let fixture = try Fixture(fileName: "Scene.ascn", content: model.encodedYAML())
        defer { fixture.remove() }
        fixture.viewModel.openProjectItem(fixture.item)
        let id = fixture.viewModel.workbench.activeDocumentID
        fixture.viewModel.workbench.updateSceneDocument(id: id) { document in
            document.loadSummary.warnings = ["Optional texture is missing"]
        }
        fixture.viewModel.openProjectItem(fixture.item)
        let document = try #require(fixture.viewModel.workbench.sceneDocument(id: id))
        #expect(document.sceneModel == model)
        #expect(document.loadSummary.warnings == ["Optional texture is missing"])
        #expect(document.isLoading == false)
        #expect(document.isDirty == false)
    }

    @Test("A loading tab keeps the same prepared scene while its preview temporarily locks edits")
    func reselectingALoadingSceneKeepsThePreparedRevision() throws {
        let model = EditorSceneModel.default(projectName: "Prepared")
        let fixture = try Fixture(fileName: "Scene.ascn", content: model.encodedYAML())
        defer { fixture.remove() }
        fixture.viewModel.openProjectItem(fixture.item)
        let workbench = fixture.viewModel.workbench
        let id = workbench.activeDocumentID
        workbench.updateSceneDocument(id: id) { $0.loadSummary.warnings = ["Retained"] }
        let owner = UUID()
        workbench.setPreviewLoading(true, id: id, owner: owner)
        fixture.viewModel.openProjectItem(fixture.item)
        #expect(workbench.activeSceneDocument?.previewOwner == owner)
        #expect(workbench.activeSceneDocument?.loadSummary.warnings == ["Retained"])
        workbench.setPreviewLoading(false, id: id, owner: owner)
        #expect(workbench.activeSceneDocument?.isReadOnly == false)
    }

    @Test("Switching to a new scene revision ignores an out-of-date startup copy")
    func stalePreparationCannotRestoreThePriorRevision() throws {
        let old = EditorSceneModel.default(projectName: "Old")
        let updated = EditorSceneModel.default(projectName: "New")
        let fixture = try Fixture(fileName: "Scene.ascn", content: old.encodedYAML())
        defer { fixture.remove() }
        fixture.viewModel.openProjectItem(fixture.item)
        let prepared = EditorViewModel.document(for: fixture.item)
        let content = try updated.encodedYAML()
        try content.write(to: fixture.file, atomically: true, encoding: .utf8)
        fixture.viewModel.openProjectItem(fixture.item, preparedDocument: prepared)
        let scene = try #require(fixture.viewModel.workbench.activeSceneDocument)
        #expect(scene.content == content)
        #expect(scene.sceneModel == updated)
        #expect(!scene.isDirty)
    }

    @Test("Reopening an unchanged file honors updated read-only status")
    func reopeningUpdatesReadOnlyState() throws {
        let scene = EditorSceneModel.default(projectName: "Prepared")
        let fixture = try Fixture(fileName: "Scene.ascn", content: scene.encodedYAML())
        defer { fixture.remove() }
        fixture.viewModel.openProjectItem(fixture.item)
        var item = fixture.item
        item.isSymbolicLink = true
        fixture.viewModel.openProjectItem(item)
        #expect(fixture.viewModel.workbench.activeSceneDocument?.isReadOnly == true)
        fixture.viewModel.openProjectItem(fixture.item)
        #expect(fixture.viewModel.workbench.activeSceneDocument?.isReadOnly == false)
    }

    @MainActor
    private struct Fixture {
        let root: URL
        let file: URL
        let viewModel: EditorViewModel
        let item: EditorProjectSidebarViewModel.Item

        init(fileName: String = "Example.ada", content: String = "// Original\n") throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioReopen-\(UUID())", isDirectory: true)
            let sources = root.appendingPathComponent("Sources", isDirectory: true)
            try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
            file = sources.appendingPathComponent(fileName)
            try content.write(to: file, atomically: true, encoding: .utf8)
            try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Reopen", buildSystem: .adaScript), at: root)
            viewModel = EditorViewModel(project: .init(name: "Reopen", path: root.path))
            item = try #require(viewModel.projectSidebar.items.first { $0.relativePath == "Sources/\(fileName)" })
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }
}
