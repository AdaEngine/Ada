//
//  TextFieldTests.swift
//  AdaEngine
//
//  Created by Codex on 19.02.2026.
//

import Testing
@testable import AdaUI
@testable import AdaPlatform
import AdaInput
import AdaText
import AdaUtils
import Math
#if canImport(AppKit)
import AppKit
#endif

@MainActor
struct TextFieldTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func textField_supportsSelectionCopyPasteAndUndoRedo() {
        final class Model {
            var text: String = "hello"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        // Focus text field.
        let focusPoint = Point(130, 40)
        tester.sendMouseEvent(at: focusPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: focusPoint, phase: .ended, time: 0.01)

        // Select all and replace by typed text.
        tester.sendKeyEvent(.a, modifiers: [.control], time: 0.02)
        tester.sendTextInput("world", time: 0.03)
        #expect(model.text == "world")

        // Undo and redo.
        tester.sendKeyEvent(.z, modifiers: [.control], time: 0.04)
        #expect(model.text == "hello")

        tester.sendKeyEvent(.y, modifiers: [.control], time: 0.05)
        #expect(model.text == "world")

        // Copy selected text, clear field, then paste back.
        tester.sendKeyEvent(.a, modifiers: [.control], time: 0.06)
        tester.sendKeyEvent(.c, modifiers: [.control], time: 0.07)
        tester.sendKeyEvent(.delete, time: 0.08)
        #expect(model.text == "")

        tester.sendKeyEvent(.v, modifiers: [.control], time: 0.09)
        #expect(model.text == "world")

        // Backspace should delete exactly one symbol when platform emits both
        // key event and text input delete event.
        tester.sendKeyEvent(.backspace, time: 0.10)
        tester.sendDeleteBackward(time: 0.11)
        #expect(model.text == "worl")
    }

    @Test
    func textFieldReportsCommittedEditsWithInsertedAndDeletedFragments() {
        var text = "old"
        var edits: [TextFieldUserEdit] = []
        let tester = ViewTester {
            TextField("Edit", text: Binding(get: { text }, set: { text = $0 }))
                .onUserEdit { edits.append($0) }
                .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        tester.sendMouseEvent(at: Point(130, 40), phase: .began, time: 0)
        tester.sendMouseEvent(at: Point(130, 40), phase: .ended, time: 0.01)
        tester.sendKeyEvent(.a, modifiers: [.control], time: 0.02)
        tester.sendTextInput("new", time: 0.03)
        #expect(edits == [.init(text: "new", inserted: "new", deleted: "old")])

        tester.sendKeyEvent(.backspace, time: 0.1)
        tester.sendDeleteBackward(time: 0.11)
        #expect(edits.last == .init(text: "ne", inserted: "", deleted: "w"))
        #expect(edits.count == 2)

        let session = TextInputEvent.Session()
        tester.containerView.onTextInputEvent(.init(window: .empty, text: "か", action: .setComposingText, time: 0.2, session: session))
        tester.containerView.onTextInputEvent(.init(window: .empty, text: "かな", action: .setComposingText, time: 0.3, session: session))
        #expect(edits.count == 2)
        tester.containerView.onTextInputEvent(.init(window: .empty, text: "仮名", action: .commitText, time: 0.4, session: session))
        #expect(edits.last == .init(text: "ne仮名", inserted: "仮名", deleted: ""))
        #expect(edits.count == 3)

        text = "programmatic"
        tester.performLayout()
        #expect(edits.count == 3)
    }

    #if canImport(AppKit)
    @Test
    func uiClipboardReadsCopiedFileURLsAsPaths() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "AdaUIClipboard-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([directory as NSURL])

        #expect(UIClipboard.getString() == directory.path)
    }
    #endif

