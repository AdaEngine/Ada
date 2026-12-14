import Foundation
import Testing

@testable import AdaEditor

@Suite("Native shared editing text")
struct EditorSessionSharedTextTests {
    private typealias SharedText = EditorSessionSharedText

    @Test("local recovery preserves a paste that exceeds the wire operation limit")
    func recoversLargeLocalPaste() {
        let pasted = String(repeating: "x", count: 100_000)
        let changes: [EditorSessionSharedText.Change] = [
            .init(from: 1, to: 3, insert: pasted),
            .init(from: 3, to: 4, insert: "😺")
        ]
        #expect(SharedText.proposedText(base: "a😀z", changes: changes) == "a" + pasted + "😺")
        #expect(SharedText.proposedText(base: "a😀z", changes: [.init(from: 2, to: 2, insert: pasted)]) == nil)
    }

    @Test("concurrent insertions preserve both runs in either delivery order")
    func concurrentInsertions() throws {
        var alice = SharedText("abcd")
        var bob = SharedText("abcd")
        let left = try change(&alice, [.init(from: 2, to: 2, insert: "XY")], 1, author: "Alice")
        let right = try change(&bob, [.init(from: 2, to: 2, insert: "12")], 2, author: "Bob")
        #expect(alice.apply(right, author: "Bob") == true)
        #expect(bob.apply(left, author: "Alice") == true)
        #expect(alice.text == "ab12XYcd")
        #expect(bob.text == alice.text)
        #expect(alice.apply(right, author: "Bob") == true)
        #expect(alice.text == "ab12XYcd")
    }

