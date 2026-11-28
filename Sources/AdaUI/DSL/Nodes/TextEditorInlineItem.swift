import AdaInput
import AdaText
import AdaUtils
import Math

/// A single caret stop drawn as a labeled attachment in a wrapping editor.
public struct TextEditorInlineItem: Equatable {
    public var title: String
    public var icon: String
    public var iconFont: Font
    public var background: Color
    public var border: Color
    public var accent: Color

    public init(title: String, icon: String, iconFont: Font, background: Color, border: Color, accent: Color) {
        self.title = title
        self.icon = icon
        self.iconFont = iconFont
        self.background = background
        self.border = border
        self.accent = accent
    }

    /// Adjacent Unicode marks can become part of the same grapheme as a private-use marker.
    public static func marker(in character: Character, matches: (Character) -> Bool) -> Character? {
        if matches(character) {
            return character
        }
        for scalar in character.unicodeScalars where scalar.properties.generalCategory == .privateUse {
            let marker = Character(scalar)
            if matches(marker) {
                return marker
            }
        }
        return nil
    }

    /// Replaces the marker while preserving any other scalars in its grapheme.
    public static func substituting(_ marker: Character, in character: Character, with label: String) -> String {
        if character == marker {
            return label
        }
        var text = ""
        for scalar in character.unicodeScalars {
            if Character(scalar) == marker {
                text.append(contentsOf: label)
            } else {
                text.unicodeScalars.append(scalar)
            }
        }
        return text
    }
}

extension TextEditorViewNode {
    struct InlinePlacement {
        let offset: Int
        let item: TextEditorInlineItem
        let x: Float
        let width: Float
    }

    struct InlineLine {
        var stops: [Float] = [0]
        var placements: [InlinePlacement] = []

        func xOffset(for column: Int) -> Float {
            stops[max(0, min(column, stops.count - 1))]
        }

        func closestColumn(to x: Float) -> Int {
            for index in 0..<(stops.count - 1) where x < (stops[index] + stops[index + 1]) * 0.5 {
                return index
            }
            return stops.count - 1
        }
    }

    func inlineLine(_ value: String, font: Font?, pointSize: Float, maximumWidth: Float) -> InlineLine? {
        guard sourceInteraction?.inlineItems.isEmpty == false,
              value.contains(where: { inlineItem(in: $0) != nil })
        else {
            return nil
        }
        var result = InlineLine()
        var run = ""
        var width: Float = 0
        func appendRun() {
            guard !run.isEmpty else {
                return
            }
            let layout = cachedCaretLayout(for: run, font: font, pointSize: pointSize)
            for column in 1...run.count {
                let x = layout.flatMap { $0.stops.indices.contains(column) ? $0.stops[column] : nil }
                    ?? Float(column) * characterAdvance(for: pointSize)
                result.stops.append(max(result.stops.last ?? width, width + x))
            }
            width = result.stops.last ?? width
            run = ""
        }
        for character in value {
            guard let item = inlineItem(in: character) else {
                run.append(character)
                continue
            }
            appendRun()
            let labelLayout = cachedCaretLayout(for: item.value.title, font: font, pointSize: pointSize)
            let labelWidth = labelLayout?.xOffset(forColumn: item.value.title.count) ?? Float(item.value.title.count) * characterAdvance(for: pointSize)
            let itemWidth = min(maximumWidth, labelWidth + 43)
            result.placements.append(InlinePlacement(offset: result.stops.count - 1, item: item.value, x: width, width: itemWidth))
            width += itemWidth
            result.stops.append(width)
        }
        appendRun()
        return result
    }

    func inlineMaximumWidth(for width: Float) -> Float {
        max(1, width - Constants.horizontalInset * 2 - gutterInset - Constants.caretLineWidth)
    }

    func drawInlineLine(
        _ line: InlineLine,
        row: WrappedRow,
        font: Font,
        at origin: Point,
        height: Float,
        in context: inout UIGraphicsContext
    ) {
        let characters = Array(row.line.text)
        var start = 0
        let textColor = resolvedTextColor()
        for placement in line.placements {
            let offset = placement.offset
            drawString(String(characters[start..<offset]), font: font, color: textColor, in: &context, at: Point(origin.x + line.stops[start], origin.y))
            let rect = inlineChipRect(placement, origin: origin, height: height)
            let shape = RoundedRectangleShape(cornerRadius: 3).path(in: rect)
            let selected = isFocused && selectionRange.contains(row.line.startOffset + offset)
            context.fill(shape, with: selected ? placement.item.accent.opacity(0.25) : placement.item.background)
            context.stroke(shape, with: selected ? placement.item.accent : placement.item.border, style: StrokeStyle(lineWidth: 1))
            if rect.width > 40 {
                drawString(placement.item.icon, font: placement.item.iconFont, color: placement.item.accent, in: &context, at: Point(rect.minX + 5, origin.y))
                let labelWidth = rect.width - 38
                let title = inlineLabel(placement.item.title, fits: labelWidth, font: font)
                drawString(title, font: font, color: textColor, in: &context, at: Point(rect.minX + 21, origin.y))
            }
            if rect.width >= 16 {
                drawString("\u{E5CD}", font: placement.item.iconFont, color: textColor.opacity(0.72), in: &context, at: Point(rect.maxX - 15, origin.y))
            }
            start = offset + 1
        }
        drawString(String(characters[start...]), font: font, color: textColor, in: &context, at: Point(origin.x + line.stops[start], origin.y))
    }

