@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import Testing

@MainActor
@Suite("Node canvas spatial queries")
struct EditorNodeCanvasIndexTests {
    private var node: EditorNodeCanvasItem {
        .init(
            id: "node",
            title: "Test",
            position: .zero,
            inputs: [.init(id: "a", title: "In", type: "float")],
            outputs: [.init(id: "value", title: "Out", type: "float")]
        )
    }

    @Test func viewportQueryRetainsOrderingAndMovingEndpoints() {
        var first = node
        first.id = "first"
        first.position = [-300, -10]
        var second = first
        second.id = "second"
        var remote = first
        remote.id = "remote"
        remote.position = [9_000, 30]
        var far = remote
        far.id = "far"
        far.position.x += 1_000
        let link = EditorNodeCanvasWire(
            source: .init(node: remote.id, port: "value", isOutput: true),
            target: .init(node: far.id, port: "a", isOutput: false),
            type: "float"
        )
        let state = EditorNodeCanvasState()
        let items = [first, second, remote, far]
        let index = state.index(items: items, wires: [link], selection: [first.id])
        let area = Rect(x: -320, y: -30, width: 530, height: 200)
        #expect(index.visibleCards(in: area, preview: [:]).map(\.id) == [second.id, first.id])
        #expect(index.candidateWires(in: area, preview: [:]).isEmpty)
        let moved: [String: Vector2] = [remote.id: [-240, 14]]
        #expect(index.visibleCards(in: area, preview: moved).map(\.id) == [second.id, remote.id, first.id])
        #expect(index.candidateWires(in: area, preview: moved) == [link])
        let next = state.index(items: items, wires: [], selection: [])
        #expect(next.visibleCards(in: area, preview: [:]).map(\.id) == [first.id, second.id])
        #expect(next.candidateWires(in: area, preview: moved).isEmpty)
    }

    @Test func reversedWireCanBendIntoAnotherCellAtMinimumZoom() throws {
        var source = node
        source.id = "source"
        source.position = [298, 20]
        var target = node
        target.id = "target"
        target.position = [500, 140]
        let wire = EditorNodeCanvasWire(
            source: .init(node: source.id, port: "value", isOutput: true),
            target: .init(node: target.id, port: "a", isOutput: false),
            type: "float"
        )
        let index = EditorNodeCanvasIndex(items: [source, target], wires: [wire], selection: [])
        let area = Rect(x: 515, y: 0, width: 100, height: 250)
        #expect(index.candidateWires(in: area, preview: [:]) == [wire])
        let geometry = index.geometry.withViewport(pan: .zero, zoom: 0.25, previewPositions: [:])
        let start = try #require(geometry.port(wire.source))
        let end = try #require(geometry.port(wire.target))
        let point = EditorNodeCanvasGeometry.wirePoint(from: start, to: end, t: 0.2)
        #expect(geometry.world(point).x > area.minX)
        #expect(geometry.hitWire(point, wires: [wire]) == wire)
    }
}
