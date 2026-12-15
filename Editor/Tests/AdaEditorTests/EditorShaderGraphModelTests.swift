@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@MainActor
@Suite("Shader Graph documents")
struct EditorShaderGraphModelTests {
    private func fixture() throws -> (URL, EditorShaderGraphModel) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).shadergraph")
        let graph = ShaderGraph(target: .sprite, output: "output", nodes: [
            .init(id: "a", operation: .constant, value: [1]),
            .init(id: "b", operation: .constant, value: [0.5]),
            .init(id: "sum", operation: .add, inputs: ["a": .init("a"), "b": .init("b")]),
            .init(id: "output", operation: .output, inputs: ["alpha": .init("sum")])
        ])
        try JSONEncoder().encode(graph).write(to: url)
        return (url, EditorShaderGraphModel(url: url))
    }

    @Test func deletingPressedNodeBeforeFirstMotionDoesNotWriteLayout() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let pointer = model.canvasInteraction()
        let geometry = EditorNodeCanvasGeometry(nodes: model.canvasItems, pan: .zero, zoom: 1)
        let start = Vector2(30, 12)
        pointer.drag(from: start, to: start, geometry: geometry, wires: model.canvasWires, selection: [], state: model.canvas)
        model.removeSelection()
        pointer.drag(from: start, to: start + [40, 0], geometry: geometry, wires: model.canvasWires, selection: [], state: model.canvas)
        pointer.end(at: start + [40, 0], geometry: geometry)
        #expect(model.graph?.nodes.contains { $0.id == "a" } == false)
        #expect(model.graph?.layout["a"] == nil)
        model.undo()
        #expect(model.graph?.nodes.contains { $0.id == "a" } == true)
        #expect(!model.canUndo)
    }

    @Test func deletingDraggedNodeCannotResurrectItsLayout() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let pointer = model.canvasInteraction()
        model.selection = ["a"]
        pointer.begin()
        pointer.move(["a": [20, 10]])
        model.removeSelection()
        pointer.move(["a": [40, 10]])
        pointer.commit()
        #expect(model.graph?.nodes.contains { $0.id == "a" } == false)
        #expect(model.graph?.layout["a"] == nil)
        #expect(model.canvas.previewPositions.isEmpty)
        model.undo()
        #expect(model.graph?.nodes.contains { $0.id == "a" } == true)
        #expect(model.graph?.layout["a"] == nil)
        #expect(!model.canUndo)
    }

    @Test func midDragSaveDoesNotLeaveAnOrphanPreview() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let pointer = model.canvasInteraction()
        pointer.begin()
        pointer.move(["a": [20, 10]])
        try #require(model.save())
        pointer.move(["a": [30, 10]])
        pointer.commit()
        #expect(model.canvas.previewPositions.isEmpty)
        #expect(model.graph?.layout["a"] == .init(x: 20, y: 10))
        #expect(!model.isDirty)
        model.undo()
        #expect(model.graph?.layout["a"] == nil)
    }

    @Test func groupBoundsIncludeDuplicateDraftCards() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        model.edit { $0.groups["pair"] = .init(title: "Draft", nodes: ["a"]) }
        let first = try #require(model.canvasItems.first)
        var duplicate = first
        duplicate.position.x += 260
        let bounds = try #require(model.decorations(for: [first, duplicate]).first?.bounds)
        #expect(bounds.minX == first.position.x - 16)
        #expect(bounds.maxX > duplicate.position.x)
    }

    @Test func dragCommitsOneUndoAndNeverChangesShaderRevision() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let revision = model.semanticRevision
        model.selection = ["a"]
        model.beginTransaction()
        model.moveNode("a", to: .init(x: 10, y: 30))
        model.moveNode("a", to: .init(x: 40, y: 90))
        model.endTransaction()
        #expect(model.isDirty)
        #expect(model.canUndo)
        #expect(model.semanticRevision == revision)
        model.undo()
        #expect(!model.canUndo)
        #expect(!model.isDirty)
        #expect(model.selection == ["a"])
        #expect(model.graph?.layout["a"] == nil)
        model.redo()
        #expect(model.graph?.layout["a"] == .init(x: 40, y: 90))
        #expect(model.save())
        let reopened = EditorShaderGraphModel(url: url)
        #expect(reopened.graph == model.graph)
        #expect(!reopened.isDirty)
    }

    @Test func rejectedWiresHaveNoUndoAndValidWiresSurviveReopen() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(!model.connect(.init("sum"), to: "sum", port: "a"))
        #expect(!model.connect(.init("a"), to: "output", port: "missing"))
        #expect(!model.canUndo)
        #expect(model.connect(.init("a"), to: "output", port: "alpha"))
        #expect(model.validation == nil)
        #expect(model.save())
        #expect(EditorShaderGraphModel(url: url).graph?.nodes.last?.inputs["alpha"] == .init("a"))
        model.undo()
        #expect(model.graph?.nodes.last?.inputs["alpha"] == .init("sum"))
    }

    @Test func externalEditsAndFutureVersionsAreNeverOverwritten() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        model.editNode("a") { $0.value = [2] }
        let foreign = Data(#"{"version":999,"futureSchema":true}"#.utf8)
        try foreign.write(to: url)
        #expect(!model.save())
        #expect(model.issue as? EditorShaderGraphFileError == .changedOnDisk)
        #expect(try Data(contentsOf: url) == foreign)
        let unsupported = EditorShaderGraphModel(url: url)
        #expect(unsupported.isReadOnly)
        #expect(unsupported.graph == nil)
        #expect(!unsupported.save())
        #expect(try Data(contentsOf: url) == foreign)
    }

    @Test func connectionPreflightAllowsIntermediateIncompleteNodes() throws {
        let (url, model) = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        model.editNode("sum") { $0.inputs = [:] }
        #expect(model.validation?.code == .missingInput)
        #expect(model.connect(.init("a"), to: "sum", port: "a"))
        #expect(model.connect(.init("b"), to: "sum", port: "b"))
        #expect(model.validation == nil)
    }
}
