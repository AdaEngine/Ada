import assert from "node:assert/strict";
import test from "node:test";
import { SharedText } from "../src/collab/shared-text.js";
import { mapTextSelection } from "../src/collab/text-session.js";

const uuid = (number) =>
  `00000000-0000-4000-8000-${number.toString(16).padStart(12, "0")}`;

const edit = (from, to, insert = "") => ({ from, to, insert });

function change(document, changes, id, author) {
  const operation = document.makeChange(changes, uuid(id));
  assert.ok(operation);
  assert.equal(document.apply(operation, author), true);
  return operation;
}

function visibility(document, target, active, id, author) {
  const operation = document.makeVisibility(target.id, active, uuid(id));
  assert.ok(operation);
  assert.equal(document.apply(operation, author), true);
  return operation;
}

test("a local selection retains scalar anchors across disjoint peer changes", () => {
  const document = new SharedText("ab😀defghij");
  const old = {
    identity: "current",
    editingProjection: document.captureEdits(),
  };
  change(document, [edit(0, 0, "X"), edit(11, 11, "Y")], 1, "Alice");
  const current = {
    identity: "current",
    editingProjection: document.captureEdits(),
  };
  assert.equal(document.text, "Xab😀defghijY");
  assert.deepEqual(mapTextSelection(old, current, { anchor: 5, head: 7 }), {
    anchor: 6,
    head: 8,
  });
  assert.equal(document.text.slice(6, 8), "ef");
  assert.deepEqual(mapTextSelection(old, current, { anchor: 7, head: 5 }), {
    anchor: 8,
    head: 6,
  });
  assert.equal(
    mapTextSelection(
      old,
      { ...current, identity: "recreated" },
      { anchor: 5, head: 7 },
    ),
    null,
  );
});

test("concurrent insertions preserve both runs in either delivery order", () => {
  const alice = new SharedText("abcd");
  const bob = new SharedText("abcd");
  const left = change(alice, [edit(2, 2, "XY")], 1, "Alice");
  const right = change(bob, [edit(2, 2, "12")], 2, "Bob");
  assert.equal(alice.apply(right, "Bob"), true);
  assert.equal(bob.apply(left, "Alice"), true);
  assert.equal(alice.text, "ab12XYcd");
  assert.equal(bob.text, alice.text);
  assert.equal(alice.apply(right, "Bob"), true);
  assert.equal(alice.text, bob.text);
});

test("a causally later insert goes before the existing right neighbor", () => {
  const document = new SharedText("ab");
  change(document, [edit(1, 1, "x")], 1, "Alice");
  change(document, [edit(1, 1, "y")], 2, "Bob");
  change(document, [edit(3, 3, "z")], 3, "Alice");
  assert.equal(document.text, "ayxzb");
});

test("one transaction uses UTF-16 ranges against the exact prior text", () => {
  const document = new SharedText("a😀e\u0301\r\nZ");
  assert.equal(document.makeChange([edit(2, 3, "😸")], uuid(1)), null);
  assert.equal(document.makeChange([edit(1, 3, "\uD800")], uuid(1)), null);
  const operation = change(
    document,
    [edit(1, 3, "😸"), edit(3, 5, "é"), edit(7, 8, "Q")],
    1,
    "Alice",
  );
  assert.equal(document.text, "a😸é\r\nQ");
  assert.deepEqual(operation.removes, [
    { run: "base", start: 1, count: 3 },
    { run: "base", start: 6, count: 1 },
  ]);
  assert.deepEqual(
    operation.inserts.map(({ after }) => after),
    ["base:0", "base:1", "base:5"],
  );
});

test("deletion tags belong to their authors and concurrent deletes survive undo", () => {
  const alice = new SharedText("abc");
  const bob = new SharedText("abc");
  const left = change(alice, [edit(1, 2)], 1, "Alice");
  const right = change(bob, [edit(1, 2)], 2, "Bob");
  assert.equal(alice.apply(right, "Bob"), true);
  assert.equal(bob.apply(left, "Alice"), true);
  const undoLeft = visibility(alice, left, false, 3, "Alice");
  assert.equal(bob.apply(undoLeft, "Bob"), false);
  assert.equal(bob.apply(undoLeft, "Alice"), true);
  assert.equal(alice.text, "ac");
  assert.equal(bob.text, "ac");
  const undoRight = visibility(bob, right, false, 4, "Bob");
  assert.equal(alice.apply(undoRight, "Bob"), true);
  assert.equal(alice.text, "abc");
  assert.equal(bob.text, "abc");
});

