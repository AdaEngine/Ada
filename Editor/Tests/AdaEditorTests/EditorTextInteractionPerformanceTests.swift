@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaInput
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Observation
import Synchronization
import Testing

@testable import AdaEditor

@MainActor
@Suite("Text interaction performance", .serialized)
struct EditorTextInteractionPerformanceTests {
    @Test func editingUnrelatedSourcesDoesNotPublishBreakpoints() throws {
        let debugger = EditorDebugger()
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let storage = project.appendingPathComponent("breakpoints.json")
        debugger.configure(projectURL: project, storageURL: storage)
        debugger.breakpoints = [.init(path: "other.ada", line: 1)]
        debugger.sourceContents["source.ada"] = "a\nb"
        let changed = Mutex(false)
        withObservationTracking {
            _ = debugger.breakpoints
        } onChange: {
            changed.withLock { $0 = true }
        }
        debugger.sourceChanged(path: "source.ada", text: "inserted\na\nb")
        #expect(!changed.withLock { $0 })
        #expect(!FileManager.default.fileExists(atPath: storage.path))
        #expect(debugger.sourceContents["source.ada"] == "inserted\na\nb")
        debugger.breakpoints.append(.init(path: "source.ada", line: 3))
        debugger.sourceChanged(path: "source.ada", text: "a\nb")
        #expect(FileManager.default.fileExists(atPath: storage.path))
        #expect(debugger.breakpoints.map(\.line) == [1, 2])
        debugger.isBuilding = true
        debugger.sourceChanged(path: "source.ada", text: "ax\nb")
        #expect(debugger.modifiedSources.contains("source.ada"))
        #expect(debugger.breakpoints.map(\.line) == [1, 2])
    }

    @Test func creatingAnUnlaidOutTextNodeDoesNotParseTheFile() {
        prepareRenderer()
        let primitive = TextEditorPrimitive(
            placeholder: "",
            text: .constant(String(repeating: "line\n", count: 10_000)),
            tokenSpans: [],
            sourceInteraction: nil,
            showsLineNumbers: true,
            wrapsLines: false,
            foldingStyle: .braces,
            showsIndentationGuides: true,
            showsTabMarkers: false,
            showsSpaceMarkers: false,
            highlightsSelectedIdentifier: false
        )
        let node = TextEditorViewNode(inputs: _ViewInputs(parentNode: nil, environment: EnvironmentValues()), content: primitive)
        #expect(node.lineCacheBuilds == 0)
        #expect(node.lines().count == 10_001)
        #expect(node.lineCacheBuilds == 1)
    }

    @Test func completionTriggerUsesOnlyTheRequestedLine() {
        let source = "\n👩🏽‍💻e\u{301}.\n\nz"
        #expect(EditorViewModel.shouldRequestAutomaticCompletion(in: source, at: .init(line: 1, character: 3)))
        #expect(!EditorViewModel.shouldRequestAutomaticCompletion(in: source, at: .init(line: 1, character: 4)))
        #expect(!EditorViewModel.shouldRequestAutomaticCompletion(in: source, at: .init(line: 2, character: 1)))
        #expect(EditorViewModel.shouldRequestAutomaticCompletion(in: source, at: .init(line: 3, character: 1)))
        #expect(!EditorViewModel.shouldRequestAutomaticCompletion(in: source, at: .init(line: 4, character: 1)))
    }

    @Test("Selection snapshots stay current without publishing document edits")
    func selectionSnapshots() throws {
        let model = makeModel()
        let changed = Mutex(false)
        withObservationTracking {
            _ = model.openDocuments
            _ = model.activeDocument
        } onChange: {
            changed.withLock { $0 = true }
        }
        var documentChanges = 0
        var edits = 0
        model.setActiveDocumentChangedHandler { documentChanges += 1 }
        model.setDocumentEditedHandler { _ in edits += 1 }
        let range = EditorSourceRange(start: .init(line: 0, character: 4), end: .init(line: 0, character: 9))
        model.updateTextSelection(documentID: "text", range: range, text: "value")
        model.updateTextSelection(documentID: "text", range: range, text: "value")
        #expect(!changed.withLock { $0 })
        #expect(documentChanges == 0)
        #expect(edits == 0)
        #expect(model.textDocument(id: "text")?.selectionRange == range)
        guard case let .text(active)? = model.activeDocument else {
            Issue.record("Missing active text document")
            return
        }
        #expect(active.selectedText == "value")
        #expect(!active.isDirty)
        #expect(model.presentFileSearch())
        #expect(model.textDocument(id: "text")?.fileSearch.query == "value")
        model.updateTextSelection(documentID: "text", range: nil, text: "")
        #expect(model.textDocument(id: "text")?.selectedText == nil)
        model.closeDocument(id: "text")
        model.open(.text(active))
        // Reopening uses the supplied document's selection, not a stale cache.
        #expect(model.textDocument(id: "text")?.selectedText == "value")
    }

