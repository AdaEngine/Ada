//
//  TextEditorViewNode+Editing.swift
//  AdaEngine
//
//  Created by Codex on 18.05.2026.
//

import AdaInput
import Math

extension TextEditorViewNode {
    var hasSelection: Bool {
        self.selectionAnchor != self.selectionHead
    }

    var caretOffset: Int {
        self.selectionHead
    }

    var selectionRange: Range<Int> {
        min(self.selectionAnchor, self.selectionHead)..<max(self.selectionAnchor, self.selectionHead)
    }

    func handleShortcut(_ event: KeyEvent) -> Bool {
        let hasMainModifier = event.modifiers.contains(.main) || event.modifiers.contains(.control)
        guard hasMainModifier else {
            return false
        }

        switch event.keyCode {
        case .a:
            self.selectAll()
            return true
        case .c:
            self.copySelection()
            return true
        case .l:
            guard self.hasSelection, let onChatSelection = self.sourceInteraction?.onChatSelection else {
                return false
            }
            onChatSelection(self.selectedSourceRange(), self.selectedText())
            return true
        case .x:
            self.cutSelection()
            return true
        case .v:
            self.pasteText()
            return true
        case .z:
            if event.modifiers.contains(.shift) {
                self.redo()
            } else {
                self.undo()
            }
            return true
        case .y:
            self.redo()
            return true
        default:
            return false
        }
    }

    func moveCaretHorizontally(delta: Int, extendSelection: Bool) {
        let characterCount = self.textCharacterCount

        if extendSelection {
            self.selectionHead = max(0, min(characterCount, self.caretOffset + delta))
        } else if self.hasSelection {
            self.setSelection(to: delta < 0 ? self.selectionRange.lowerBound : self.selectionRange.upperBound)
        } else {
            self.setSelection(to: max(0, min(characterCount, self.caretOffset + delta)))
        }

        self.preferredColumn = nil
        self.finishCaretMove()
    }

    func moveCaretByWordBoundary(direction: Int, extendSelection: Bool) {
        if !extendSelection, self.hasSelection {
            self.setSelection(to: direction < 0 ? self.selectionRange.lowerBound : self.selectionRange.upperBound)
            self.preferredColumn = nil
            self.finishCaretMove()
            return
        }

        let targetOffset =
            direction < 0
            ? self.wordBoundaryBefore(offset: self.caretOffset)
            : self.wordBoundaryAfter(offset: self.caretOffset)

        if extendSelection {
            self.selectionHead = targetOffset
        } else {
            self.setSelection(to: targetOffset)
        }

        self.preferredColumn = nil
        self.finishCaretMove()
    }

    func moveCaretVertically(delta: Int, extendSelection: Bool) {
        if wrapsLines {
            moveWrappedCaretVertically(delta: delta, extendSelection: extendSelection)
            return
        }
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        let displayed = self.displayedLines()
        let targetRow = max(0, min(displayed.count - 1, self.displayRow(forLine: position.line) + delta))
        let targetLine = displayed[targetRow]
        let targetColumn = min(self.preferredColumn ?? position.column, lines[targetLine].text.count)
        self.preferredColumn = self.preferredColumn ?? position.column
        self.moveCaret(to: self.offset(line: targetLine, column: targetColumn, lines: lines), extendSelection: extendSelection)
    }

    func moveCaretByPage(delta: Int, extendSelection: Bool) {
        let pointSize = self.resolvedFontPointSize()
        let lineHeight = self.lineHeight(for: pointSize)
        let visibleLineCount = max(1, Int(self.textContentRect().height / max(1, lineHeight)))
        self.moveCaretVertically(delta: delta * visibleLineCount, extendSelection: extendSelection)
    }

    func moveCaretToLineStart(extendSelection: Bool) {
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        self.moveCaret(to: lines[position.line].startOffset, extendSelection: extendSelection)
        self.preferredColumn = nil
    }

    func moveCaretToDocumentStart(extendSelection: Bool) {
        self.moveCaret(to: 0, extendSelection: extendSelection)
        self.preferredColumn = nil
    }

    func moveCaretToLineEnd(extendSelection: Bool) {
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        let line = lines[position.line]
        self.moveCaret(to: line.startOffset + line.text.count, extendSelection: extendSelection)
        self.preferredColumn = nil
    }

    func moveCaret(to offset: Int, extendSelection: Bool) {
        if extendSelection {
            self.selectionHead = max(0, min(offset, self.textCharacterCount))
        } else {
            self.setSelection(to: offset)
        }
        self.finishCaretMove()
    }