    @Test
    func plainTextFieldStyleKeepsPrimitiveBackgroundDisabledAfterEnvironmentUpdate() {
        final class Model {
            var text: String = "hello"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .textFieldStyle(PlainTextFieldStyle())
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        let hitNode = tester.click(at: Point(130, 40))
        let textFieldNode = hitNode as? TextFieldViewNode

        #expect(textFieldNode != nil)
        #expect(textFieldNode?.environment._textFieldDrawsBackground == false)
    }

    @Test
    func textFieldCaretUsesReadableWideLineWidth() {
        #expect(TextFieldViewNode.Constants.caretLineWidth >= 2.5)
    }

    @Test(arguments: ["", "   ", "hello"], [false, true])
    func focusedFieldDrawsFiniteCaretAndBlinks(initialText: String, touch: Bool) throws {
        var text = initialText
        let tester = ViewTester {
            TextField("Search worlds and tags", text: Binding(get: { text }, set: { text = $0 }))
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 15))
                .frame(width: 240, height: 48)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()
        let point = Point(25, 40)
        let node = try #require(tester.click(at: point) as? TextFieldViewNode)
        if touch {
            let contact = RID()
            tester.containerView.onTouchesEvent([TouchEvent(window: .empty, location: point, phase: .began, time: 0, contactID: contact)])
            tester.containerView.onTouchesEvent([TouchEvent(window: .empty, location: point, phase: .ended, time: 0.03, contactID: contact)])
        } else {
            tester.sendMouseEvent(at: point, phase: .began)
            tester.sendMouseEvent(at: point, phase: .ended)
        }

        func caretTransforms() -> [Transform3D] {
            let context = UIGraphicsContext()
            node.draw(with: context)
            return context.getDrawCommands().compactMap {
                if case let .drawPath(_, transform, _) = $0 { return transform }
                return nil
            }
        }

        let focused = try #require(caretTransforms().first)
        #expect(focused.w.x.isFinite)
        #expect(focused.w.y.isFinite)
        node.update(TextFieldViewNode.Constants.caretBlinkInterval)
        #expect(caretTransforms().isEmpty)
        node.update(TextFieldViewNode.Constants.caretBlinkInterval)
        let blinked = try #require(caretTransforms().first)
        #expect(blinked.w.y.isFinite)

        node.update(TextFieldViewNode.Constants.caretBlinkInterval)
        tester.sendTextInput("x")
        let typed = try #require(caretTransforms().first)
        #expect(typed.w.y.isFinite)
        #expect(text.contains("x"))
    }

