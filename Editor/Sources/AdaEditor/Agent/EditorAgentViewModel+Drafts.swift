@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorAgentViewModel {
    struct SessionDraft {
        var prompt: String
        var attachments: [EditorAgentAttachment]
        var codeSelection: EditorAgentCodeSelectionContext?
        var mode: EditorAgentChatMode
        var inline: EditorAgentInlineDraft
        var caretOffset: Int?
    }

    func rememberSessionDraft() {
        guard let id = activeSession?.id else {
            return
        }
        sessionDrafts[id] = SessionDraft(
            prompt: prompt,
            attachments: pendingAttachments,
            codeSelection: codeSelection,
            mode: mode,
            inline: inlineDraft,
            caretOffset: promptCaretOffset
        )
    }

    func restoreSessionDraft() {
        let draft = activeSession.flatMap { sessionDrafts[$0.id] }
        inlineDraft = draft?.inline ?? EditorAgentInlineDraft()
        promptBinding.wrappedValue = draft?.prompt ?? ""
        if let offset = draft?.caretOffset { positionPromptCaret(at: offset) }
        pendingAttachments = draft?.attachments ?? []
        codeSelection = draft?.codeSelection
        mode = draft?.mode ?? .build
    }

    var promptInsertionRange: Range<Int> {
        let offset = promptCaretOffset ?? prompt.count
        return promptSelection ?? offset..<offset
    }

    func insertTranscriptExcerpt(_ selectedText: String, sessionID: String) {
        guard activeSessionID == sessionID, selectedText.contains(where: { !$0.isWhitespace }) else {
            return
        }
        let selection = promptInsertionRange
        let start = prompt.index(prompt.startIndex, offsetBy: min(max(0, selection.lowerBound), prompt.count))
        let end = prompt.index(prompt.startIndex, offsetBy: min(max(0, selection.upperBound), prompt.count))
        let before = prompt[..<start]
        let after = prompt[end...]
        let quote = selectedText.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "> " + $0 }.joined(separator: "\n")
        let separator = before.isEmpty || before.hasSuffix("\n\n") ? "" : (before.hasSuffix("\n") ? "\n" : "\n\n")
        let insertion = separator + quote + "\n\n"
        let previous = (text: prompt, selection: selection)
        let caret = before.count + insertion.count
        prompt = before + insertion + after
        inlineEditRevision &+= 1
        inlineUndoOnMount = previous
        promptSelection = nil
        positionPromptCaret(at: caret)
        dismissCompletions()
        Task { @MainActor in
            if activeSessionID == sessionID { focusCompletionPrompt() }
        }
    }

    func insertInline(_ item: EditorAgentInlineDraft.Item, replacing range: Range<Int>? = nil) {
        let previousState = (text: prompt, selection: promptInsertionRange)
        var text = prompt
        var draft = inlineDraft
        guard let caret = draft.insert(item, replacing: range ?? promptInsertionRange, in: &text) else {
            return
        }
        inlineDraft = draft
        inlineEditRevision &+= 1
        prompt = text
        inlineUndoOnMount = previousState
        promptSelection = nil
        positionPromptCaret(at: caret)
    }

    func attachPickedFiles(_ urls: [URL], to sessionID: String?, at insertion: Range<Int>) {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            for url in urls { attachFile(at: url) }
            return
        }
        let attachments = urls.compactMap { makeFileAttachment(at: $0) }
        var next = insertion
        if activeSessionID == sessionID {
            for attachment in attachments {
                insertInline(.attachment(attachment), replacing: next)
                next = promptInsertionRange
            }
        } else if let sessionID, var draft = sessionDrafts[sessionID] {
            for attachment in attachments {
                if let offset = draft.inline.insert(.attachment(attachment), replacing: next, in: &draft.prompt) {
                    draft.caretOffset = offset
                    next = offset..<offset
                }
            }
            sessionDrafts[sessionID] = draft
        }
    }

    func updatePromptSelection(_ range: TextEditorSourceRange?, in text: String) {
        promptSelection = range.map { Self.promptOffset(at: $0.start, in: text)..<Self.promptOffset(at: $0.end, in: text) }
    }

    static func promptOffset(at position: TextEditorSourcePosition, in text: String) -> Int {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let line = min(max(position.line, 0), lines.count - 1)
        return lines.prefix(line).reduce(0) { $0 + $1.count + 1 } + min(max(position.column, 0), lines[line].count)
    }

    private func positionPromptCaret(at offset: Int) {
        let prefix = prompt.prefix(offset)
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        let caret = TextEditorSourcePosition(line: lines.count - 1, column: lines.last?.count ?? 0)
        promptCompletionFocus = TextEditorSourceRange(start: caret, end: caret)
        updatePromptCaret(caret, text: prompt)
    }
}
