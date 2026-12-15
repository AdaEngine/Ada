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
        guard !inserted.isEmpty, prepareToEditText() else {
            return
        }

        if inserted == "}", self.foldingStyle == .braces, self.insertClosingBrace() {
            return
        }
        self.replaceSelection(with: inserted)
    }

    private func insertClosingBrace() -> Bool {
        guard !self.hasSelection else {
            return false
        }
        let lines = self.lines()
        let position = self.position(forOffset: self.caretOffset, lines: lines)
        guard lines.indices.contains(position.line) else {
            return false
        }
        let line = lines[position.line]
        let prefix = line.text.prefix(position.column)
        guard prefix.allSatisfy({ $0 == " " || $0 == "\t" }) else {
            return false
        }

        var indentation = String(prefix)
        if indentation.hasSuffix("\t") {
            indentation.removeLast()
        } else {
            let spaces = indentation.reversed().prefix { $0 == " " }.count
            indentation.removeLast(min(4, spaces))
        }
        let replacement = indentation + "}"
        replaceSelection(with: replacement, in: line.startOffset..<caretOffset)
        return true
    }

    func insertNewlineWithIndentation() {
        guard prepareToEditText() else {
            return
        }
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
        let hadSharedComposition = sharedComposition != nil
        guard prepareToEditText() else {
            return
        }
        let range = hadSharedComposition ? selectionRange : (requestedRange ?? selectionRange)
        guard !range.isEmpty || !insertedText.isEmpty else {
            return
        }
        let start = index(forOffset: range.lowerBound)
        let end = index(forOffset: range.upperBound)
        let onEditText = sourceInteraction?.onEditText
        let sharedBase = onEditText.map { _ in text }
        let lower = text.utf8.distance(from: text.startIndex, to: start)
        let upper = text.utf8.distance(from: text.startIndex, to: end)
        let previous = Snapshot(
            text: String(text[start..<end]),
            selectionAnchor: selectionAnchor,
            selectionHead: selectionHead,
            replacingBytes: lower..<(lower + insertedText.utf8.count)
        )
        let caret = replaceBytes(lower..<upper, with: insertedText)
        selectionAnchor = caret
        selectionHead = caret
        let accepted = sharedBase.flatMap { base in
            let change = TextEditorReplacement(range: start.utf16Offset(in: base)..<end.utf16Offset(in: base), text: insertedText)
            return onEditText?(base, [change])
        }
        finishEdit(previous, accepted: accepted)
    }

    func deleteBackward() {
        guard prepareToEditText() else {
            return
        }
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

        replaceSelection(with: "", in: (caretOffset - 1)..<caretOffset)
    }

    func deleteForward() {
        guard prepareToEditText() else {
            return
        }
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

        replaceSelection(with: "", in: caretOffset..<(caretOffset + 1))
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
        guard prepareToEditText(), self.hasSelection else {
            return
        }
        self.copySelection()
        self.replaceSelection(with: "")
    }

    func pasteText() {
        guard prepareToEditText() else {
            return
        }
        if environment.textEditorPasteHandler?() == true {
            return
        }
        guard let pasted = UIClipboard.getString(), !pasted.isEmpty else {
            return
        }
        self.insertText(pasted)
    }

    func undo() {
        guard prepareToEditText() else {
            return
        }
        if sourceInteraction?.onUndoText?(true) == true {
            return
        }
        guard let previous = self.undoStack.popLast() else {
            return
        }

        let current = inverse(of: previous)
        self.redoStack.append(current)
        self.restore(previous)
    }

    func redo() {
        guard prepareToEditText() else {
            return
        }
        if sourceInteraction?.onUndoText?(false) == true {
            return
        }
        guard let next = self.redoStack.popLast() else {
            return
        }

        let current = inverse(of: next)
        self.undoStack.append(current)
        self.restore(next)
    }

    private func prepareToEditText() -> Bool {
        guard environment.textEditorIsEditable else {
            return false
        }
        // A byte edit must start in the shared buffer. Restarting during the
        // splice could restore the buffer and invalidate the splice's offsets.
        if sharedComposition != nil {
            restartInputComposition()
            requestDisplay()
        }
        return true
    }

    func performEdit(changes: [TextEditorReplacement], _ block: () -> Bool) {
        guard environment.textEditorIsEditable else {
            return
        }
        let previous = self.snapshot()
        guard block() else {
            return
        }

        let accepted = changes.isEmpty ? nil : sourceInteraction?.onEditText?(previous.text, changes)
        finishEdit(previous, accepted: accepted)
    }

    private func finishEdit(_ previous: Snapshot, accepted: Bool?) {
        if accepted == nil {
            rememberUndoSnapshot(previous)
            self.redoStack.removeAll(keepingCapacity: true)
        } else if accepted == false {
            applySnapshot(previous)
        }

        self.preferredColumn = nil
        self.clampSelectionToBounds()
        if accepted == nil {
            self.syncBinding()
        }
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func rememberUndoSnapshot(_ previous: Snapshot) {
        guard previous.replacingBytes != nil || self.undoStack.last != previous else {
            return
        }
        self.undoStack.append(previous)
        if self.undoStack.count > Constants.maxUndoDepth {
            self.undoStack.removeFirst()
        }
    }

    private func inverse(of change: Snapshot) -> Snapshot {
        guard let range = change.replacingBytes else {
            return snapshot()
        }
        let lower = text.utf8.index(text.startIndex, offsetBy: range.lowerBound)
        let upper = text.utf8.index(lower, offsetBy: range.count)
        return Snapshot(
            text: String(text.unicodeScalars[lower..<upper]),
            selectionAnchor: selectionAnchor,
            selectionHead: selectionHead,
            replacingBytes: range.lowerBound..<(range.lowerBound + change.text.utf8.count)
        )
    }

    func restore(_ snapshot: Snapshot) {
        self.applySnapshot(snapshot)
        self.syncBinding()
        self.ensureCaretVisibleIfNeeded()
        self.requestDisplay()
    }

    func applySnapshot(_ snapshot: Snapshot) {
        if let range = snapshot.replacingBytes {
            _ = replaceBytes(range, with: snapshot.text)
        } else {
            self.text = snapshot.text
            self.invalidateTextCaches()
        }
        self.selectionAnchor = snapshot.selectionAnchor
        self.selectionHead = snapshot.selectionHead
        self.preferredColumn = nil
        self.clampSelectionToBounds()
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
        if !self.textBinding.wrappedValue.utf8.elementsEqual(self.text.utf8) {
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
        let lineStart = text.utf8.index(text.startIndex, offsetBy: line.startByte)
        return self.text.index(lineStart, offsetBy: clamped - line.startOffset)
    }
}