    @Test
    func textField_keepsTwoTypedCharactersAtLeadingEdge() throws {
        final class Model {
            var text: String = ""
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        let textFieldNode = try #require(tester.click(at: Point(130, 40)) as? TextFieldViewNode)
        tester.sendMouseEvent(at: Point(130, 40), phase: .began, time: 0)
        tester.sendMouseEvent(at: Point(130, 40), phase: .ended, time: 0.01)
        tester.sendTextInput("f", time: 0.02)
        tester.sendTextInput("i", time: 0.03)

        let contentRect = textFieldNode.textContentRect()
        textFieldNode.refreshInteractiveTextLayoutIfPossible(size: contentRect.size)

        let caretStops = try #require(textFieldNode.layoutCaretStops())
        #expect(caretStops.count == model.text.unicodeScalars.count + 1)
        #expect(caretStops[0] == 0)
        #expect(caretStops[1] > 0)
        #expect(caretStops[1] < 80)
        #expect(textFieldNode.widthForOffset(model.text.count, pointSize: 17) < contentRect.width)
    }

    @Test
    func textField_updatesSelectionInteractivelyOnMouseDragChanged() {
        final class Model {
            var text: String = "hello world"
        }

        let model = Model()
        let originalText = model.text

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        // Focus text field.
        let focusPoint = Point(130, 40)
        tester.sendMouseEvent(at: focusPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: focusPoint, phase: .ended, time: 0.01)

        // Drag-selection: `.changed` from platform can come with `button = .none`.
        tester.sendMouseEvent(
            at: Point(12, 40),
            button: .left,
            phase: .began,
            time: 0.02
        )
        tester.sendMouseEvent(
            at: Point(500, 40),
            button: .none,
            phase: .changed,
            time: 0.03
        )
        tester.sendMouseEvent(
            at: Point(500, 40),
            button: .left,
            phase: .ended,
            time: 0.04
        )

        // Replacement confirms selection was updated during drag.
        tester.sendTextInput("X", time: 0.05)
        #expect(model.text != originalText)
        #expect(model.text.count < originalText.count)
    }

    @Test
    func textField_mainArrowLeftMovesCaretToPreviousWordBoundary() {
        final class Model {
            var text: String = "hello world test"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        let focusPoint = Point(130, 40)
        tester.sendMouseEvent(at: focusPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: focusPoint, phase: .ended, time: 0.01)

        tester.sendKeyEvent(.pageDown, time: 0.02)
        tester.sendKeyEvent(.arrowLeft, modifiers: [.main], time: 0.03)
        tester.sendTextInput("X", time: 0.04)

        #expect(model.text == "hello world Xtest")
    }

    @Test
    func textField_mainArrowRightMovesCaretToNextWordBoundary() {
        final class Model {
            var text: String = "hello world test"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        let focusPoint = Point(130, 40)
        tester.sendMouseEvent(at: focusPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: focusPoint, phase: .ended, time: 0.01)

        tester.sendKeyEvent(.home, time: 0.02)
        tester.sendKeyEvent(.arrowRight, modifiers: [.main], time: 0.03)
        tester.sendTextInput("X", time: 0.04)

        #expect(model.text == "helloX world test")
    }

    @Test
    func textField_doubleClickSelectsWord() {
        final class Model {
            var text: String = "hello world"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 240, height: 36)
        }
        .setSize(Size(width: 260, height: 80))
        .performLayout()

        let worldPoint = Point(70, 40)

        tester.sendMouseEvent(at: worldPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: worldPoint, phase: .ended, time: 0.05)
        tester.sendMouseEvent(at: worldPoint, phase: .began, time: 0.15)
        tester.sendMouseEvent(at: worldPoint, phase: .ended, time: 0.20)

        tester.sendTextInput("X", time: 0.25)
        #expect(model.text == "hello X")
    }

    @Test
    func textField_fixedWidthWithoutHeightExpandsVerticallyForLongText() {
        final class Model {
            var text: String = "this is a very long value that should wrap into multiple visual rows"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 120)
        }
        .setSize(Size(width: 300, height: 240))
        .performLayout()

        var textFieldNode: TextFieldViewNode?
        for y in stride(from: Float(4), through: Float(220), by: Float(8)) {
            for x in stride(from: Float(4), through: Float(280), by: Float(8)) {
                if let node = tester.click(at: Point(x, y)) as? TextFieldViewNode {
                    textFieldNode = node
                    break
                }
            }
            if textFieldNode != nil {
                break
            }
        }
        #expect(textFieldNode != nil)
        #expect((textFieldNode?.frame.height ?? 0) > 36)
    }

    @Test
    func textField_fixedHeightKeepsProvidedHeight() {
        final class Model {
            var text: String = "this is a very long value that should scroll horizontally"
        }

        let model = Model()

        let tester = ViewTester {
            TextField(
                "Type here",
                text: Binding(
                    get: { model.text },
                    set: { model.text = $0 }
                )
            )
            .frame(width: 120, height: 36)
        }
        .setSize(Size(width: 300, height: 120))
        .performLayout()

        var textFieldNode: TextFieldViewNode?
        for y in stride(from: Float(4), through: Float(110), by: Float(8)) {
            for x in stride(from: Float(4), through: Float(280), by: Float(8)) {
                if let node = tester.click(at: Point(x, y)) as? TextFieldViewNode {
                    textFieldNode = node
                    break
                }
            }
            if textFieldNode != nil {
                break
            }
        }
        #expect(textFieldNode != nil)
        #expect(textFieldNode?.frame.height == 36)
    }
}