    @Test("a wire transaction uses UTF-16 ranges, scalar identifiers and exact text")
    func utf16AndWire() throws {
        var document = SharedText("a😀e\u{301}\r\nZ")
        #expect(document.makeChange([.init(from: 2, to: 3, insert: "😸")], id: uuid(1)) == nil)
        let operation = try change(
            &document,
            [
                .init(from: 1, to: 3, insert: "😸"),
                .init(from: 3, to: 5, insert: "é"),
                .init(from: 7, to: 8, insert: "Q")
            ],
            1,
            author: "Alice"
        )
        #expect(Array(document.text.utf8) == Array("a😸é\r\nQ".utf8))
        #expect(operation.removes == [
            .init(run: "base", start: 1, count: 3),
            .init(run: "base", start: 6, count: 1)
        ])
        #expect(operation.inserts?.map(\.after) == ["base:0", "base:1", "base:5"])

        let rootInsertion = try #require(
            document.makeChange([.init(from: 0, to: 0, insert: "🙂")], id: uuid(2))
        )
        let data = try JSONEncoder().encode(rootInsertion)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let inserts = try #require(json["inserts"] as? [[String: Any]])
        #expect(inserts.first?["after"] is NSNull)
        let decoded = try JSONDecoder().decode(SharedText.Operation.self, from: data)
        #expect(document.apply(decoded, author: "Alice") == true)
        #expect(Array(document.text.utf8) == Array("🙂a😸é\r\nQ".utf8))
    }

    @Test("Web operation IDs can anchor a later edit to an inserted scalar")
    func importedWireOperation() throws {
        var document = SharedText("ab")
        let web = """
        {"id":"\(uuid(1))","clock":1,"kind":"change","inserts":[{"after":"base:0","text":"😀x"}],"removes":[]}
        """
        let operation = try JSONDecoder().decode(SharedText.Operation.self, from: Data(web.utf8))
        #expect(document.apply(operation, author: "Alice") == true)
        let next = try change(&document, [.init(from: 3, to: 4, insert: "Y")], 2, author: "Bob")
        #expect(next.inserts?.first?.after == "\(uuid(1)).0:0")
        #expect(next.removes == [.init(run: "\(uuid(1)).0", start: 1, count: 1)])
        #expect(document.text == "a😀Yb")
    }

    @Test("undoing one author's deletion preserves the other author's overlapping deletion")
    func independentDeletions() throws {
        var alice = SharedText("abc")
        var bob = SharedText("abc")
        let left = try change(&alice, [.init(from: 1, to: 2, insert: "")], 1, author: "Alice")
        let right = try change(&bob, [.init(from: 1, to: 2, insert: "")], 2, author: "Bob")
        #expect(alice.apply(right, author: "Bob") == true)
        #expect(bob.apply(left, author: "Alice") == true)
        let undoLeft = try visibility(&alice, left, active: false, number: 3, author: "Alice")
        #expect(bob.apply(undoLeft, author: "Bob") == false)
        #expect(bob.apply(undoLeft, author: "Alice") == true)
        #expect(alice.text == "ac")
        #expect(bob.text == "ac")
        let undoRight = try visibility(&bob, right, active: false, number: 4, author: "Bob")
        #expect(alice.apply(undoRight, author: "Bob") == true)
        #expect(alice.text == "abc")
        #expect(bob.text == "abc")
    }

    @Test("undo and redo of an insertion preserve remote descendants and deletes")
    func preserveRemoteEffects() throws {
        var document = SharedText("ab")
        let insert = try change(&document, [.init(from: 1, to: 1, insert: "xyz")], 1, author: "Alice")
        _ = try change(&document, [.init(from: 2, to: 2, insert: "R")], 2, author: "Bob")
        _ = try change(&document, [.init(from: 3, to: 4, insert: "")], 3, author: "Bob")
        #expect(document.text == "axRzb")
        _ = try visibility(&document, insert, active: false, number: 4, author: "Alice")
        #expect(document.text == "aRb")
        _ = try visibility(&document, insert, active: true, number: 5, author: "Alice")
        #expect(document.text == "axRzb")
    }

    @Test("out-of-order visibility updates converge")
    func reorderedVisibility() throws {
        var sender = SharedText("a")
        var recipient = SharedText("a")
        let initial = try change(&sender, [.init(from: 1, to: 1, insert: "b")], 1, author: "Alice")
        let undo = try visibility(&sender, initial, active: false, number: 2, author: "Alice")
        let redo = try visibility(&sender, initial, active: true, number: 3, author: "Alice")
        for operation in [initial, redo, undo] {
            #expect(recipient.apply(operation, author: "Alice") == true)
        }
        #expect(recipient.text == sender.text)
    }

    @Test("a missing dependency rejects the entire change and allows an exact retry")
    func missingDependency() throws {
        var sender = SharedText("abcd")
        var recipient = SharedText("abcd")
        let initial = try change(&sender, [.init(from: 2, to: 2, insert: "👋")], 1, author: "Alice")
        let child = try change(
            &sender,
            [.init(from: 0, to: 1, insert: "A"), .init(from: 4, to: 4, insert: "!")],
            2,
            author: "Alice"
        )
        #expect(recipient.apply(child, author: "Alice") == false)
        #expect(recipient.text == "abcd")
        #expect(recipient.apply(initial, author: "Alice") == true)
        #expect(recipient.apply(child, author: "Alice") == true)
        #expect(recipient.text == "Ab👋!cd")
    }

    @Test("declined and failed workspace writes roll back text and operation identity")
    func rejectedWritesRollback() throws {
        struct SaveFailure: Error {}
        var document = SharedText("ab")
        let operation = try #require(
            document.makeChange([.init(from: 1, to: 2, insert: "X")], id: uuid(1))
        )
        var attempts = 0
        let declined = document.apply(operation, author: "Alice") { text in
            attempts += 1
            #expect(text == "aX")
            return false
        }
        #expect(!declined)
        #expect(document.text == "ab")
        let failed = document.apply(operation, author: "Alice") { _ in
            attempts += 1
            throw SaveFailure()
        }
        #expect(!failed)
        #expect(document.text == "ab")
        let applied = document.apply(operation, author: "Alice") { text in
            attempts += 1
            return text == "aX"
        }
        #expect(applied)
        let duplicate = document.apply(operation, author: "Alice") { _ in
            attempts += 1
            return false
        }
        #expect(duplicate)
        #expect(attempts == 3)
        #expect(document.text == "aX")

        let undo = try #require(document.makeVisibility(target: operation.id, active: false, id: uuid(2)))
        #expect(document.apply(undo, author: "Alice", accept: { _ in false }) == false)
        #expect(document.text == "aX")
        #expect(document.apply(undo, author: "Alice") == true)
        #expect(document.text == "ab")
    }

    @Test("malformed operations and reused IDs leave the document intact")
    func invalidWritesPreserveDocument() throws {
        var document = SharedText("abc")
        let operation = try #require(
            document.makeChange([.init(from: 0, to: 1, insert: "A")], id: uuid(1))
        )
        let invalid = SharedText.Operation(
            id: operation.id,
            clock: operation.clock,
            kind: .change,
            inserts: operation.inserts,
            removes: [.init(run: "base", start: 2, count: 2)]
        )
        #expect(document.apply(invalid, author: "Alice") == false)
        #expect(document.text == "abc")
        #expect(document.apply(operation, author: "Alice") == true)
        #expect(document.apply(operation, author: "Mallory") == false)
        let reused = SharedText.Operation(
            id: operation.id,
            clock: operation.clock,
            kind: .change,
            inserts: [.init(after: nil, text: "bad")],
            removes: operation.removes
        )
        #expect(document.apply(reused, author: "Alice") == false)
        #expect(document.text == "Abc")
    }

    @Test("deleting a large continuous range has one wire range")
    func compressedRemoval() throws {
        var document = SharedText(String(repeating: "abcdefgh", count: 12_500))
        let deletion = try change(&document, [.init(from: 0, to: 99_999, insert: "")], 1, author: "Alice")
        #expect(deletion.removes == [.init(run: "base", start: 0, count: 99_999)])
        #expect(document.text == "h")
    }

    private func uuid(_ number: Int) -> String {
        let hex = String(number, radix: 16)
        return "00000000-0000-4000-8000-" + String(repeating: "0", count: 12 - hex.count) + hex
    }

    private func change(
        _ document: inout SharedText, _ edits: [SharedText.Change], _ number: Int, author: String
    ) throws -> SharedText.Operation {
        let operation = try #require(document.makeChange(edits, id: uuid(number)))
        #expect(document.apply(operation, author: author) == true)
        return operation
    }

    private func visibility(
        _ document: inout SharedText, _ target: SharedText.Operation, active: Bool, number: Int, author: String
    ) throws -> SharedText.Operation {
        let operation = try #require(document.makeVisibility(target: target.id, active: active, id: uuid(number)))
        #expect(document.apply(operation, author: author) == true)
        return operation
    }
}