    @Test("Text edits keep the project tree's active path observation local")
    func textEditsDoNotPublishActivePath() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("text-observation-\(UUID()).ada")
        defer { try? FileManager.default.removeItem(at: file) }
        let model = makeModel(absolutePath: file.path)
        let changes = Mutex(0)
        withObservationTracking {
            _ = model.activeDocumentRelativePath
        } onChange: {
            changes.withLock { $0 += 1 }
        }
        let text = model.textDocumentBinding(documentID: "text")
        text.wrappedValue += " inserted"
        #expect(changes.withLock { $0 } == 0)
        #expect(model.activeDocumentRelativePath == model.activeDocument?.relativePath)
        model.closeDocument(id: "text")
        #expect(try String(contentsOf: file, encoding: .utf8).hasSuffix(" inserted"))
        #expect(changes.withLock { $0 } == 1)
        #expect(model.activeDocumentRelativePath == nil)
    }

    @Test("Dragging in the mounted code view does not rebuild the workspace")
    func selectionAvoidsRebuilds() throws {
        prepareRenderer()
        let model = makeModel()
        let container = UIContainerView(rootView: PerformanceCodeView(model: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 700, height: 300)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let node = try #require(editorNode(in: container.viewTree.rootNode))
        _ = try container.uiFocusNode(matching: .runtimeID(String(UInt(bitPattern: node.id), radix: 16)))
        node.selectionAnchor = 0
        node.selectionHead = 1
        node.notifyCaretChange(requestsCompletion: false)
        container.layoutIfNeeded()
        UILayoutDebugCounters.isEnabled = true
        UILayoutDebugCounters.reset()
        defer { UILayoutDebugCounters.isEnabled = false }
        for offset in 2...30 {
            node.selectionHead = offset
            node.notifyCaretChange(requestsCompletion: false)
            container.layoutIfNeeded()
        }
        #expect(UILayoutDebugCounters.snapshot.rebuilds == 0)
        #expect(model.textDocument(id: "text")?.selectedText == node.selectedText())
        #expect(model.textDocument(id: "text")?.isDirty == false)
    }

    @Test("Only text-selection moves coalesce, retaining modifiers, keys, windows and release")
    func batchesCapturedTextSelection() throws {
        prepareRenderer()
        let manager = TextInputWindowManager()
        let frame = Rect(x: 0, y: 0, width: 700, height: 300)
        let window = UIWindow(frame: frame, configuration: .init(frame: frame), windowManager: manager)
        let other = UIWindow(frame: frame, configuration: .init(frame: frame), windowManager: manager)
        let model = makeModel()
        let container = UIContainerView(rootView: PerformanceCodeView(model: model).theme(.adaEditor))
        container.frame = frame
        container.bounds.size = frame.size
        window.addSubview(container)
        container.layoutIfNeeded()
        let node = try #require(editorNode(in: container.viewTree.rootNode))
        let original = node.sourceInteraction?.onSelectionChange
        var callbacks = 0
        node.sourceInteraction?.onSelectionChange = { range, text in
            callbacks += 1
            original?(range, text)
        }
        func mouse(_ time: Float, x: Float, phase: MouseEvent.Phase = .changed, modifiers: KeyModifier = []) -> MouseEvent {
            MouseEvent(window: window.id, button: .left, mousePosition: Point(x, 70), phase: phase, modifierKeys: modifiers, time: time)
        }
        let events: [any InputEvent] = [
            mouse(0, x: 120, phase: .began),
            mouse(1, x: 140), mouse(2, x: 160),
            mouse(3, x: 180, modifiers: .shift), mouse(4, x: 200, modifiers: .shift),
            KeyEvent(window: window.id, keyCode: .space, modifiers: [], status: .up, time: 5, isRepeated: false),
            mouse(6, x: 220, modifiers: .shift),
            MouseEvent(window: other.id, button: .none, mousePosition: [10, 10], phase: .changed, modifierKeys: [], time: 7),
            mouse(8, x: 240, modifiers: .shift), mouse(9, x: 260, modifiers: .shift),
            mouse(10, x: 280, phase: .ended)
        ]
        var input = Input(gameControllerEngine: nil)
        events.forEach { input.receiveEvent($0) }
        input.flushPendingEvents()
        window.sendPendingInput(&input)
        #expect(callbacks == 6)
        #expect(!node.isSelectingWithMouse)
        #expect(node.hasSelection)
        #expect(model.textDocument(id: "text")?.selectedText == node.selectedText())
        #expect(input.getInputEvents().map(\.id) == events.map(\.id))
        for event in events where event.window == window.id && event is MouseEvent {
            #expect(input.isScenePickingBlocked(eventID: event.id))
        }
    }

    /// Opt-in CPU benchmark for opening and typing in a large Swift file (no GPU/presentation time).
    @Test("Profile opening and typing in a large Swift file", .enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_PERF_CODE"] != nil))
    func largeSwiftFileTypingBenchmark() async throws {
        prepareRenderer()
        let source = (0..<6_000).map { index in
            "    func value\(index)(_ input: Int) -> String { return \"item \\(input + \(index))\" } // note \(index)"
        }.joined(separator: "\n")
        let model = EditorWorkbenchViewModel(
            openDocuments: [.text(EditorTextDocument(id: "text", title: "Large.swift", relativePath: "Large.swift", language: .swift, content: source))],
            activeDocumentID: "text"
        )
        let clock = ContinuousClock()
        func milliseconds(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
        }

        let openStart = clock.now
        let container = UIContainerView(rootView: PerformanceCodeView(model: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1_200, height: 800)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        container.viewTree.rootNode.draw(with: UIGraphicsContext())
        let open = milliseconds(openStart.duration(to: clock.now))
        let node = try #require(editorNode(in: container.viewTree.rootNode))
        _ = try container.uiFocusNode(matching: .runtimeID(String(UInt(bitPattern: node.id), radix: 16)))
        node.setSelection(to: node.offset(line: 3_000, column: 4, lines: node.lines()))

        var keystrokes: [Double] = []
        for character in "let typed = 1234567890 // abc" {
            let start = clock.now
            node.insertText(String(character))
            container.layoutIfNeeded()
            container.viewTree.rootNode.draw(with: UIGraphicsContext())
            keystrokes.append(milliseconds(start.duration(to: clock.now)))
        }
        keystrokes.sort()

        // The previous path re-highlighted the whole edited document synchronously on every keystroke.
        let edited = model.textDocument(id: "text")?.content ?? source
        let highlightStart = clock.now
        _ = EditorSyntaxHighlighter.spans(for: edited + " ", language: .swift, palette: model.codeColorPalette)
        let highlight = milliseconds(highlightStart.duration(to: clock.now))

        #expect(model.textDocument(id: "text")?.content.contains("let typed = 1234567890 // abc") == true)
        let median = keystrokes[keystrokes.count / 2]
        let p95 = keystrokes[Int(Double(keystrokes.count) * 0.95)]
        print(
            "Code editor benchmark: bytes=\(source.utf8.count), open+first draw=\(open) ms, "
                + "keystroke p50=\(median) ms, p95=\(p95) ms, max=\(keystrokes.last ?? 0) ms, "
                + "synchronous full highlight (old per-keystroke cost)=\(highlight) ms"
        )
    }

    private func makeModel(absolutePath: String? = nil) -> EditorWorkbenchViewModel {
        let source = "let value = \"Привет 👩🏽‍💻 e\u{301}\"\nlet other = 2\n" + String(repeating: "let item = 3\n", count: 30)
        let document = EditorTextDocument(
            id: "text",
            title: "Text.ada",
            relativePath: "Text.ada",
            absolutePath: absolutePath,
            language: .ada,
            content: source,
            errorMessage: nil
        )
        return EditorWorkbenchViewModel(openDocuments: [.text(document)], activeDocumentID: "text")
    }

    private func editorNode(in node: ViewNode) -> TextEditorViewNode? {
        if let editor = node as? TextEditorViewNode {
            return editor
        }
        return node.transientEnvironmentChildren.lazy.compactMap { editorNode(in: $0) }.first
    }

    private func prepareRenderer() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "TextPerformance")))
        }
    }
}

private struct PerformanceCodeView: View {
    let model: EditorWorkbenchViewModel

    var body: some View {
        if case let .text(document)? = model.activeDocument {
            EditorCodeFileView(
                document: document,
                text: model.textDocumentBinding(documentID: document.id),
                fontSize: model.codeFontSize,
                fontFamily: model.codeFontFamily,
                fontWeight: model.codeFontWeight,
                keywordFontWeight: model.keywordFontWeight,
                colorPalette: model.codeColorPalette,
                onSourceHover: nil,
                onGoToDefinition: nil,
                onCompletionPosition: nil,
                onCompletionRequest: nil,
                onApplyCompletion: nil,
                onMoveCompletionSelection: nil,
                onAcceptCompletion: nil,
                onTextSelection: { document, range, text in
                    model.updateTextSelection(documentID: document.id, range: range, text: text)
                },
                onChatSelection: nil,
                sourceContextMenuItems: nil
            )
        }
    }
}

@MainActor
private final class TextInputWindowManager: UIWindowManager {
    override func resizeWindow(_: UIWindow, size _: Size) {}
    override func getScreen(for _: UIWindow) -> Screen? { nil }
    override func setCursorShape(_: Input.CursorShape) {}
}
