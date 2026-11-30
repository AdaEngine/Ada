@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
struct EditorAgentFileDropTests {
    @Test("File batches preserve order, filter unavailable items, and form one draft edit")
    func insertsOnlyReadableFiles() throws {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = folder.appendingPathComponent("Project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let notes = folder.appendingPathComponent("План проекта.md")
        let image = project.appendingPathComponent("reference.png")
        try Data("notes".utf8).write(to: notes)
        try Data().write(to: image)
        let missing = folder.appendingPathComponent("missing.md")

        let model = EditorAgentViewModel(
            project: EditorProjectReference(name: "Project", path: project.path),
            settings: EditorAgentSettingsStore(),
            service: FakeEditorAgentService()
        )
        let original = "Compare old with the scene"
        let selection = 8..<11
        model.prompt = original
        model.promptSelection = selection

        #expect(model.attachDroppedFiles([notes, project, missing, image]))

        let files = model.inlineDraft.orderedItems(in: model.prompt).compactMap(\.file)
        #expect(files.map(\.name) == [notes.lastPathComponent, image.lastPathComponent])
        #expect(files.first?.relativePath == nil)
        #expect(files.last?.relativePath == "reference.png")
        #expect(model.inlineDraft.plainText(model.prompt) == "Compare План проекта.md reference.png with the scene")
        #expect(model.inlineUndoOnMount?.text == original)
        #expect(model.inlineUndoOnMount?.selection == selection)
        #expect(model.inlineEditRevision == 1)
        #expect(model.promptInsertionRange == 10..<10)
    }
}
