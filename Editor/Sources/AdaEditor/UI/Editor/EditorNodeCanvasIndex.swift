@_spi(AdaEngine) import AdaEngine

/// Immutable world-space lookup. Camera motion changes the query rectangle, never the index.
struct EditorNodeCanvasIndex {
    let items: [EditorNodeCanvasItem]
    let wires: [EditorNodeCanvasWire]
    let selection: Set<String>
    let geometry: EditorNodeCanvasGeometry
    private let cards: Grid
    private let curves: Grid
    private var cardIndices: [String: [Int]] = [:]
    private var incident: [String: [Int]] = [:]

    init(items: [EditorNodeCanvasItem], wires: [EditorNodeCanvasWire], selection: Set<String>) {
        self.items = items
        self.wires = wires
        self.selection = selection
        let ordered = selection.isEmpty ? items : items.filter { !selection.contains($0.id) } + items.filter { selection.contains($0.id) }
        let geometry = EditorNodeCanvasGeometry(nodes: ordered, pan: .zero, zoom: 1)
        self.geometry = geometry
        var cards = Grid()
        for (index, item) in ordered.enumerated() {
            cardIndices[item.id, default: []].append(index)
            cards.insert(index, bounds: geometry.bounds(item))
        }
        self.cards = cards
        var curves = Grid()
        for (index, wire) in wires.enumerated() {
            guard let start = geometry.port(wire.source), let end = geometry.port(wire.target) else { continue }
            // Backward wires bend by at least 50 screen points. Cover the largest
            // possible world-space bend at minimum zoom, then refine at draw time.
            let bounds = EditorNodeCanvasGeometry.wireBounds(from: start, to: end, minimumBend: 50 / EditorNodeCanvasState.minimumZoom)
            incident[wire.source.node, default: []].append(index)
            incident[wire.target.node, default: []].append(index)
            curves.insert(index, bounds: bounds)
        }
        self.curves = curves
    }

    func visibleCards(in area: Rect, preview: [String: Vector2]) -> [EditorNodeCanvasItem] {
        let layout = geometry.withViewport(pan: .zero, zoom: 1, previewPositions: preview)
        return cards.query(area, including: preview.keys.flatMap { cardIndices[$0] ?? [] }).compactMap { index in
            let item = geometry.nodes[index]
            return layout.bounds(item).intersects(area) ? item : nil
        }
    }

    func candidateWires(in area: Rect, preview: [String: Vector2]) -> [EditorNodeCanvasWire] {
        curves.query(area, including: preview.keys.flatMap { incident[$0] ?? [] }).map { wires[$0] }
    }

    private struct Grid {
        private struct Cell: Hashable {
            let x: Int
            let y: Int
        }

        private var cells: [Cell: [Int]] = [:]
        private var spanning: [Int] = []

        private static func cell(_ value: Float) -> Int {
            // Bounds also protect conversion for very large finite camera offsets.
            guard value.isFinite else {
                return 0
            }
            return Int((max(-2_000_000, min(2_000_000, value)) / 512).rounded(.down))
        }

        mutating func insert(_ index: Int, bounds: Rect) {
            let xs = Self.cell(bounds.minX)...Self.cell(bounds.maxX)
            let ys = Self.cell(bounds.minY)...Self.cell(bounds.maxY)
            guard xs.count * ys.count <= 64 else {
                // A long diagonal must not allocate a grid cell for every tile in its envelope.
                spanning.append(index)
                return
            }
            for x in xs {
                for y in ys { cells[Cell(x: x, y: y), default: []].append(index) }
            }
        }

        func query(_ area: Rect, including extras: [Int]) -> [Int] {
            let xs = Self.cell(area.minX)...Self.cell(area.maxX)
            let ys = Self.cell(area.minY)...Self.cell(area.maxY)
            var found = Set(spanning)
            found.formUnion(extras)
            if xs.count * ys.count > cells.count {
                for (cell, indices) in cells where xs.contains(cell.x) && ys.contains(cell.y) {
                    found.formUnion(indices)
                }
            } else {
                for x in xs {
                    for y in ys {
                        if let indices = cells[Cell(x: x, y: y)] { found.formUnion(indices) }
                    }
                }
            }
            // Preserve authored paint order, including selected cards painted last.
            return found.sorted()
        }
    }
}
