import assert from "node:assert/strict";
import test from "node:test";
import { Document, scene, scenePath, template } from "../src/documents.js";
import { newScene } from "../src/scenes.js";
import { Studio } from "../src/studio.js";

test("streaming and changing the draft reuse the open scene, edits and collaboration stay live", () => {
  globalThis.window = { addEventListener() {} };
  const studio = new Studio();
  const doc = new Document(template(2));
  studio.document = doc;
  const initial = studio.scene;
  studio.selected = initial.entities[1].id;
  doc.append({ role: "user", content: "Update my game" });
  doc.chat((chat) => (chat.sessions[0].draft = "Now add stars"));
  studio.emitStream();
  assert.ok(studio.scene === initial, "Unchanged scene was decoded again");
  assert.equal(studio.entity, initial.entities[1]);
  assert.throws(() => (studio.entity.name = "Accidental change"), TypeError);
  const copy = scene(doc.snapshot);
  copy.entities[1].name = "Pending edit";
  assert.equal(studio.entity.name, "Player");
  doc.scene((value) => (value.entities[1].name = "Runner"));
  assert.equal(studio.entity.name, "Runner");
  doc.undo();
  assert.equal(studio.entity.name, "Player");
  doc.redo();
  assert.equal(studio.entity.name, "Runner");
  const path = scenePath(doc.snapshot);
  newScene(doc, "Next");
  assert.equal(studio.scene.scene.name, "Next");
  doc.openScene(path);
  assert.equal(studio.entity.name, "Runner");
  let shared;
  studio.collab.sharedScene = (open) => open === path && shared;
  shared = { value: copy };
  assert.equal(studio.entity.name, "Pending edit");
  shared = null;
  assert.equal(studio.entity.name, "Runner");
  studio.document = new Document(template(2, "Other"));
  assert.equal(studio.scene.scene.name, "Other");
  assert.equal(studio.entity, undefined);
});

test("chat edits count escaped UTF-8 bytes without re-encoding unchanged large tool output", (t) => {
  const doc = new Document(template(2));
  const large = "☀\n".repeat(90000);
  doc.append({ role: "tool", toolCallID: "one", content: large });
  const encode = t.mock.method(TextEncoder.prototype, "encode");
  doc.chat((chat) => (chat.sessions[0].draft = "Another change"));
  doc.append({ role: "assistant", content: "Done" });
  assert.ok(
    encode.mock.calls.every(({ arguments: [text] }) => text.length < 4096),
    "Large tool result was serialized again",
  );
  encode.mock.restore();
  // Exercise multi-byte text, JSON escaping, and the same limit after reload.
  for (let i = 0; i < 8; i++)
    doc.append({ role: "tool", toolCallID: "more-" + i, content: large });
  const current = doc.snapshot;
  assert.ok(
    Buffer.byteLength(JSON.stringify(current.messages)) < 4 * 1024 * 1024,
  );
  for (const project of [doc, new Document(current)]) {
    const snapshot = project.snapshot;
    assert.throws(
      () => project.append({ role: "tool", content: large }),
      /Chat history exceeds/,
    );
    assert.equal(project.snapshot, snapshot);
  }
  doc.snapshot.messages[0].content = "☀".repeat(300000);
  assert.throws(() => doc.chat(() => {}), /Chat history exceeds/);
});
