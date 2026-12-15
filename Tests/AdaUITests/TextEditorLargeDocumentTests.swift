import AdaInput
@testable import AdaPlatform
import AdaText
@_spi(Internal) @testable import AdaUI
import AdaUtils
import Math
import Testing

/// Large documents must not rescan the whole text or every token span for each keystroke or visible row.
@MainActor
struct TextEditorLargeDocumentTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func tokenSpansAreIndexedOncePerSpanSet() throws {
        let lineCount = 2_000
        let text = (0..<lineCount).map { "let value\($0) = \($0) // comment" }.joined(separator: "\n")
        // Columns are deliberately out of order, with a zero-length span the code view never draws.
        let spans = (0..<lineCount).flatMap { line in
            [
                TextEditorTokenSpan(line: line, startColumn: 4, length: 5, color: .blue),
                TextEditorTokenSpan(line: line, startColumn: 0, length: 3, color: .red),
                TextEditorTokenSpan(line: line, startColumn: 2, length: 0, color: .green),
            ]
        }
        let tester = ViewTester {
            TextEditor(text: .constant(text), tokenSpans: spans)
                .font(.system(size: 14))
                .frame(width: 900, height: 400)
        }
        .setSize(Size(width: 900, height: 400))
        .performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        let root = tester.containerView.viewTree.rootNode

        for _ in 0..<4 {
            root.draw(with: UIGraphicsContext())
        }
        #expect(node.tokenSpanIndexBuilds == 1)
        #expect(node.tokenSpans(forLine: 1_500).map(\.startColumn) == [0, 4])
        #expect(node.documentOrderTokenSpans(forLine: 1_500).map(\.startColumn) == [4, 0, 2])
        #expect(node.tokenSpans(forLine: lineCount).isEmpty)