test("undoing an insertion preserves remote descendants and redo does not clear a remote delete", () => {
  const document = new SharedText("ab");
  const insert = change(document, [edit(1, 1, "xyz")], 1, "Alice");
  change(document, [edit(2, 2, "R")], 2, "Bob");
  change(document, [edit(3, 4)], 3, "Bob");
  assert.equal(document.text, "axRzb");
  visibility(document, insert, false, 4, "Alice");
  assert.equal(document.text, "aRb");
  visibility(document, insert, true, 5, "Alice");
  assert.equal(document.text, "axRzb");
});

test("visibility converges when undo and redo are delivered out of order", () => {
  const sender = new SharedText("a");
  const recipient = new SharedText("a");
  const initial = change(sender, [edit(1, 1, "b")], 1, "Alice");
  const undo = visibility(sender, initial, false, 2, "Alice");
  const redo = visibility(sender, initial, true, 3, "Alice");
  for (const operation of [initial, redo, undo])
    assert.equal(recipient.apply(operation, "Alice"), true);
  assert.equal(recipient.text, sender.text);
});

test("a missing dependency rejects the entire change and allows an exact retry", () => {
  const sender = new SharedText("abcd");
  const recipient = new SharedText("abcd");
  const initial = change(sender, [edit(2, 2, "👋")], 1, "Alice");
  const child = change(sender, [edit(0, 1, "A"), edit(4, 4, "!")], 2, "Alice");
  assert.equal(recipient.apply(child, "Alice"), false);
  assert.equal(recipient.text, "abcd");
  assert.equal(recipient.apply(initial, "Alice"), true);
  assert.equal(recipient.apply(child, "Alice"), true);
  assert.equal(recipient.text, "Ab👋!cd");
});

test("malformed operations and reused IDs cannot partially mutate the document", () => {
  const document = new SharedText("abc");
  const operation = document.makeChange([edit(0, 1, "A")], uuid(1));
  assert.ok(operation);
  assert.equal(
    document.apply(
      { ...operation, removes: [{ run: "base", start: 2, count: 2 }] },
      "Alice",
    ),
    false,
  );
  assert.equal(document.text, "abc");
  assert.equal(document.apply(operation, "Alice"), true);
  assert.equal(document.apply(operation, "Mallory"), false);
  operation.inserts[0].text = "bad";
  assert.equal(document.apply(operation, "Alice"), false);
  assert.equal(document.text, "Abc");
});

test("declined workspace writes roll back both text and operation identity", () => {
  const document = new SharedText("ab");
  const operation = document.makeChange([edit(1, 2, "X")], uuid(1));
  let attempts = 0;
  assert.equal(
    document.apply(operation, "Alice", (text) => {
      attempts++;
      assert.equal(text, "aX");
      return false;
    }),
    false,
  );
  assert.equal(document.text, "ab");
  assert.equal(
    document.apply(operation, "Alice", () => {
      attempts++;
      throw new Error("write failed");
    }),
    false,
  );
  assert.equal(document.text, "ab");
  assert.equal(
    document.apply(operation, "Alice", (text) => {
      attempts++;
      return text === "aX";
    }),
    true,
  );
  assert.equal(
    document.apply(operation, "Alice", () => attempts++),
    true,
  );
  assert.equal(attempts, 3);
  assert.equal(document.text, "aX");
  const undo = document.makeVisibility(operation.id, false, uuid(2));
  assert.ok(undo);
  assert.equal(
    document.apply(undo, "Alice", () => false),
    false,
  );
  assert.equal(document.text, "aX");
  assert.equal(document.apply(undo, "Alice"), true);
  assert.equal(document.text, "ab");
});

test("deleting a large continuous range has one wire range", () => {
  const document = new SharedText("abcdefgh".repeat(12_500));
  const deletion = change(document, [edit(0, 99_999)], 1, "Alice");
  assert.deepEqual(deletion.removes, [
    { run: "base", start: 0, count: 99_999 },
  ]);
  assert.equal(document.text, "h");
});

test("text carets survive Unicode insertions and anchor deletion", () => {
  const document = new SharedText("a😀b");
  assert.equal(document.anchorAt(0), null);
  assert.equal(document.anchorAt(2), undefined);
  const caret = document.anchorAt(3);
  assert.equal(caret, "base:1");
  assert.equal(document.offsetOfAnchor("base:10"), null);

  change(document, [edit(0, 0, "x")], 1, "Alice");
  assert.equal(document.offsetOfAnchor(caret), 4);
  const deletion = change(document, [edit(2, 4)], 2, "Bob");
  assert.equal(document.text, "xab");
  assert.equal(document.offsetOfAnchor(caret), 2);

  visibility(document, deletion, false, 3, "Bob");
  assert.equal(document.offsetOfAnchor(caret), 4);
});
