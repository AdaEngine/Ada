//
//  TextEditorViewNode+Navigation.swift
//  AdaEngine
//
//  Created by Codex on 18.05.2026.
//

import AdaUtils
import Foundation
import Math

extension TextEditorViewNode {
    func lines() -> [LineInfo] {
        if let lineCache {
            return lineCache
        }

        // Split once per text revision. Each line records its character length and string index so
        // offset conversions do not rescan the whole document on every keystroke or frame.
        var result: [LineInfo] = []
        var startOffset = 0
        var lineStart = self.text.startIndex
        for line in self.text.split(separator: "\n", omittingEmptySubsequences: false) {
            let info = LineInfo(text: String(line), startOffset: startOffset, startIndex: lineStart)
            result.append(info)
            startOffset += info.length + 1
            lineStart = line.endIndex < self.text.endIndex ? self.text.index(after: line.endIndex) : self.text.endIndex
        }
        if result.isEmpty {
            result.append(LineInfo(text: "", startOffset: 0, startIndex: self.text.startIndex))
        }
        self.lineCache = result
        self.lineCacheBuilds += 1
        return result
    }

    /// Character count of the whole text, derived from the cached line table.
    var textCharacterCount: Int {
        guard let last = self.lines().last else {
            return 0
        }
        return last.startOffset + last.length
    }

    func invalidateTextCaches() {
        self.lineCache = nil
        self.wrappedRowsCache = nil
        self.textLayoutCache.removeAll(keepingCapacity: true)
        self.foldRangesCache = nil
        self.displayedLinesCache = nil
        self.annotationsLayoutCache = nil
        self.collapsedFoldLines.removeAll()
        self.cachedOccurrenceSelectionRange = nil
        self.cachedOccurrenceWord = nil
        self.cachedOccurrencesByLine.removeAll(keepingCapacity: true)
        self.markNeedsLayout()
    }

