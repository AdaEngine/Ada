@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

extension EditorViewModel {
    func handleSourceHover(document: EditorTextDocument, position: EditorSourceLocation?) {
        guard let position else {
            latestSourceHoverKey = nil
            workbench.updateTextDocument(id: document.id) { document in
                document.symbolHighlights = []
                document.sourceHoverRange = nil
                document.sourceHoverDescription = nil
            }
            return
        }

        guard supportsSourceNavigation(document) else {
            return
        }

        let hoverKey = "\(document.id):\(position.line):\(position.character)"
        latestSourceHoverKey = hoverKey
        workbench.updateTextDocument(id: document.id) { document in
            document.symbolHighlights = []
            document.sourceHoverRange = nil
            document.sourceHoverDescription = nil
        }

        Task { [weak self] in
            guard let self, let fileURL = document.fileURL else {
                return
            }
            async let highlightsRequest = self.workspaceService.documentHighlights(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )
            async let hoverRequest = self.workspaceService.hover(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )
            let (highlights, hover) = await (highlightsRequest, hoverRequest)
            let hoveredRange =
                hover?.range
                ?? highlights.first(where: { highlight in
                    Self.sourceRange(highlight.range, contains: position)
                })?
                .range

            await MainActor.run {
                guard self.latestSourceHoverKey == hoverKey else {
                    return
                }

                self.workbench.updateTextDocument(id: document.id) { document in
                    document.symbolHighlights = highlights.map(\.range)
                    document.sourceHoverRange = hoveredRange
                    document.sourceHoverDescription = hover?.contents
                }
            }
        }
    }

    static func sourceRange(_ range: EditorSourceRange, contains position: EditorSourceLocation) -> Bool {
        guard position.line >= range.start.line, position.line <= range.end.line else {
            return false
        }
        if position.line == range.start.line, position.character < range.start.character {
            return false
        }
        if position.line == range.end.line, position.character >= range.end.character {
            return false
        }
        return true
    }

    func handleCompletionPosition(document: EditorTextDocument, position: EditorSourceLocation, text: String) {
        completionTask?.cancel()
        completionTask = nil
        workbench.updateTextDocument(id: document.id) { updatedDocument in
            updatedDocument.completionItems = []
            updatedDocument.completionPosition = nil
            updatedDocument.selectedCompletionIndex = 0
        }
        guard supportsCompletions(document), let fileURL = document.fileURL else {
            return
        }
        guard Self.shouldRequestAutomaticCompletion(in: text, at: position) else {
            return
        }

        requestCompletions(document: document, fileURL: fileURL, position: position, text: text, delay: .milliseconds(140))
    }

    nonisolated static func shouldRequestAutomaticCompletion(in text: String, at position: EditorSourceLocation) -> Bool {
        guard position.line >= 0, position.character > 0 else {
            return false
        }
        // Source positions use graphemes, but looking for line feeds in the
        // normalized editor buffer doesn't require constructing every line.
        let bytes = text.utf8
        var start = bytes.startIndex
        for _ in 0..<position.line {
            guard let newline = bytes[start...].firstIndex(of: 10) else {
                return false
            }
            start = bytes.index(after: newline)
        }
        let end = bytes[start...].firstIndex(of: 10) ?? bytes.endIndex
        let line = text[start..<end]
        guard let triggerIndex = line.index(start, offsetBy: position.character - 1, limitedBy: end), triggerIndex < end else {
            return false
        }
        let trigger = line[triggerIndex]
        return trigger == "." || trigger == "_" || trigger.isLetter || trigger.isNumber
    }

    func handleCompletionRequest(document: EditorTextDocument, position: EditorSourceLocation, text: String) {
        guard supportsCompletions(document), let fileURL = document.fileURL else {
            return
        }

        if case let .text(currentDocument)? = workbench.openDocuments.first(where: { $0.id == document.id }),
            !currentDocument.completionItems.isEmpty {
            completionTask?.cancel()
            completionTask = nil
            workbench.updateTextDocument(id: document.id) { updatedDocument in
                updatedDocument.completionItems = []
                updatedDocument.completionPosition = nil
                updatedDocument.selectedCompletionIndex = 0
            }
            return
        }

        completionTask?.cancel()
        completionTask = nil
        requestCompletions(document: document, fileURL: fileURL, position: position, text: text, delay: nil)
    }

