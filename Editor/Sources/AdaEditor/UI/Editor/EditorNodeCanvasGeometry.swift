@_spi(AdaEngine) import AdaEngine
import Observation

struct EditorNodeCanvasPort: Identifiable, Equatable {
    var id: String
    var title: String
    var type: String
}

struct EditorNodeCanvasItem: Identifiable, Equatable {
    var id: String
    var title: String
    var position: Vector2
    var inputs: [EditorNodeCanvasPort]
    var outputs: [EditorNodeCanvasPort]
    var subtitle: String?
    var hasError = false
    var cardSize: Size?
    var bodyStartsAt: Float?
    var isResizable = false

    var width: Float { cardSize?.width ?? EditorNodeCanvasGeometry.nodeWidth }

    var height: Float {
        if let cardSize {
            return cardSize.height
        }
        let portRows = Float(max(1, max(inputs.count, outputs.count)))
        return EditorNodeCanvasGeometry.headerHeight + portRows * EditorNodeCanvasGeometry.portRowHeight + 8 + (subtitle == nil ? 0 : 18)
    }
}

struct EditorNodeCanvasEndpoint: Hashable {
    var node: String
    var port: String
    var isOutput: Bool
}

struct EditorNodeCanvasWire: Equatable {
    var source: EditorNodeCanvasEndpoint
    var target: EditorNodeCanvasEndpoint
    var type: String
}

struct EditorNodeCanvasDecoration: Identifiable {
    var id: String
    var title: String
    var bounds: Rect
    var isNote = false
}

struct EditorNodeCanvasGeometry {
    static let nodeWidth: Float = 208
    static let headerHeight: Float = 34
    static let portRowHeight: Float = 24
    static let socketDiameter: Float = 10
    let nodes: [EditorNodeCanvasItem]
    private(set) var pan: Vector2
    private(set) var zoom: Float
    private var previewPositions: [String: Vector2] = [:]
    private let nodeByID: [String: EditorNodeCanvasItem]

    init(nodes: [EditorNodeCanvasItem], pan: Vector2, zoom: Float) {
        self.nodes = nodes
        self.pan = pan
        self.zoom = zoom
        self.nodeByID = nodes.reduce(into: [:]) { $0[$1.id] = $1 }
    }

    func screen(_ point: Vector2) -> Vector2 { point * zoom + pan }
    func world(_ point: Vector2) -> Vector2 { (point - pan) / max(0.01, zoom) }

    func withViewport(pan: Vector2, zoom: Float, previewPositions: [String: Vector2]) -> Self {
        var geometry = self
        geometry.pan = pan
        geometry.zoom = zoom
        geometry.previewPositions = previewPositions
        return geometry
    }

    func origin(_ node: EditorNodeCanvasItem) -> Vector2 {
        Self.normalizedPosition(previewPositions[node.id] ?? node.position)
    }

    static func normalizedPosition(_ point: Vector2) -> Vector2 {
        Vector2(point.x.isFinite ? min(1e6, max(-1e6, point.x)) : 0, point.y.isFinite ? min(1e6, max(-1e6, point.y)) : 0)
    }

    func bounds(_ node: EditorNodeCanvasItem) -> Rect {
        let point = screen(origin(node))
        return Rect(x: point.x, y: point.y, width: node.width * zoom, height: node.height * zoom)
    }

    func port(_ endpoint: EditorNodeCanvasEndpoint) -> Vector2? {
        guard let node = nodeByID[endpoint.node], let row = (endpoint.isOutput ? node.outputs : node.inputs).firstIndex(where: { $0.id == endpoint.port }) else {
            return nil
        }
        return screen(origin(node) + socketOffset(for: node, row: row, isOutput: endpoint.isOutput))
    }

    private func socketOffset(for node: EditorNodeCanvasItem, row: Int, isOutput: Bool) -> Vector2 {
        if node.cardSize != nil {
            let offset = node.bodyStartsAt.map { ($0 + node.height) / 2 } ?? 11
            return [isOutput ? node.width : 0, offset]
        }
        return Self.socketOffset(row: row, isOutput: isOutput)
    }

    static func socketOffset(row: Int, isOutput: Bool) -> Vector2 {
        Vector2(isOutput ? nodeWidth : 0, headerHeight + (Float(row) + 0.5) * portRowHeight)
    }

    func hitPort(_ point: Vector2, outputsOnly: Bool? = nil) -> EditorNodeCanvasEndpoint? {
        let radius = max(8, zoom * 8)
        for node in nodes.reversed() {
            var nearestDistance = radius * radius
            var nearest: EditorNodeCanvasEndpoint?
            let nodeOrigin = origin(node)
            for output in [true, false] where outputsOnly == nil || outputsOnly == output {
                for (row, item) in (output ? node.outputs : node.inputs).enumerated() {
                    let position = screen(nodeOrigin + socketOffset(for: node, row: row, isOutput: output))
                    let distance = (position - point).squaredLength
                    if distance <= nearestDistance && (nearest == nil || distance < nearestDistance) {
                        nearest = .init(node: node.id, port: item.id, isOutput: output)
                        nearestDistance = distance
                    }
                }
            }
            if let nearest {
                return nearest
            }
        }
        return nil
    }

