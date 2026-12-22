import AdaInput

extension TextEditorViewNode {
    /// Native editing state belongs to this caret and document version. Restarting
    /// the host discards its old Editable and invalidates queued connection replies.
    func invalidateInputComposition() {
        guard !isApplyingInputComposition else {
            return
        }
        var shouldRestart = hasNativeInputSession
        #if os(Android)
        shouldRestart = shouldRestart || isFocused
        #endif
        if shouldRestart { restartInputComposition() }
    }

    func restartInputComposition() {
        nativeInputSession?.invalidate()
        nativeInputSession = nil
        inputComposition = TextInputComposition()
        hasNativeInputSession = false
        if let sharedComposition {
            self.sharedComposition = nil
            restoreSharedCompositionBase(sharedComposition.base)
        }
        if isFocused { owner?.window?.windowManager.textInputFocusDidChange(true) }
    }

    func applyInputComposition(_ event: TextInputEvent) {
        isApplyingInputComposition = true
        defer { isApplyingInputComposition = false }
        hasNativeInputSession = true
        nativeInputSession = event.session
        let sharesEdits = sourceInteraction?.onEditText != nil
        let edit = inputComposition.apply(
            event,
            text: text,
            selectionAnchor: selectionAnchor,
            selectionHead: selectionHead,
            insertedText: Self.normalizeInputText(event.text),
            recordsReplacements: sharesEdits
        )
        let beginsComposition = event.action == .setComposingText || event.action == .setComposingRegion
        if sharesEdits, sharedComposition != nil || beginsComposition {
            if sharedComposition == nil {
                sharedComposition = TextEditorSharedComposition(base: snapshot())
            }
            sharedComposition?.apply(edit.replacements)
            _ = applyCompositionEdit(edit)
            if event.action == .commitText || event.action == .finishComposingText {
                finishSharedComposition()
            }
            ensureCaretVisibleIfNeeded()
            requestDisplay()
        } else {
            performEdit(changes: edit.replacements) {
                applyCompositionEdit(edit)
            }
        }
    }

    func finishSharedComposition() {
        guard let sharedComposition else {
            return
        }
        self.sharedComposition = nil
        let replacements = sharedComposition.replacements
        guard !replacements.isEmpty else {
            return
        }
        switch sourceInteraction?.onEditText?(sharedComposition.base.text, replacements) {
        case true:
            break
        case false:
            restoreSharedCompositionBase(sharedComposition.base)
        case nil:
            rememberUndoSnapshot(sharedComposition.base)
            redoStack.removeAll(keepingCapacity: true)
            syncBinding()
        }
    }

    private func restoreSharedCompositionBase(_ base: Snapshot) {
        let wasApplyingInputComposition = isApplyingInputComposition
        isApplyingInputComposition = true
        defer { isApplyingInputComposition = wasApplyingInputComposition }
        let observed = Self.normalizeInputText(textBinding.wrappedValue)
        applySnapshot(.init(text: observed, selectionAnchor: base.selectionAnchor, selectionHead: base.selectionHead))
    }

    private func applyCompositionEdit(_ edit: TextInputComposition.Edit) -> Bool {
        let changed = !text.utf8.elementsEqual(edit.text.utf8) || selectionAnchor != edit.anchor || selectionHead != edit.head
        text = edit.text
        invalidateTextCaches()
        selectionAnchor = edit.anchor
        selectionHead = edit.head
        return changed
    }
}

/// Retains the exact origins of marked input while the native IME rewrites it.
/// A small piece list keeps the original UTF-16 ranges for the final commit.
struct TextEditorSharedComposition {
    private enum Piece {
        case original(Range<Int>)
        case inserted([UInt16])

        var count: Int {
            switch self {
            case .original(let range): range.count
            case .inserted(let units): units.count
            }
        }

        func slice(_ range: Range<Int>) -> Self {
            switch self {
            case .original(let source):
                return .original((source.lowerBound + range.lowerBound)..<(source.lowerBound + range.upperBound))
            case .inserted(let units):
                return .inserted(Array(units[range]))
            }
        }
    }

    let base: TextEditorViewNode.Snapshot
    private let originalLength: Int
    private var pieces: [Piece]

    init(base: TextEditorViewNode.Snapshot) {
        self.base = base
        originalLength = base.text.utf16.count
        pieces = originalLength == 0 ? [] : [.original(0..<originalLength)]
    }

    mutating func apply(_ replacements: [TextEditorReplacement]) {
        for replacement in replacements.reversed() {
            let length = pieces.reduce(0) { $0 + $1.count }
            let before = slice(0..<replacement.range.lowerBound)
            let after = slice(replacement.range.upperBound..<length)
            let added: [Piece] = replacement.text.isEmpty ? [] : [.inserted(Array(replacement.text.utf16))]
            pieces = before + added + after
        }
    }

    private func slice(_ range: Range<Int>) -> [Piece] {
        var offset = 0
        var selected: [Piece] = []
        for piece in pieces {
            let start = max(range.lowerBound - offset, 0)
            let end = min(range.upperBound - offset, piece.count)
            if start < end {
                selected.append(piece.slice(start..<end))
            }
            offset += piece.count
            if offset >= range.upperBound { break }
        }
        return selected
    }

    var replacements: [TextEditorReplacement] {
        var changes: [TextEditorReplacement] = []
        var start = 0
        var inserted: [UInt16] = []
        for piece in pieces {
            switch piece {
            case .inserted(let units):
                inserted.append(contentsOf: units)
            case .original(let range):
                appendReplacement(through: range.lowerBound)
                start = range.upperBound
            }
        }
        appendReplacement(through: originalLength)
        return changes

        func appendReplacement(through end: Int) {
            if start < end || !inserted.isEmpty {
                changes.append(.init(range: start..<end, text: String(decoding: inserted, as: UTF16.self)))
                inserted.removeAll(keepingCapacity: true)
            }
        }
    }
}
