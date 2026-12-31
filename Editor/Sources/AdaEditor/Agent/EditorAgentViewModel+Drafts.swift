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

    #if os(Windows) || os(Linux)
    func applyDictation(_ speech: String, to edit: EditorSpeechInsertion) {
        guard prompt.utf8.elementsEqual(edit.draft.utf8), !isSending, !isDictating else {
            return
        }
        let insertion = edit.replacing(with: speech)
        guard insertion.text != prompt else {
            return
        }
        prompt = insertion.text
        inlineEditRevision &+= 1
        inlineUndoOnMount = (edit.draft, edit.range)
        promptSelection = nil
        positionPromptCaret(at: insertion.caret)
        dismissCompletions()
    }
    #endif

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
        _ = insertInline([item], replacing: range ?? promptInsertionRange)
    }

    private func insertInline(_ items: [EditorAgentInlineDraft.Item], replacing range: Range<Int>) -> Bool {
        let previousState = (text: prompt, selection: promptInsertionRange)
        var text = prompt
        var draft = inlineDraft
        guard let caret = draft.insert(items, replacing: range, in: &text) else {
            return false
        }
        inlineDraft = draft
        inlineEditRevision &+= 1
        prompt = text
        inlineUndoOnMount = previousState
        promptSelection = nil
        positionPromptCaret(at: caret)
        return true
    }

    @discardableResult
    func attachPickedFiles(_ urls: [URL], to sessionID: String?, at insertion: Range<Int>) -> Bool {
        guard AdaEngineStyleLayoutSpec.usesCompactWorkspace else {
            let previousCount = pendingAttachments.count
            for url in urls { attachFile(at: url) }
            return pendingAttachments.count > previousCount
        }
        let items: [EditorAgentInlineDraft.Item] = urls.compactMap(makeFileAttachment(at:)).map { .attachment($0) }
        if activeSessionID == sessionID {
            return insertInline(items, replacing: insertion)
        }
        guard let sessionID, var draft = sessionDrafts[sessionID],
              let caret = draft.inline.insert(items, replacing: insertion, in: &draft.prompt)
        else { return false }
        draft.caretOffset = caret
        sessionDrafts[sessionID] = draft
        return true
    }

    func attachDroppedFiles(_ urls: [URL]) -> Bool {
        attachPickedFiles(urls.filter(EditorAgentFileDrop.isReadableFile), to: activeSessionID, at: promptInsertionRange)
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
