import Math

/// Identifies a visual row anchored above a logical source line.
public struct TextEditorLineAnnotation: Equatable, Sendable {
    public let id: Int
    public let line: Int

    public init(id: Int, line: Int) {
        self.id = id
        self.line = line
    }
}

/// A visible annotation area in the text editor's viewport coordinates.
public struct TextEditorLineAnnotationPlacement: Equatable, Sendable {
    public let id: Int
    public let bounds: Rect

    /// A partially clipped row must not expose a Studio reference action.
    @_spi(AdaEngine)
    public let isFullyVisible: Bool
}

struct TextEditorAnnotationLayout {
    enum Row {
        case source(Int)
        case annotation(TextEditorLineAnnotation, before: Int)
    }

    var rows: [Row] = []
    var sourceRows: [Int] = []

    init(sourceLines: [Int], annotations: [TextEditorLineAnnotation]) {
        let byLine = Dictionary(grouping: annotations, by: \.line)
        var previousLine: Int?
        for (index, line) in sourceLines.enumerated() {
            if previousLine != line, let annotations = byLine[line] {
                rows.append(contentsOf: annotations.map { .annotation($0, before: index) })
            }
            sourceRows.append(rows.count)
            rows.append(.source(index))
            previousLine = line
        }
    }

    func sourceRow(at visualRow: Int, includeAnnotationRows: Bool) -> Int? {
        guard rows.indices.contains(visualRow) else {
            return nil
        }
        switch rows[visualRow] {
        case let .source(row): return row
        case let .annotation(_, row): return includeAnnotationRows ? row : nil
        }
    }
}

extension TextEditorViewNode {
    struct AnnotationViewportAnchor {
        let sourceRow: Int
        let visualRow: Int
        let offset: Point
        let text: String
    }

    func annotationViewportAnchor() -> AnnotationViewportAnchor? {
        guard let scroll = nearestScrollView(), scroll.contentOffset.y > 0 else {
            return nil
        }
        let rowHeight = max(1, lineHeight(for: resolvedFontPointSize()))
        let row = max(0, Int(((scroll.contentOffset.y - textRect().minY) / rowHeight).rounded(.down)))
        let layout: TextEditorAnnotationLayout?
        let count: Int
        if wrapsLines {
            count = wrappedRows().count
            layout = wrappedRowsCache?.annotations
        } else {
            count = displayedLines().count
            layout = annotationLayout()
        }
        guard let source = sourceRow(atVisualRow: row, count: count, layout: layout, includeAnnotationRows: true) else {
            return nil
        }
        return .init(sourceRow: source, visualRow: visualRow(forSourceRow: source, layout: layout), offset: scroll.contentOffset, text: text)
    }

    func restoreAnnotationViewport(_ anchor: AnnotationViewportAnchor) {
        owner?.enqueueLifecycleAction { [weak self] in
            guard let self, text == anchor.text, let scroll = nearestScrollView() else {
                return
            }
            if wrapsLines { _ = wrappedRows() }
            let layout = wrapsLines ? wrappedRowsCache?.annotations : annotationLayout()
            let delta = visualRow(forSourceRow: anchor.sourceRow, layout: layout) - anchor.visualRow
            if delta != 0 {
                scroll.adjustVerticalOffset(by: Float(delta) * max(1, lineHeight(for: resolvedFontPointSize())), from: anchor.offset)
            }
        }
    }

    func annotationLayout() -> TextEditorAnnotationLayout? {
        guard let annotations = sourceInteraction?.lineAnnotations, !annotations.isEmpty else {
            return nil
        }
        if let annotationsLayoutCache {
            return annotationsLayoutCache
        }
        let layout = TextEditorAnnotationLayout(sourceLines: displayedLines(), annotations: annotations)
        annotationsLayoutCache = layout
        return layout
    }