    /// Index of the line containing `offset`; line ends belong to their line, as before.
    func lineIndex(containingOffset offset: Int, lines: [LineInfo]) -> Int {
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if lines[middle].startOffset <= offset {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return max(0, lower - 1)
    }

    func position(forOffset offset: Int, lines: [LineInfo]) -> TextPosition {
        guard !lines.isEmpty else {
            return TextPosition(line: 0, column: 0)
        }
        let last = lines[lines.count - 1]
        let clamped = max(0, min(offset, last.startOffset + last.length))
        let index = self.lineIndex(containingOffset: clamped, lines: lines)
        let line = lines[index]
        return TextPosition(line: index, column: min(clamped - line.startOffset, line.length))
    }

    func offset(line: Int, column: Int, lines: [LineInfo]) -> Int {
        guard !lines.isEmpty else {
            return 0
        }

        let lineIndex = max(0, min(line, lines.count - 1))
        return lines[lineIndex].startOffset + max(0, min(column, lines[lineIndex].length))
    }

    func closestOffset(to point: Point) -> Int {
        if wrapsLines {
            return closestWrappedOffset(to: point)
        }
        let lines = self.lines()
        let textRect = self.textRect()
        let pointSize = self.resolvedFontPointSize()
        let lineHeight = self.lineHeight(for: pointSize)
        let font = self.resolvedFontForRendering()

        let y = max(0, point.y - textRect.origin.y)
        let x = max(0, point.x - textRect.origin.x)
        let count = displayedLines().count
        let layout = annotationLayout()
        let visualCount = layout?.rows.count ?? count
        let visualIndex = min(max(0, visualCount - 1), Int(y / max(1, lineHeight)))
        let textRow = sourceRow(atVisualRow: visualIndex, count: count, layout: layout, includeAnnotationRows: true) ?? 0
        let line = self.sourceLine(atDisplayRow: textRow)
        let column = self.closestColumn(toX: x, in: lines[line].text, font: font, pointSize: pointSize)
        return self.offset(line: line, column: column, lines: lines)
    }

    func sourcePosition(at point: Point) -> TextEditorSourcePosition {
        let lines = self.lines()
        let offset = self.closestOffset(to: point)
        let position = self.position(forOffset: offset, lines: lines)
        return TextEditorSourcePosition(line: position.line, column: position.column)
    }

    func offset(for sourcePosition: TextEditorSourcePosition) -> Int {
        self.offset(line: sourcePosition.line, column: sourcePosition.column, lines: self.lines())
    }

    func rangeOffsets(for sourceRange: TextEditorSourceRange) -> Range<Int> {
        let start = self.offset(for: sourceRange.start)
        let end = self.offset(for: sourceRange.end)
        return min(start, end)..<max(start, end)
    }

    func wordBoundaryBefore(offset: Int) -> Int {
        let characters = Array(self.text)
        var index = max(0, min(offset, characters.count))
        guard index > 0 else {
            return 0
        }

        while index > 0, !Self.isWordCharacter(characters[index - 1]) {
            index -= 1
        }

        while index > 0, Self.isWordCharacter(characters[index - 1]) {
            index -= 1
        }

        return index
    }

    func wordBoundaryAfter(offset: Int) -> Int {
        let characters = Array(self.text)
        let count = characters.count
        var index = max(0, min(offset, count))
        guard index < count else {
            return count
        }

        while index < count, !Self.isWordCharacter(characters[index]) {
            index += 1
        }

        while index < count, Self.isWordCharacter(characters[index]) {
            index += 1
        }

        return index
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        var hasScalars = false
        for scalar in character.unicodeScalars {
            hasScalars = true
            if scalar == "_" {
                continue
            }

            if !CharacterSet.alphanumerics.contains(scalar) {
                return false
            }
        }

        return hasScalars
    }

    func ensureCaretVisibleIfNeeded() {
        self.revealCaretLineIfNeeded()
        let caretRect = self.caretRect()
        let padding = EdgeInsets(
            top: Constants.caretScrollPadding,
            leading: Constants.caretScrollPadding,
            bottom: Constants.caretScrollPadding,
            trailing: Constants.caretScrollPadding
        )

        _ = self.nearestScrollView()?.scrollToVisibleRect(caretRect, in: self, padding: padding)
    }

    func caretRect() -> Rect {
        if wrapsLines {
            return wrappedCaretRect()
        }
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        let pointSize = self.resolvedFontPointSize()
        let lineHeight = self.lineHeight(for: pointSize)
        let font = self.resolvedFontForRendering()
        let textRect = self.textRect()
        let lineText = lines.indices.contains(position.line) ? lines[position.line].text : ""
        return Rect(
            x: textRect.minX + self.caretXOffset(forColumn: position.column, in: lineText, font: font, pointSize: pointSize),
            y: textRect.minY + Float(visualRow(forSourceRow: displayRow(forLine: position.line), layout: annotationLayout())) * lineHeight,
            width: Constants.caretLineWidth,
            height: lineHeight
        )
    }

    func caretViewportRect() -> Rect {
        let caretRect = self.caretRect()
        let contentOffset = self.nearestScrollView()?.contentOffset ?? .zero
        return Rect(
            x: caretRect.minX - contentOffset.x,
            y: caretRect.minY - contentOffset.y,
            width: caretRect.width,
            height: caretRect.height
        )
    }

    func visibleLineRange(lineHeight: Float, viewportHeight: Float) -> Range<Int> {
        let displayedCount = annotationLayout()?.rows.count ?? displayedLines().count
        let scrollY = self.nearestScrollView()?.contentOffset.y ?? 0
        let firstLine = max(0, Int(max(0, scrollY - self.textContentRect().minY) / max(1, lineHeight)))
        let visibleCount = max(1, Int((viewportHeight / max(1, lineHeight)).rounded(.up)) + 2)
        let lowerBound = min(displayedCount, firstLine)
        return lowerBound..<min(displayedCount, lowerBound + visibleCount)
    }

    func isTap(at position: Point, start: Point?) -> Bool {
        guard let start else {
            return false
        }

        let dx = position.x - start.x
        let dy = position.y - start.y
        return dx * dx + dy * dy <= Constants.tapMovementToleranceSquared
    }

    func handleTapCompletion(at position: Point, time: AdaUtils.TimeInterval, caretOffset: Int) {
        if self.isDoubleTap(at: position, time: time) {
            self.selectWord(at: caretOffset)
            self.clearTapCandidate()
        } else {
            self.storeTapCandidate(at: position, time: time)
        }
    }

    func isDoubleTap(at position: Point, time: AdaUtils.TimeInterval) -> Bool {
        guard let lastTapTime, let lastTapPosition else {
            return false
        }

        let deltaTime = time - lastTapTime
        guard deltaTime >= 0, deltaTime <= Constants.doubleTapMaxInterval else {
            return false
        }

        let dx = position.x - lastTapPosition.x
        let dy = position.y - lastTapPosition.y
        return dx * dx + dy * dy <= Constants.doubleTapMovementToleranceSquared
    }

    func storeTapCandidate(at position: Point, time: AdaUtils.TimeInterval) {
        self.lastTapPosition = position
        self.lastTapTime = time
    }

    func clearTapCandidate() {
        self.lastTapPosition = nil
        self.lastTapTime = nil
    }

    func selectWord(at offset: Int) {
        let range = self.wordRange(at: offset)
        if range.isEmpty {
            self.setSelection(to: offset)
        } else {
            self.selectionAnchor = range.lowerBound
            self.selectionHead = range.upperBound
        }
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func wordRange(at offset: Int) -> Range<Int> {
        let characters = Array(self.text)
        let count = characters.count
        guard count > 0 else {
            let clamped = max(0, min(offset, count))
            return clamped..<clamped
        }

        let clamped = max(0, min(offset, count))
        var index = clamped
        if index == count {
            index = count - 1
        }

        if !Self.isWordCharacter(characters[index]) {
            if index > 0, Self.isWordCharacter(characters[index - 1]) {
                index -= 1
            } else {
                return clamped..<clamped
            }
        }

        var start = index
        var end = index + 1
        while start > 0, Self.isWordCharacter(characters[start - 1]) {
            start -= 1
        }

        while end < count, Self.isWordCharacter(characters[end]) {
            end += 1
        }

        return start..<end
    }

    func nearestScrollView() -> ScrollViewNode? {
        var current = self.parent
        while let node = current {
            if let scrollView = node as? ScrollViewNode {
                return scrollView
            }
            current = node.parent
        }

        return nil
    }
}
