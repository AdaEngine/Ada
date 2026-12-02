import AdaInput

extension TextFieldViewNode {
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
        compositionStartText = nil
        hasNativeInputSession = false
        if isFocused { owner?.window?.windowManager.textInputFocusDidChange(true) }
    }

    func applyInputComposition(_ event: TextInputEvent) {
        isApplyingInputComposition = true
        defer { isApplyingInputComposition = false }
        hasNativeInputSession = true
        nativeInputSession = event.session
        let previous = text
        let edit = inputComposition.apply(
            event,
            text: text,
            selectionAnchor: selectionAnchor,
            selectionHead: selectionHead,
            insertedText: inputText(event.text)
        )
        if event.action == .setComposingText {
            if compositionStartText == nil {
                compositionStartText = previous
                compositionRemovedText = edit.deleted
            }
            compositionMarkedText = edit.inserted
        }
        performEdit {
            let changed = self.text != edit.text || self.selectionAnchor != edit.anchor || self.selectionHead != edit.head
            self.text = edit.text
            self.selectionAnchor = edit.anchor
            self.selectionHead = edit.head
            return changed
        }
        switch event.action {
        case .commitText, .finishComposingText:
            if let baseline = compositionStartText {
                compositionStartText = nil
                let inserted = event.action == .commitText ? edit.inserted : compositionMarkedText
                reportCommittedEdit(previous: baseline, inserted: inserted, deleted: compositionRemovedText)
            } else {
                reportCommittedEdit(previous: previous, inserted: edit.inserted, deleted: edit.deleted)
            }
        case .deleteSurroundingText, .deleteSurroundingTextInCodePoints:
            if let baseline = compositionStartText, let marked = inputComposition.range {
                guard !edit.deleted.isEmpty else {
                    return
                }
                var committed = Array(text.utf16)
                committed.replaceSubrange(marked, with: compositionRemovedText.utf16)
                let committedText = String(decoding: committed, as: UTF16.self)
                compositionStartText = committedText
                if committedText != baseline {
                    userEdit?(TextFieldUserEdit(text: committedText, inserted: "", deleted: edit.deleted))
                }
            } else {
                reportCommittedEdit(previous: previous, inserted: "", deleted: edit.deleted)
            }
        default: break
        }
    }

    private func reportCommittedEdit(previous: String, inserted: String, deleted: String) {
        guard previous != text, !inserted.isEmpty || !deleted.isEmpty else {
            return
        }
        userEdit?(TextFieldUserEdit(text: text, inserted: inserted, deleted: deleted))
    }
}