    func requestCompletions(
        document: EditorTextDocument,
        fileURL: URL,
        position: EditorSourceLocation,
        text: String,
        delay: Duration?
    ) {
        completionTask = Task { [weak self] in
            if let delay {
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            }
            guard let self else {
                return
            }
            let items = await self.workspaceService.completions(
                fileURL: fileURL,
                language: document.language,
                text: text,
                position: position
            )
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                let isShared = EditorSessionController.shared.sharesHostText(path: document.relativePath, workbench: self.workbench)
                self.workbench.updateTextDocument(id: document.id) { updatedDocument in
                    let currentText = isShared ? EditorSessionSharedText.normalized(updatedDocument.content) : updatedDocument.content
                    guard currentText.utf16.elementsEqual(text.utf16) else {
                        return
                    }
                    updatedDocument.completionItems = Array(items.prefix(8))
                    updatedDocument.completionPosition = position
                    updatedDocument.selectedCompletionIndex = 0
                }
                self.completionTask = nil
            }
        }
    }

    func applyCompletion(_ item: EditorCompletionItem, to document: EditorTextDocument) {
        let session = EditorSessionController.shared
        let isShared = session.sharesHostText(path: document.relativePath, workbench: workbench)
        let text = isShared ? EditorSessionSharedText.normalized(document.content) : document.content
        guard
            let position = document.completionPosition,
            let edit = Self.applyingCompletion(item, to: text, at: position)
        else {
            return
        }

        if isShared {
            guard let current = workbench.textDocument(id: document.id),
                  current.content.utf8.elementsEqual(document.content.utf8),
                  session.replaceHostText(current, in: workbench, with: edit.text) == true else {
                return
            }
        }
        workbench.updateTextDocument(id: document.id) { updatedDocument in
            if !isShared {
                updatedDocument.content = edit.text
            }
            updatedDocument.isDirty = true
            updatedDocument.statusMessage = "Edited"
            updatedDocument.errorMessage = nil
            updatedDocument.completionItems = []
            updatedDocument.completionPosition = nil
            updatedDocument.selectedCompletionIndex = 0
            updatedDocument.activeSnippetPlaceholder = edit.placeholder
            updatedDocument.focusedRange = edit.placeholder ?? EditorSourceRange(start: edit.caret, end: edit.caret)
        }
        completionTask?.cancel()
        completionTask = nil
    }

    @discardableResult
    func moveCompletionSelection(in document: EditorTextDocument, by delta: Int) -> Bool {
        guard
            delta != 0,
            case let .text(currentDocument)? = workbench.openDocuments.first(where: { $0.id == document.id }),
            !currentDocument.completionItems.isEmpty
        else {
            return false
        }

        let lastIndex = currentDocument.completionItems.count - 1
        let currentIndex = min(max(0, currentDocument.selectedCompletionIndex), lastIndex)
        let selectedIndex = min(max(0, currentIndex + delta), lastIndex)
        workbench.updateTextDocument(id: document.id) { updatedDocument in
            updatedDocument.selectedCompletionIndex = selectedIndex
        }
        return true
    }

    @discardableResult
    func applySelectedCompletion(in document: EditorTextDocument) -> Bool {
        guard
            case let .text(currentDocument)? = workbench.openDocuments.first(where: { $0.id == document.id }),
            currentDocument.completionItems.indices.contains(currentDocument.selectedCompletionIndex)
        else {
            return false
        }

        applyCompletion(currentDocument.completionItems[currentDocument.selectedCompletionIndex], to: currentDocument)
        return true
    }

    static func applyingCompletion(
        _ item: EditorCompletionItem,
        to text: String,
        at position: EditorSourceLocation
    ) -> (text: String, caret: EditorSourceLocation, placeholder: EditorSourceRange?)? {
        let lines = text.components(separatedBy: .newlines)
        guard lines.indices.contains(position.line) else {
            return nil
        }

        let range = item.replacementRange ?? inferredCompletionRange(in: lines[position.line], at: position)
        guard
            range.start.line == range.end.line,
            lines.indices.contains(range.start.line),
            range.start.character >= 0,
            range.end.character >= range.start.character,
            range.end.character <= lines[range.start.line].count
        else {
            return nil
        }

        var updatedLines = lines
        let line = updatedLines[range.start.line]
        let start = line.index(line.startIndex, offsetBy: range.start.character)
        let end = line.index(line.startIndex, offsetBy: range.end.character)
        let indentation = String(line[..<start].prefix { $0 == " " || $0 == "\t" })
        let insertedLines = item.insertText.components(separatedBy: "\n")
        let rawInsertion = insertedLines.enumerated()
            .map { index, part in index == 0 ? part : indentation + part }
            .joined(separator: "\n")
        let snippet: (text: String, placeholder: EditorSourceRange?) = item.kind == .snippet
            ? EditorSnippetPlaceholder.render(rawInsertion, at: range.start)
            : (text: rawInsertion, placeholder: nil)
        let insertion = snippet.text
        updatedLines[range.start.line].replaceSubrange(start..<end, with: insertion)
        let renderedLines = insertion.components(separatedBy: "\n")
        let caret = EditorSourceLocation(
            line: range.start.line + renderedLines.count - 1,
            character: renderedLines.count == 1
                ? range.start.character + (renderedLines.last?.count ?? 0)
                : renderedLines.last?.count ?? 0
        )
        return (
            updatedLines.joined(separator: "\n"),
            caret,
            snippet.placeholder
        )
    }

    @discardableResult
    func acceptSnippetPlaceholder(in document: EditorTextDocument, selection: EditorSourceRange?) -> Bool {
        guard
            let current = workbench.textDocument(id: document.id),
            let placeholder = current.activeSnippetPlaceholder,
            selection == placeholder
        else {
            return false
        }
        workbench.updateTextDocument(id: document.id) { updatedDocument in
            updatedDocument.activeSnippetPlaceholder = nil
            updatedDocument.focusedRange = EditorSourceRange(start: placeholder.end, end: placeholder.end)
        }
        return true
    }

    static func inferredCompletionRange(in line: String, at position: EditorSourceLocation) -> EditorSourceRange {
        let characters = Array(line)
        var start = min(max(0, position.character), characters.count)
        while start > 0 {
            let character = characters[start - 1]
            guard character == "_" || character.isLetter || character.isNumber else {
                break
            }
            start -= 1
        }
        return EditorSourceRange(
            start: EditorSourceLocation(line: position.line, character: start),
            end: position
        )
    }

    func receiveSourceDiagnostics(_ diagnostics: [EditorDiagnostic], uri: String) {
        let publishedPath = URL(string: uri)?.path.removingPercentEncoding ?? uri
        let affectedPaths = Set(diagnostics.map(\.filePath) + [publishedPath])

        let firstAffectedIndex = problems.firstIndex { diagnostic in
            diagnostic.isLanguageServiceDiagnostic && affectedPaths.contains(diagnostic.filePath)
        }
        var updatedProblems = problems
        updatedProblems.removeAll { diagnostic in
            diagnostic.isLanguageServiceDiagnostic && affectedPaths.contains(diagnostic.filePath)
        }
        let insertionIndex = min(firstAffectedIndex ?? updatedProblems.endIndex, updatedProblems.endIndex)
        updatedProblems.insert(contentsOf: diagnostics, at: insertionIndex)
        if updatedProblems != problems {
            problems = updatedProblems
        }
        synchronizeOpenDocumentDiagnostics()
        showProblemsIfNeeded()
    }

    func replaceBuildDiagnostics(with diagnostics: [EditorDiagnostic]) {
        problems = Self.replacingBuildDiagnostics(in: problems, with: diagnostics)
        synchronizeOpenDocumentDiagnostics()
    }

    func synchronizeOpenDocumentDiagnostics() {
        for document in workbench.openDocuments {
            guard
                case let .text(textDocument) = document,
                let absolutePath = textDocument.absolutePath
            else {
                continue
            }
            let documentDiagnostics = problems.filter { $0.filePath == absolutePath }
            guard documentDiagnostics != textDocument.diagnostics else {
                continue
            }
            workbench.updateTextDocument(id: textDocument.id) { updatedDocument in
                updatedDocument.diagnostics = documentDiagnostics
            }
        }
    }

    static func replacingBuildDiagnostics(in existing: [EditorDiagnostic], with diagnostics: [EditorDiagnostic]) -> [EditorDiagnostic] {
        existing.filter(\.isLanguageServiceDiagnostic) + diagnostics.filter { !$0.isLanguageServiceDiagnostic }
    }

    func goToDefinition(document: EditorTextDocument, position: EditorSourceLocation) {
        guard supportsSourceNavigation(document), let fileURL = document.fileURL else {
            return
        }

        Task { [weak self] in
            guard let self else {
                return
            }
            async let targetsRequest = self.workspaceService.definition(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )
            async let hoverRequest = self.workspaceService.hover(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )
            let (targets, hover) = await (targetsRequest, hoverRequest)

            await MainActor.run {
                guard var target = targets.first else {
                    self.appendOutput("No definition found at \(document.relativePath):\(position.line + 1):\(position.character + 1)")
                    return
                }

                target.documentation = hover?.contents ?? target.documentation
                self.openSourceTarget(target)
            }
        }
    }

    func findReferences(document: EditorTextDocument, position: EditorSourceLocation) {
        guard supportsSourceNavigation(document), let fileURL = document.fileURL else {
            return
        }

        Task { [weak self] in
            guard let self else {
                return
            }
            let references = await self.workspaceService.references(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )

            await MainActor.run {
                self.symbolReferences = references
                self.showBottomPanel = true
                self.selectOutputTab("References")
                self.appendOutput("Found \(references.count) references for \(document.relativePath):\(position.line + 1):\(position.character + 1)")
            }
        }
    }

    func showHoverInfo(document: EditorTextDocument, position: EditorSourceLocation) {
        guard supportsSourceNavigation(document), let fileURL = document.fileURL else {
            return
        }

        Task { [weak self] in
            guard let self else {
                return
            }
            let hover = await self.workspaceService.hover(
                fileURL: fileURL,
                language: document.language,
                text: document.content,
                position: position
            )

            await MainActor.run {
                self.showBottomPanel = true
                self.selectOutputTab("Output")
                self.appendOutput(hover?.contents ?? "No hover information at \(document.relativePath):\(position.line + 1):\(position.character + 1)")
            }
        }
    }

    func sourceContextMenuItems(document: EditorTextDocument, position: EditorSourceLocation) -> [TextEditorContextMenuItem] {
        guard supportsSourceNavigation(document) else {
            return []
        }

        var items = [
            TextEditorContextMenuItem(title: L10n.text("Toggle Breakpoint")) { [weak self] in
                guard let path = document.absolutePath else {
                    return
                }
                self?.debugger.toggleBreakpoint(path: path, line: position.line + 1)
            },
            TextEditorContextMenuItem(
                title: L10n.text("Go To"),
                submenu: [
                    TextEditorContextMenuItem(title: L10n.text("Definition")) { [weak self] in
                        self?.goToDefinition(document: document, position: position)
                    },
                    TextEditorContextMenuItem(title: L10n.text("References")) { [weak self] in
                        self?.findReferences(document: document, position: position)
                    },
                ]
            ),
            TextEditorContextMenuItem(title: L10n.text("Show Hover Info")) { [weak self] in
                self?.showHoverInfo(document: document, position: position)
            },
            TextEditorContextMenuItem(title: L10n.text("Document Highlights")) { [weak self] in
                self?.handleSourceHover(document: document, position: position)
            },
            TextEditorContextMenuItem(title: L10n.text("Rename (Unavailable)")),
        ]
        let isShared = EditorSessionController.shared.sharesHostText(path: document.relativePath, workbench: workbench)
        let source = isShared ? EditorSessionSharedText.normalized(document.content) : document.content
        let quickFixes = document.language == .ada
            ? EditorGravityLanguageService.quickFixes(text: source, position: position)
            : []
        if quickFixes.isEmpty {
            items.append(TextEditorContextMenuItem(title: L10n.text("Code Actions (Unavailable)")))
        } else {
            items.append(TextEditorContextMenuItem(
                title: L10n.text("Code Actions"),
                submenu: quickFixes.map { fix in
                    TextEditorContextMenuItem(title: fix.title) { [weak self] in
                        self?.applySourceQuickFix(fix, to: document)
                    }
                }
            ))
        }
        return items
    }

    func applySourceQuickFix(_ fix: EditorSourceQuickFix, to document: EditorTextDocument) {
        guard let current = workbench.textDocument(id: document.id) else {
            return
        }
        let session = EditorSessionController.shared
        let isShared = session.sharesHostText(path: current.relativePath, workbench: workbench)
        if isShared && !current.content.utf8.elementsEqual(document.content.utf8) {
            return
        }
        let source = isShared ? EditorSessionSharedText.normalized(current.content) : current.content
        guard let updatedText = Self.applyingSourceQuickFix(fix, to: source) else {
            return
        }
        let shared = session.replaceHostText(current, in: workbench, with: updatedText)
        if shared == false {
            return
        }
        workbench.updateTextDocument(id: document.id) { updatedDocument in
            if shared == nil {
                updatedDocument.content = updatedText
            }
            updatedDocument.isDirty = true
            updatedDocument.statusMessage = "Edited"
            updatedDocument.errorMessage = nil
            let caret = EditorSourceLocation(
                line: fix.range.start.line,
                character: fix.range.start.character + fix.replacement.count
            )
            updatedDocument.focusedRange = EditorSourceRange(start: caret, end: caret)
        }
    }

    nonisolated static func applyingSourceQuickFix(_ fix: EditorSourceQuickFix, to text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        let range = fix.range
        guard
            range.start.line == range.end.line,
            lines.indices.contains(range.start.line),
            range.start.character >= 0,
            range.end.character >= range.start.character,
            range.end.character <= lines[range.start.line].count
        else {
            return nil
        }
        var line = lines[range.start.line]
        let start = line.index(line.startIndex, offsetBy: range.start.character)
        let end = line.index(line.startIndex, offsetBy: range.end.character)
        guard line[start..<end] == fix.originalText else {
            return nil
        }
        line.replaceSubrange(start..<end, with: fix.replacement)
        lines[range.start.line] = line
        return lines.joined(separator: "\n")
    }

    func scheduleSourceAnalysis(documentID: String) {
        sourceAnalysisTasks[documentID]?.cancel()
        guard let document = workbench.textDocument(id: documentID), document.language.supportsLanguageTooling else {
            sourceAnalysisTasks[documentID] = nil
            return
        }
        invalidateReferenceGroups()
        let content = document.content
        sourceAnalysisTasks[documentID] = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }
            guard let self, self.workbench.textDocument(id: documentID)?.content == content else {
                return
            }
            if document.language == .ada {
                self.refreshSemanticTokens(for: .text(document))
            } else if let path = document.absolutePath {
                self.refreshSourceReferences(for: document, path: path)
            }
            self.refreshOtherReferenceDocuments(excluding: documentID)
            self.sourceAnalysisTasks[documentID] = nil
        }
    }

    func refreshSemanticTokens(for document: EditorWorkbenchDocument) {
        guard
            case let .text(textDocument) = document,
            textDocument.language.supportsLanguageTooling,
            let absolutePath = textDocument.absolutePath
        else {
            return
        }

        refreshSourceReferences(for: textDocument, path: absolutePath)
        Task { [weak self] in
            guard let self else {
                return
            }
            if let projectURL = self.projectURL {
                await self.workspaceService.configureSourceWorkspace(projectURL: projectURL)
            }
            let fileURL = URL(fileURLWithPath: absolutePath, isDirectory: false)
            if textDocument.language == .ada {
                let analysis = await self.workspaceService.adaScriptAnalysis(fileURL: fileURL, text: textDocument.content)
                await MainActor.run {
                    guard self.workbench.textDocument(id: textDocument.id)?.content == textDocument.content else {
                        return
                    }
                    self.receiveSourceDiagnostics(analysis.diagnostics, uri: fileURL.standardizedFileURL.absoluteString)
                    self.workbench.applySemanticTokens(analysis.semanticTokens, documentID: textDocument.id, source: textDocument.content)
                }
                return
            }
            await self.workspaceService.setDiagnosticsHandler { [weak self] uri, diagnostics in
                await MainActor.run {
                    self?.receiveSourceDiagnostics(diagnostics, uri: uri)
                }
            }
            let tokens = await self.workspaceService.semanticTokens(
                fileURL: fileURL,
                language: textDocument.language,
                text: textDocument.content
            )
            await MainActor.run {
                self.workbench.applySemanticTokens(tokens, documentID: textDocument.id, source: textDocument.content)
            }
        }
    }

    private var referenceBuffers: [EditorSourceBuffer] {
        workbench.openDocuments.compactMap { document in
            guard case let .text(text) = document, let path = text.absolutePath, text.language.supportsLanguageTooling else {
                return nil
            }
            return EditorSourceBuffer(path: path, content: text.content, isDirty: text.isDirty)
        }
    }

    func sourceReferenceViewportChanged(_ document: EditorTextDocument, visibleLines: Range<Int>) {
        guard document.language != .ada, document.language.supportsLanguageTooling, let path = document.absolutePath else {
            return
        }
        if let current = referenceViewports[document.id],
            current.lowerBound <= visibleLines.lowerBound, current.upperBound >= visibleLines.upperBound { return }
        referenceViewports[document.id] = max(0, visibleLines.lowerBound - 18)..<(visibleLines.upperBound + 18)
        refreshSourceReferences(for: document, path: path)
    }

    func invalidateReferenceGroups() {
        for task in referenceTasks.values { task.cancel() }
        referenceTasks.removeAll(keepingCapacity: true)
        let documents = workbench.openDocuments
        for document in documents {
            guard case let .text(text) = document, !text.referenceGroups.isEmpty else { continue }
            workbench.updateTextDocument(id: text.id) { $0.referenceGroups = [] }
        }
    }

    func sourceReferenceFilesDidChange(_ files: [URL]) {
        let sources = files.filter { ["ada", "gravity", "swift"].contains($0.pathExtension.lowercased()) }
        guard !sources.isEmpty, let projectURL else {
            return
        }
        invalidateReferenceGroups()
        Task { [weak self] in
            guard let self else {
                return
            }
            await self.workspaceService.configureSourceWorkspace(projectURL: projectURL)
            await self.workspaceService.referenceSourceFilesDidChange(sources, projectURL: projectURL)
            guard self.projectURL == projectURL else {
                return
            }
            self.refreshOtherReferenceDocuments()
        }
    }

    func refreshOtherReferenceDocuments(excluding documentID: String? = nil) {
        for document in workbench.openDocuments {
            guard case let .text(text) = document, text.id != documentID,
                text.language.supportsLanguageTooling, let path = text.absolutePath else { continue }
            refreshSourceReferences(for: text, path: path)
        }
    }

    func refreshSourceReferences(for document: EditorTextDocument, path: String) {
        let id = document.id
        guard let projectURL, !document.isReadOnly else {
            return
        }
        let sourceLines = referenceViewports[id]
        if document.language != .ada, sourceLines == nil {
            return
        }
        referenceTasks[id]?.cancel()
        referenceTasks[id] = Task { [weak self] in
            guard let self else {
                return
            }
            await self.workspaceService.configureSourceWorkspace(projectURL: projectURL)
            let buffers = self.referenceBuffers
            let file = URL(fileURLWithPath: path, isDirectory: false)
            let groups = await self.workspaceService.sourceReferenceGroups(
                fileURL: file, language: document.language, text: document.content, buffers: buffers, sourceLines: sourceLines
            )
            guard !Task.isCancelled, self.projectURL == projectURL, buffers == self.referenceBuffers,
                self.workbench.textDocument(id: id)?.content == document.content else { return }
            self.workbench.updateTextDocument(id: id) { document in
                if document.language == .ada || sourceLines == nil {
                    document.referenceGroups = groups
                } else if let sourceLines {
                    let retained = document.referenceGroups.filter { !sourceLines.contains($0.declaration.start.line) }
                    document.referenceGroups = (retained + groups).sorted {
                        ($0.declaration.start.line, $0.declaration.start.character) < ($1.declaration.start.line, $1.declaration.start.character)
                    }
                }
            }
            self.referenceTasks[id] = nil
        }
    }

    func openSourceReference(_ reference: EditorSourceReference) {
        let matchingDocument = workbench.openDocuments.lazy.compactMap { document -> EditorTextDocument? in
            guard case let .text(text) = document, text.absolutePath == reference.filePath || text.sourceURI == reference.uri else {
                return nil
            }
            return text
        }.first
        let content = matchingDocument?.content ?? (try? String(
            contentsOf: URL(fileURLWithPath: reference.filePath, isDirectory: false), encoding: .utf8
        ))
        guard let content, reference.contentHash == content.hashValue else {
            if let document = workbench.textDocument(id: workbench.activeDocumentID), let path = document.absolutePath {
                refreshSourceReferences(for: document, path: path)
            }
            return
        }
        openSourceTarget(EditorSourceSymbolTarget(
            uri: reference.uri, filePath: reference.filePath, range: reference.range, selectionRange: reference.range
        ))
    }

    func supportsSourceNavigation(_ document: EditorTextDocument) -> Bool {
        document.language.supportsLanguageTooling && document.absolutePath != nil
    }

    func supportsCompletions(_ document: EditorTextDocument) -> Bool {
        (document.language == .ada || document.language == .swift || document.language == .packageManifest) && document.absolutePath != nil
    }

    func openSourceTarget(_ target: EditorSourceSymbolTarget) {
        let filePath = target.filePath
        if case let .text(document)? = workbench.openDocuments.first(where: { document in
            if case let .text(textDocument) = document {
                return textDocument.sourceURI == target.uri || textDocument.absolutePath == filePath
            }
            return false
        }) {
            workbench.updateTextDocument(id: document.id) { document in
                document.focusedRange = target.selectionRange
                document.sourceFocusRevision &+= 1
                document.symbolHighlights = [target.selectionRange]
                document.symbolDocumentation = target.documentation
            }
            workbench.selectDocument(id: document.id)
            return
        }

        let fileURL = URL(fileURLWithPath: filePath, isDirectory: false)
        let isReferenceDocument = isGeneratedSwiftInterface(target: target, fileURL: fileURL)
        let content: String
        let errorMessage: String?
        if let referenceContent = target.content {
            content = referenceContent
            errorMessage = nil
        } else {
            do {
                content = try String(contentsOf: fileURL, encoding: .utf8)
                errorMessage = nil
            } catch {
                content = ""
                errorMessage = error.localizedDescription
            }
        }

        let relativePath = isReferenceDocument ? generatedInterfacePath(for: target.uri) : relativeProjectPath(for: filePath)
        let isSymbolicLink = !isReferenceDocument && Self.isSymbolicLink(at: fileURL)
        let textDocument = EditorTextDocument(
            id: isReferenceDocument ? "interface:\(target.uri)" : "text:\(relativePath)",
            title: isReferenceDocument ? generatedInterfaceTitle(for: target.uri) : fileURL.lastPathComponent,
            relativePath: relativePath,
            absolutePath: isReferenceDocument ? nil : filePath,
            sourceURI: target.uri,
            language: isReferenceDocument ? .swift : EditorSourceLanguage.detect(fileName: fileURL.lastPathComponent),
            content: content,
            lastSavedContent: errorMessage == nil ? content : nil,
            isReadOnly: isReferenceDocument || isSymbolicLink || errorMessage != nil,
            errorMessage: errorMessage,
            statusMessage: isReferenceDocument
                ? "Read-only: generated Swift interface"
                : isSymbolicLink ? "Read-only: symbolic link" : errorMessage == nil ? nil : "Read-only: unable to read as UTF-8",
            symbolHighlights: [target.selectionRange],
            focusedRange: target.selectionRange,
            symbolDocumentation: target.documentation
        )
        let workbenchDocument = EditorWorkbenchDocument.text(textDocument)
        workbench.open(workbenchDocument)
        if !isReferenceDocument {
            refreshSemanticTokens(for: workbenchDocument)
        }
    }

    func generatedInterfaceTitle(for uri: String) -> String {
        let name = URL(string: uri)?.lastPathComponent.removingPercentEncoding
        return name?.isEmpty == false ? name ?? "Swift Interface" : "Swift Interface"
    }

    func generatedInterfacePath(for uri: String) -> String {
        "Generated Interfaces/\(generatedInterfaceTitle(for: uri))"
    }

    func isGeneratedSwiftInterface(target: EditorSourceSymbolTarget, fileURL: URL) -> Bool {
        let scheme = URL(string: target.uri)?.scheme?.lowercased()
        return scheme == "sourcekit-lsp"
            || fileURL.pathExtension.lowercased() == "swiftinterface"
            || fileURL.path.contains("/sourcekit-lsp/GeneratedInterfaces/")
    }

    func relativeProjectPath(for filePath: String) -> String {
        guard let projectURL else {
            return filePath
        }

        let projectPath = projectURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let fileComponents = URL(fileURLWithPath: filePath).resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard fileComponents.starts(with: projectPath) else {
            return filePath
        }

        return fileComponents.dropFirst(projectPath.count).joined(separator: "/")
    }
}

extension EditorTextDocument {
    var fileURL: URL? {
        absolutePath.map { URL(fileURLWithPath: $0, isDirectory: false) }
    }
}