    func hitResizeHandle(_ point: Vector2, selection: Set<String>) -> EditorNodeCanvasItem? {
        guard selection.count == 1, let id = selection.first, let node = nodeByID[id], node.isResizable else {
            return nil
        }
        let rect = bounds(node)
        let corner = Vector2(rect.maxX, rect.maxY)
        return (point - corner).squaredLength <= 100 ? node : nil
    }

    func hitNode(_ point: Vector2) -> String? { nodes.reversed().first { bounds($0).contains(point: Point(point.x, point.y)) }?.id }

    /// Pick the same curve segments that are drawn, with a screen-space tolerance at every zoom.
    func hitWire(_ point: Vector2, wires: [EditorNodeCanvasWire]) -> EditorNodeCanvasWire? {
        wires.reversed().first { wire in
            guard let start = port(wire.source), let end = port(wire.target) else {
                return false
            }
            let bounds = Self.wireBounds(from: start, to: end)
            guard point.x >= bounds.minX - 7, point.x <= bounds.maxX + 7,
                  point.y >= bounds.minY - 7, point.y <= bounds.maxY + 7 else { return false }
            var previous = start
            for index in 1...24 {
                let next = Self.wirePoint(from: start, to: end, t: Float(index) / 24)
                let segment = next - previous
                let offset = point - previous
                let projection = min(1, max(0, (offset.x * segment.x + offset.y * segment.y) / max(0.001, segment.squaredLength)))
                if (point - previous - segment * projection).squaredLength <= 49 {
                    return true
                }
                previous = next
            }
            return false
        }
    }

    /// The convex hull of all four control points contains the entire curve.
    static func wireBounds(from start: Vector2, to end: Vector2, minimumBend: Float = 50) -> Rect {
        let extra = start.x > end.x ? max(minimumBend, (start.x - end.x) * 0.5) : 0
        return Rect(
            x: min(start.x, end.x) - extra,
            y: min(start.y, end.y),
            width: abs(end.x - start.x) + 2 * extra,
            height: abs(end.y - start.y)
        )
    }

    static func wirePoint(from start: Vector2, to end: Vector2, t: Float) -> Vector2 {
        let horizontalSpan = end.x - start.x
        let bend = horizontalSpan >= 0 ? horizontalSpan * 0.5 : max(50, -horizontalSpan * 0.5)
        let a = start + Vector2(bend, 0), b = end - Vector2(bend, 0), u = 1 - t
        return start * (u * u * u) + a * (3 * u * u * t) + b * (3 * u * t * t) + end * (t * t * t)
    }

    func selected(in rect: Rect) -> Set<String> { Set(nodes.filter { rect.intersects(bounds($0)) }.map(\.id)) }
}

@Observable @MainActor final class EditorNodeCanvasState {
    nonisolated static let minimumZoom: Float = 0.25
    @ObservationIgnored private var cachedIndex: EditorNodeCanvasIndex?

    func index(items: [EditorNodeCanvasItem], wires: [EditorNodeCanvasWire], selection: Set<String>) -> EditorNodeCanvasIndex {
        if let cachedIndex, cachedIndex.items == items, cachedIndex.wires == wires, cachedIndex.selection == selection {
            return cachedIndex
        }
        let index = EditorNodeCanvasIndex(items: items, wires: wires, selection: selection)
        cachedIndex = index
        return index
    }

    private(set) var pan: Vector2 = [24, 24]
    private(set) var zoom: Float = 1
    private(set) var viewportRevision: UInt64 = 0
    private(set) var previewPositions: [String: Vector2] = [:]
    private var previewRevision: UInt64 = 0
    var panMode = false

    var revision: UInt64 { viewportRevision &+ previewRevision }

    func setPan(_ value: Vector2) {
        guard value != pan, value.x.isFinite, value.y.isFinite else {
            return
        }
        pan = value
        viewportRevision &+= 1
    }

    func setPreviewPositions(_ positions: [String: Vector2]) {
        guard positions != previewPositions else {
            return
        }
        previewPositions = positions
        previewRevision &+= 1
    }

    func currentGeometry(_ geometry: EditorNodeCanvasGeometry, zoom: Float? = nil) -> EditorNodeCanvasGeometry {
        geometry.withViewport(pan: pan, zoom: zoom ?? self.zoom, previewPositions: previewPositions)
    }

    func zoom(by factor: Float, around anchor: Vector2) {
        guard factor.isFinite, factor > 0 else {
            return
        }
        let world = (anchor - pan) / zoom
        zoom = min(2.5, max(Self.minimumZoom, zoom * factor))
        pan = anchor - world * zoom
        viewportRevision &+= 1
    }

    func fit(_ nodes: [EditorNodeCanvasItem], in size: Size) {
        guard !nodes.isEmpty, size.width > 0, size.height > 0 else {
            return
        }
        let geometry = EditorNodeCanvasGeometry(nodes: nodes, pan: .zero, zoom: 1)
        let left = nodes.map { geometry.origin($0).x }.min() ?? 0
        let top = nodes.map { geometry.origin($0).y }.min() ?? 0
        let right = nodes.map { geometry.origin($0).x + $0.width }.max() ?? 0
        let bottom = nodes.map { geometry.origin($0).y + $0.height }.max() ?? 0
        zoom = min(1.3, max(Self.minimumZoom, min(size.width / max(1, right - left + 80), size.height / max(1, bottom - top + 80))))
        pan = Vector2(size.width, size.height) * 0.5 - Vector2((left + right) * 0.5, (top + bottom) * 0.5) * zoom
        viewportRevision &+= 1
    }
}