    func sourceRow(atVisualRow row: Int, count: Int, layout: TextEditorAnnotationLayout?, includeAnnotationRows: Bool = false) -> Int? {
        if let layout {
            return layout.sourceRow(at: row, includeAnnotationRows: includeAnnotationRows)
        }
        return (0..<count).contains(row) ? row : nil
    }

    func visualRow(forSourceRow row: Int, layout: TextEditorAnnotationLayout?) -> Int {
        guard let layout, layout.sourceRows.indices.contains(row) else {
            return row
        }
        return layout.sourceRows[row]
    }

    func updateAnnotationPlacements() {
        guard let interaction = sourceInteraction,
              interaction.onLineAnnotationLayout != nil || interaction.onVisibleSourceLines != nil else { return }
        let layout: TextEditorAnnotationLayout?
        if wrapsLines {
            _ = wrappedRows()
            layout = wrappedRowsCache?.annotations
        } else {
            layout = annotationLayout()
        }
        if let report = interaction.onLineAnnotationLayout {
            let placements = layout.map(annotationPlacements) ?? []
            if placements != lastAnnotationPlacements {
                lastAnnotationPlacements = placements
                owner?.enqueueLifecycleAction { report(placements) }
            }
        }
        if let report = interaction.onVisibleSourceLines, let range = visibleSourceLines(layout: layout),
            range != lastVisibleSourceLines {
            lastVisibleSourceLines = range
            owner?.enqueueLifecycleAction { report(range) }
        }
    }

    private func visibleSourceLines(layout: TextEditorAnnotationLayout?) -> Range<Int>? {
        let viewport = viewportChromeRect()
        let content = textRect()
        let height = max(1, lineHeight(for: resolvedFontPointSize()))
        let displayed = displayedLines()
        let wrapped = wrapsLines ? wrappedRows() : nil
        let count = wrapped?.count ?? displayed.count
        let last = (layout?.rows.count ?? count) - 1
        guard last >= 0, viewport.height > 0 else {
            return nil
        }
        let firstRow = min(last, max(0, Int(((viewport.minY - content.minY) / height).rounded(.down))))
        let lastRow = min(last, max(firstRow, Int(((viewport.maxY - content.minY) / height).rounded(.down))))
        guard let first = sourceRow(atVisualRow: firstRow, count: count, layout: layout, includeAnnotationRows: true),
            let end = sourceRow(atVisualRow: lastRow, count: count, layout: layout, includeAnnotationRows: true) else { return nil }
        return (wrapped?[first].sourceLine ?? displayed[first])..<(1 + (wrapped?[end].sourceLine ?? displayed[end]))
    }

    private func annotationPlacements(in layout: TextEditorAnnotationLayout) -> [TextEditorLineAnnotationPlacement] {
        let viewport = viewportChromeRect()
        let content = textRect()
        let pointSize = resolvedFontPointSize()
        let height = max(1, lineHeight(for: pointSize))
        let first = min(layout.rows.count, max(0, Int(((viewport.minY - content.minY) / height).rounded(.down))))
        let end = max(first, min(layout.rows.count, Int(((viewport.maxY - content.minY) / height).rounded(.up))))
        let lines = lines()
        let font = resolvedFontForRendering()
        return (first..<end).compactMap { row in
            guard case let .annotation(annotation, _) = layout.rows[row], lines.indices.contains(annotation.line) else {
                return nil
            }
            let line = lines[annotation.line].text
            let indentation = line.prefix(while: \.isWhitespace).count
            let sourceX = content.minX + caretXOffset(forColumn: indentation, in: line, font: font, pointSize: pointSize)
            let x = max(sourceX, showsLineNumbers ? gutterViewportRect().maxX : viewport.minX)
            guard x < viewport.maxX else {
                return nil
            }
            let y = content.minY + Float(row) * height - viewport.minY
            return TextEditorLineAnnotationPlacement(
                id: annotation.id,
                bounds: Rect(x: x - viewport.minX, y: y, width: viewport.maxX - x, height: height),
                isFullyVisible: y >= 0 && y + height <= viewport.height
            )
        }
    }
}