    func finishCaretMove() {
        self.clampSelectionToBounds()
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func insertText(_ rawText: String) {
        let inserted = Self.normalizeInputText(plainInlineText(rawText))
        guard !inserted.isEmpty else {
            return
        }

        if inserted == "}", self.foldingStyle == .braces, self.insertClosingBrace() {
            return
        }
        self.replaceSelection(with: inserted)
    }

    private func insertClosingBrace() -> Bool {
        guard !self.hasSelection else { return false }
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        guard lines.indices.contains(position.line) else { return false }
        let line = lines[position.line]
        let prefix = line.text.prefix(position.column)
        guard prefix.allSatisfy({ $0 == " " || $0 == "\t" }) else { return false }

        var indentation = String(prefix)
        if indentation.hasSuffix("\t") {
            indentation.removeLast()
        } else {
            let spaces = indentation.reversed().prefix { $0 == " " }.count
            indentation.removeLast(min(4, spaces))
        }
        let replacement = indentation + "}"
        self.performEdit { [self] in
            var newText = self.text
            newText.replaceSubrange(self.index(forOffset: line.startOffset)..<self.index(forOffset: self.caretOffset), with: replacement)
            self.text = newText
            self.invalidateTextCaches()
            self.setSelection(to: line.startOffset + replacement.count)
            return true
        }
        return true
    }

    func insertNewlineWithIndentation() {
        let insertionOffset = self.selectionRange.lowerBound
        let lines = self.lines()
        let position = self.position(forOffset: insertionOffset, lines: lines)
        guard lines.indices.contains(position.line) else {
            self.replaceSelection(with: "\n")
            return
        }

        let lineText = lines[position.line].text
        let prefixEnd = lineText.index(
            lineText.startIndex,
            offsetBy: min(max(0, position.column), lineText.count)
        )
        let prefix = lineText[..<prefixEnd]
        var indentation = String(prefix
            .prefix { character in
                character == " " || character == "\t"
            })
        if self.foldingStyle == .braces, prefix.last(where: { !$0.isWhitespace }) == "{" {
            indentation += indentation.contains("\t") ? "\t" : "    "
        }
        self.replaceSelection(with: "\n" + indentation)
    }

    func replaceSelection(with insertedText: String, in requestedRange: Range<Int>? = nil) {
        self.performEdit { [self] in
            let range = requestedRange ?? self.selectionRange
            let start = self.index(forOffset: range.lowerBound)
            let end = self.index(forOffset: range.upperBound)
            let insertionEnd = sourceInteraction?.inlineItems.isEmpty == false
                ? self.text[..<start].utf16.count + insertedText.utf16.count
                : nil

            var newText = self.text
            newText.replaceSubrange(start..<end, with: insertedText)
            guard newText != self.text || !range.isEmpty else {
                return false
            }

            self.text = newText
            self.invalidateTextCaches()
            let newOffset = insertionEnd.map { caretOffset(in: newText, afterUTF16Offset: $0) } ?? range.lowerBound + insertedText.count
            self.selectionAnchor = newOffset
            self.selectionHead = newOffset
            return true
        }
    }

    private func caretOffset(in value: String, afterUTF16Offset target: Int) -> Int {
        var units = 0
        var characters = 0
        for character in value {
            if units >= target { break }
            units += String(character).utf16.count
            characters += 1
        }
        return characters
    }

    func deleteBackward() {
        if self.hasSelection {
            self.replaceSelection(with: "")
            return
        }

        guard self.caretOffset > 0 else {
            return
        }
        if self.removeInlineItem(at: self.caretOffset - 1) {
            return
        }

        self.performEdit { [self] in
            let removeFrom = self.index(forOffset: self.caretOffset - 1)
            let removeTo = self.index(forOffset: self.caretOffset)
            var newText = self.text
            newText.removeSubrange(removeFrom..<removeTo)
            guard newText != self.text else {
                return false
            }

            self.text = newText
            self.invalidateTextCaches()
            let newOffset = self.caretOffset - 1
            self.selectionAnchor = newOffset
            self.selectionHead = newOffset
            return true
        }
    }

    func deleteForward() {
        if self.hasSelection {
            self.replaceSelection(with: "")
            return
        }

        guard self.caretOffset < self.textCharacterCount else {
            return
        }
        if self.removeInlineItem(at: self.caretOffset) {
            return
        }

        self.performEdit { [self] in
            let removeFrom = self.index(forOffset: self.caretOffset)
            let removeTo = self.index(forOffset: self.caretOffset + 1)
            var newText = self.text
            newText.removeSubrange(removeFrom..<removeTo)
            guard newText != self.text else {
                return false
            }

            self.text = newText
            self.invalidateTextCaches()
            self.selectionAnchor = self.caretOffset
            self.selectionHead = self.caretOffset
            return true
        }
    }

    func selectAll() {
        self.selectionAnchor = 0
        self.selectionHead = self.textCharacterCount
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func copySelection() {
        guard self.hasSelection else {
            return
        }
        UIClipboard.setString(plainInlineText(self.selectedText()))
    }

    func cutSelection() {
        guard environment.textEditorIsEditable, self.hasSelection else {
            return
        }
        self.copySelection()
        self.replaceSelection(with: "")
    }

    func pasteText() {
        guard environment.textEditorIsEditable else { return }
        if environment.textEditorPasteHandler?() == true {
            return
        }
        guard let pasted = UIClipboard.getString(), !pasted.isEmpty else {
            return
        }
        self.insertText(pasted)
    }

    func undo() {
        guard environment.textEditorIsEditable else { return }
        guard let previous = self.undoStack.popLast() else {
            return
        }

        let current = self.snapshot()
        self.redoStack.append(current)
        self.restore(previous)
    }

    func redo() {
        guard environment.textEditorIsEditable else { return }
        guard let next = self.redoStack.popLast() else {
            return
        }

        let current = self.snapshot()
        self.undoStack.append(current)
        self.restore(next)
    }

    func performEdit(_ block: () -> Bool) {
        guard environment.textEditorIsEditable else { return }
        let previous = self.snapshot()
        guard block() else {
            return
        }

        rememberUndoSnapshot(previous)
        self.redoStack.removeAll(keepingCapacity: true)

        self.preferredColumn = nil
        self.clampSelectionToBounds()
        self.syncBinding()
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func rememberUndoSnapshot(_ previous: Snapshot) {
        guard self.undoStack.last != previous else {
            return
        }
        self.undoStack.append(previous)
        if self.undoStack.count > Constants.maxUndoDepth {
            self.undoStack.removeFirst()
        }
    }

    func restore(_ snapshot: Snapshot) {
        self.text = snapshot.text
        self.invalidateTextCaches()
        self.selectionAnchor = snapshot.selectionAnchor
        self.selectionHead = snapshot.selectionHead
        self.preferredColumn = nil
        self.clampSelectionToBounds()
        self.syncBinding()
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func snapshot() -> Snapshot {
        Snapshot(text: self.text, selectionAnchor: self.selectionAnchor, selectionHead: self.selectionHead)
    }

    func selectedText() -> String {
        let range = self.selectionRange
        let start = self.index(forOffset: range.lowerBound)
        let end = self.index(forOffset: range.upperBound)
        return String(self.text[start..<end])
    }

    func selectedSourceRange() -> TextEditorSourceRange {
        let lines = self.lines()
        let range = self.selectionRange
        let start = self.position(forOffset: range.lowerBound, lines: lines)
        let end = self.position(forOffset: range.upperBound, lines: lines)
        return TextEditorSourceRange(
            start: TextEditorSourcePosition(line: start.line, column: start.column),
            end: TextEditorSourcePosition(line: end.line, column: end.column)
        )
    }

    func syncBinding() {
        if self.textBinding.wrappedValue != self.text {
            self.textBinding.wrappedValue = self.text
        }
    }

    func clampSelectionToBounds() {
        let upperBound = self.textCharacterCount
        self.selectionAnchor = max(0, min(self.selectionAnchor, upperBound))
        self.selectionHead = max(0, min(self.selectionHead, upperBound))
    }

    func setSelection(to offset: Int) {
        let clamped = max(0, min(offset, self.textCharacterCount))
        self.selectionAnchor = clamped
        self.selectionHead = clamped
    }

    func index(forOffset offset: Int) -> String.Index {
        let lines = self.lines()
        let clamped = max(0, min(offset, self.textCharacterCount))
        let line = lines[self.lineIndex(containingOffset: clamped, lines: lines)]
        guard let lineStart = line.startIndex else {
            return self.text.index(self.text.startIndex, offsetBy: clamped)
        }
        return self.text.index(lineStart, offsetBy: clamped - line.startOffset)
    }
}