    private func inlineLabel(_ title: String, fits width: Float, font: Font) -> String {
        let pointSize = resolvedFontPointSize()
        guard caretXOffset(forColumn: title.count, in: title, font: font, pointSize: pointSize) > width else {
            return title
        }
        let ellipsis = "…"
        let ellipsisWidth = caretXOffset(forColumn: 1, in: ellipsis, font: font, pointSize: pointSize)
        let stops = layoutCaretStops(for: title, font: font, pointSize: pointSize) ?? []
        guard ellipsisWidth <= width else {
            return ""
        }
        let length = stops.lastIndex(where: { $0 + ellipsisWidth <= width }) ?? 0
        return String(title.prefix(length)) + ellipsis
    }

    private func inlineChipRect(_ placement: InlinePlacement, origin: Point, height: Float) -> Rect {
        Rect(x: origin.x + placement.x + 1, y: origin.y + 1, width: max(1, placement.width - 2), height: height - 2)
    }

    private func inlineChip(at point: Point) -> (offset: Int, item: TextEditorInlineItem, bounds: Rect)? {
        guard wrapsLines, sourceInteraction?.inlineItems.isEmpty == false else {
            return nil
        }
        let pointSize = resolvedFontPointSize()
        let rect = textRect()
        guard point.y >= rect.minY else {
            return nil
        }
        let height = lineHeight(for: pointSize)
        let index = Int((point.y - rect.minY) / height)
        let rows = wrappedRows()
        guard rows.indices.contains(index) else {
            return nil
        }
        let row = rows[index]
        let origin = Point(rect.minX, rect.minY + Float(index) * height)
        let line = inlineLine(row.line.text, font: resolvedFontForRendering(), pointSize: pointSize, maximumWidth: inlineMaximumWidth(for: frame.width))
        guard let placement = line?.placements.first(where: { inlineChipRect($0, origin: origin, height: height).contains(point: point) })
        else { return nil }
        return (row.line.startOffset + placement.offset, placement.item, inlineChipRect(placement, origin: origin, height: height))
    }

    private func inlineRemovalOffset(at point: Point) -> Int? {
        guard let chip = inlineChip(at: point), point.x >= chip.bounds.maxX - 17 else {
            return nil
        }
        return chip.offset
    }

    func showHoveredInlineItem(at point: Point) {
        guard let report = sourceInteraction?.onInlineItemHelp else {
            return
        }
        let chip = inlineChip(at: point)
        report(chip?.item.title, chip.map { inlineViewportBounds($0.bounds) } ?? .zero)
    }

    func showSelectedInlineItem() {
        guard let report = sourceInteraction?.onInlineItemHelp else {
            return
        }
        if selectionRange.count == 1, let character = selectedText().first, let item = inlineItem(in: character) {
            report(item.value.title, inlineViewportBounds(wrappedCaretRect()))
        } else {
            report(nil, .zero)
        }
    }

    private func inlineViewportBounds(_ bounds: Rect) -> Rect {
        let viewport = viewportChromeRect()
        return Rect(x: bounds.minX - viewport.minX, y: bounds.minY - viewport.minY, width: bounds.width, height: bounds.height)
    }

    func plainInlineText(_ raw: String) -> String {
        guard sourceInteraction?.inlineItems.isEmpty == false else {
            return raw
        }
        return raw.map { character in
            guard let item = inlineItem(in: character) else {
                return String(character)
            }
            return TextEditorInlineItem.substituting(item.marker, in: character, with: item.value.title)
        }.joined()
    }

    func inlineItem(in character: Character) -> (marker: Character, value: TextEditorInlineItem)? {
        guard let items = sourceInteraction?.inlineItems, !items.isEmpty,
              let marker = TextEditorInlineItem.marker(in: character, matches: { items[$0] != nil }),
              let item = items[marker]
        else { return nil }
        return (marker, item)
    }

    func removeInlineItem(at offset: Int) -> Bool {
        guard sourceInteraction?.inlineItems.isEmpty == false, offset >= 0, offset < textCharacterCount else {
            return false
        }
        let character = text[index(forOffset: offset)]
        guard let item = inlineItem(in: character) else {
            return false
        }
        let remainingText = TextEditorInlineItem.substituting(item.marker, in: character, with: "")
        replaceSelection(with: remainingText, in: offset..<(offset + 1))
        return true
    }

    func handleInlineRemoval(_ event: MouseEvent) -> Bool {
        guard event.button == .left, environment.textEditorIsEditable else {
            return false
        }
        if event.phase == .began {
            inlineRemovalPress = inlineRemovalOffset(at: convertPointFromRoot(event.mousePosition))
            return inlineRemovalPress != nil
        }
        guard let pressed = inlineRemovalPress else {
            return false
        }
        guard event.phase == .ended || event.phase == .cancelled else {
            return true
        }
        inlineRemovalPress = nil
        if event.phase == .ended, pressed == inlineRemovalOffset(at: convertPointFromRoot(event.mousePosition)) {
            owner?.requestFocus(for: self)
            _ = removeInlineItem(at: pressed)
            notifyCaretChange()
            resetCaretBlink()
        }
        return true
    }
}