        node.tokenSpans = [TextEditorTokenSpan(line: 7, startColumn: 1, length: 2, color: .white)]
        root.draw(with: UIGraphicsContext())
        #expect(node.tokenSpanIndexBuilds == 2)
        #expect(node.tokenSpans(forLine: 7).map(\.startColumn) == [1])
        #expect(node.tokenSpans(forLine: 1_500).isEmpty)
    }

    @Test
    func lineTableConvertsOffsetsAcrossGraphemesAndEmptyLines() throws {
        let text = "a👩🏽‍💻b\n\ne\u{301}x\n\t👍🏾 last\n"
        let tester = ViewTester {
            TextEditor(text: .constant(text))
                .font(.system(size: 14))
                .frame(width: 500, height: 200)
        }
        .setSize(Size(width: 500, height: 200))
        .performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)

        let characters = Array(text)
        let lines = node.lines()
        #expect(lines.map(\.text) == ["a👩🏽‍💻b", "", "e\u{301}x", "\t👍🏾 last", ""])
        #expect(lines.map(\.length) == lines.map(\.text.count))
        #expect(node.textCharacterCount == characters.count)

        var line = 0
        var column = 0
        for offset in 0...characters.count {
            let position = node.position(forOffset: offset, lines: lines)
            #expect(position == TextEditorViewNode.TextPosition(line: line, column: column), "offset \(offset)")
            #expect(node.offset(line: line, column: column, lines: lines) == offset)
            #expect(node.index(forOffset: offset) == text.index(text.startIndex, offsetBy: offset), "offset \(offset)")
            if offset < characters.count, characters[offset] == "\n" {
                line += 1
                column = 0
            } else {
                column += 1
            }
        }
        #expect(node.position(forOffset: characters.count + 10, lines: lines) == node.position(forOffset: characters.count, lines: lines))
        #expect(node.index(forOffset: -3) == text.startIndex)
    }

    @Test
    func typingInLargeDocumentReusesUnchangedLines() throws {
        var text = (0..<5_000).map { "    let value\($0) = \($0)" }.joined(separator: "\n")
        let tester = ViewTester {
            TextEditor(text: Binding(get: { text }, set: { text = $0 }))
                .font(.system(size: 14))
                .frame(width: 900, height: 400)
        }
        .setSize(Size(width: 900, height: 400))
        .performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        let lines = node.lines()
        let target = node.offset(line: 2_500, column: 4, lines: lines)
        node.setSelection(to: target)
        let root = tester.containerView.viewTree.rootNode

        let builds = node.lineCacheBuilds
        tester.sendTextInput("x")
        _ = tester.performLayout()
        root.draw(with: UIGraphicsContext())
        #expect(node.lineCacheBuilds == builds)
        #expect(node.undoStack.last?.text.isEmpty == true)
        #expect(node.lines()[2_500].text == "    xlet value2500 = 2500")
        #expect(node.caretOffset == target + 1)

        tester.sendDeleteBackward()
        #expect(node.lineCacheBuilds == builds)
        #expect(node.undoStack.last?.text == "x")
        #expect(node.lines()[2_500].text == "    let value2500 = 2500")
        #expect(text == (0..<5_000).map { "    let value\($0) = \($0)" }.joined(separator: "\n"))
    }

    @Test
    func plainTypingOnEmptyLineRetainsBraceParse() throws {
        let tester = ViewTester {
            TextEditor(text: .constant("{\n\n}\n"), foldingStyle: .braces)
                .frame(width: 500, height: 200)
        }.setSize(Size(width: 500, height: 200)).performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        let folds = node.foldRanges()
        #expect(folds[0] == 1..<2)
        _ = node.replaceBytes(2..<2, with: "x")
        #expect(node.foldRangesCache == folds)
        _ = node.replaceBytes(2..<3, with: "/*")
        #expect(node.foldRanges().isEmpty)
        _ = node.replaceBytes(2..<4, with: "")
        #expect(node.foldRanges() == folds)
    }

    @Test func compositionChangingOnlyUTF8KeepsHistoryConsistent() throws {
        var text = ""
        let tester = ViewTester {
            TextEditor(text: Binding(get: { text }, set: { text = $0 })).frame(width: 500, height: 200)
        }.setSize(Size(width: 500, height: 200)).performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        node.insertText("e\u{301}")
        node.applyInputComposition(.init(window: .empty, text: "", action: .setComposingRegion, time: 0, cursorOffset: 1, rangeStart: -2, rangeEnd: 0))
        node.applyInputComposition(.init(window: .empty, text: "é", action: .commitText, time: 0, cursorOffset: 1))
        try #require(node.undoStack.count == 2)
        #expect(Array(text.utf8) == Array("é".utf8))
        node.undo()
        #expect(Array(text.utf8) == Array("e\u{301}".utf8))
        node.undo()
        #expect(text.isEmpty)
        node.redo()
        node.redo()
        #expect(Array(text.utf8) == Array("é".utf8))
    }

    @Test func editsAcrossFiftyThousandLinesReuseTheLineTable() throws {
        let original = String(repeating: "abc\n", count: 50_000)
        var text = original
        let tester = ViewTester {
            TextEditor(text: Binding(get: { text }, set: { text = $0 })).frame(width: 500, height: 200)
        }.setSize(Size(width: 500, height: 200)).performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        let builds = node.lineCacheBuilds
        for offset in [0, 100_000, 200_000] {
            node.setSelection(to: offset)
            node.insertText("語")
            #expect(node.caretOffset == offset + 1)
            #expect(node.lines()[offset / 4].text.first == "語")
            node.deleteBackward()
            #expect(text == original)
        }
        #expect(node.lineCacheBuilds == builds)
    }

    @Test
    func localEditsAndHistoryPreserveExactUnicodeAndOffsets() throws {
        var text = "aB\n🍎\ne\u{301}\n👩🏽‍💻\n"
        let tester = ViewTester {
            TextEditor(text: Binding(get: { text }, set: { text = $0 }))
                .frame(width: 500, height: 200)
        }.setSize(Size(width: 500, height: 200)).performLayout()
        let node = try #require(tester.sendMouseEvent(at: Point(100, 28), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 28), phase: .ended)
        func check(_ expected: String) {
            #expect(Array(text.utf8) == Array(expected.utf8))
            #expect(node.lines().map(\.text) == expected.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
            #expect(node.textCharacterCount == expected.count)
            for offset in 0...expected.count {
                #expect(node.index(forOffset: offset) == expected.index(expected.startIndex, offsetBy: offset))
            }
        }
        node.setSelection(to: 1)
        let original = text
        node.insertText("\u{301}")
        check("a\u{301}B\n🍎\ne\u{301}\n👩🏽‍💻\n")
        #expect(node.caretOffset == 1)
        let accent = text
        node.replaceSelection(with: "語\n\n🧩", in: 1..<5)
        let changed = String(accent.prefix(1)) + "語\n\n🧩" + String(accent.dropFirst(5))
        check(changed)
        node.setSelection(to: node.textCharacterCount)
        node.insertText("tail\r\n")
        check(changed + "tail\n")
        node.undo()
        check(changed)
        node.undo()
        check(accent)
        node.undo()
        check(original)
        #expect(node.caretOffset == 1)
        node.redo()
        node.redo()
        node.redo()
        check(changed + "tail\n")
        for _ in 0..<140 { node.insertText("x") }
        #expect(node.undoStack.count == 128)
        #expect(node.undoStack.allSatisfy { $0.text.isEmpty })
        for _ in 0..<128 { node.undo() }
        check(changed + "tail\n" + String(repeating: "x", count: 12))
    }
}
