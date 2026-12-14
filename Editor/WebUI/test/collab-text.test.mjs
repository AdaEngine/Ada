import assert from "node:assert/strict";
import test from "node:test";

import { GuestSession, HostSession } from "../src/collab/session.js";
import { sharedSnapshot } from "../src/collab/protocol.js";
import { template } from "../src/documents.js";
import { encode } from "../src/platform.js";

const path = "Sources/Game.ada";

async function until(predicate) {
  for (let attempt = 0; attempt < 100; attempt++) {
    if (predicate()) return;
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
}

async function room(t, baseline = "game", delay, localFiles = {}) {
  const members = new Map(),
    frames = [],
    writes = [];
  let text = baseline;
  const host = new HostSession({
    peerID: "host",
    name: "Host",
    editing: true,
    connection: {
      send(message, to) {
        frames.push({ message, to });
        // A state header may be delivered after its first chunk.
        const deliver = () =>
          members.get(to)?.message("host", structuredClone(message));
        if (delay?.(message, to, deliver)) return;
        if (message.type === "edit.text.state") setTimeout(deliver, 2);
        else queueMicrotask(deliver);
      },
      close() {},
    },
    text: {
      read: (file) => (file === path ? text : (localFiles[file] ?? null)),
      commit(change) {
        if (change.path !== path || change.before !== text) return false;
        text = change.text;
        writes.push(change);
        return true;
      },
    },
  });
  t.after(() => host.end());
  const snapshot = template(3);
  snapshot.files.find((entry) => entry.path === path).data = encode(text);
  await host.publish(sharedSnapshot(snapshot));

  async function join(peerID) {
    const guest = new GuestSession({
      peerID,
      name: peerID,
      editing: true,
      connection: {
        send: (message) =>
          queueMicrotask(() => host.message(peerID, structuredClone(message))),
        close() {},
      },
    });
    members.set(peerID, guest);
    guest.control({ kind: "ready", peerID: "host" });
    await until(() => host.waiting.has(peerID));
    host.admit(peerID);
    await until(() => guest.editingReady);
    return guest;
  }
  return {
    host,
    frames,
    writes,
    join,
    async replaceFile(replacement) {
      snapshot.files = snapshot.files.filter((entry) => entry.path !== path);
      if (!snapshot.files.some((entry) => entry.path === "Sources/Utility.ada"))
        snapshot.files.push({ path: "Sources/Utility.ada", data: encode("") });
      if (replacement !== null) {
        text = replacement;
        snapshot.files.push({ path, data: encode(text) });
      }
      await host.publish(sharedSnapshot(snapshot));
    },
  };
}

test("replicas reopen a recreated path under its new document identity", async (t) => {
  const { host, join, replaceFile } = await room(t);
  const guest = await join("anna");
  host.openText(path);
  guest.openText(path);
  await until(
    () => host.textDocument(path)?.ready && guest.textDocument(path)?.ready,
  );
  const prior = guest.textDocument(path)?.identity;
  assert.ok(prior);

  await replaceFile(null);
  await until(() => !guest.files.some((entry) => entry.path === path));
  assert.equal(host.textDocument(path), null);
  assert.equal(guest.textDocument(path), null);
  guest.openText(path);
  assert.equal(guest.textDocument(path), null);

  await replaceFile("new incarnation");
  await until(() => guest.files.some((entry) => entry.path === path));
  host.openText(path);
  guest.openText(path);
  await until(
    () => host.textDocument(path)?.ready && guest.textDocument(path)?.ready,
  );
  assert.equal(host.textDocument(path)?.text, "new incarnation");
  assert.equal(guest.textDocument(path)?.text, "new incarnation");
  assert.notEqual(guest.textDocument(path)?.identity, prior);
  assert.equal(
    guest.textDocument(path)?.identity,
    host.textDocument(path)?.identity,
  );
});

test("deleting a shared file retires its whole lease and all older waiters", async (t) => {
  const { host, frames, join, replaceFile } = await room(t);
  await replaceFile("game");
  const owner = await join("anna");
  const waiter = await join("brian");
  const other = await join("carla");
  const held = crypto.randomUUID();
  const queued = crypto.randomUUID();
  const independent = crypto.randomUUID();
  const secondPath = "Sources/Utility.ada";
  const reply = (request, state) =>
    frames.find(
      ({ message }) => message.request === request && message.state === state,
    )?.message;

  owner.editLease({
    type: "edit.acquire",
    request: held,
    paths: [path, secondPath],
  });
  await until(() => reply(held, "granted"));
  waiter.editLease({ type: "edit.acquire", request: queued, paths: [path] });
  other.editLease({
    type: "edit.acquire",
    request: independent,
    paths: [secondPath],
  });
  await until(() => reply(queued, "queued") && reply(independent, "queued"));
  assert.ok(reply(queued, "queued"));
  assert.ok(reply(independent, "queued"));

  await replaceFile(null);
  await until(
    () =>
      reply(held, "released") &&
      reply(queued, "released") &&
      reply(independent, "granted"),
  );
  assert.equal(reply(held, "released")?.reason, "canceled");
  assert.equal(reply(queued, "released")?.reason, "canceled");
  assert.ok(reply(independent, "granted"));

  await replaceFile("new incarnation");
  assert.equal(reply(queued, "granted"), undefined);
  assert.equal(
    host.ownsEditLease("anna", held, reply(held, "granted")?.generation, [
      path,
      secondPath,
    ]),
    false,
  );
});

test("two admitted editors converge from simultaneous unacknowledged inserts", async (t) => {
  const { frames, writes, join } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  a.connection.send({
    type: "edit.text.open",
    path,
    request: crypto.randomUUID(),
  });
  await until(() =>
    frames.some(({ message }) => message.type === "edit.text.state"),
  );
  assert.ok(
    frames.some(({ message }) => message.type === "edit.text.state"),
    "the host publishes a live text state to the admitted editor",
  );

  a.openText(path);
  b.openText(path);
  await until(() => a.textDocument(path)?.ready && b.textDocument(path)?.ready);
  assert.equal(a.textDocument(path)?.text, "game");
  assert.equal(b.textDocument(path)?.text, "game");

  assert.equal(a.editText(path, [{ from: 0, to: 0, insert: "A" }]), true);
  assert.equal(b.editText(path, [{ from: 0, to: 0, insert: "B" }]), true);
  assert.equal(
    a.textDocument(path).text,
    "Agame",
    "typing appears before the next relay turn",
  );
  assert.equal(b.textDocument(path).text, "Bgame");
  await until(
    () =>
      writes.length === 2 &&
      a.textDocument(path).text === b.textDocument(path).text,
  );
  assert.match(a.textDocument(path).text, /^(AB|BA)game$/);
  assert.equal(a.textDocument(path).text, b.textDocument(path).text);
  assert.equal(writes.length, 2);

  const late = await join("late");
  late.openText(path);
  await until(() => late.textDocument(path)?.ready);
  assert.equal(
    late.textDocument(path)?.text,
    a.textDocument(path).text,
    "a late editor receives the accepted live state before it is saved",
  );
});

test("an edit racing a lease grant stays available to its author", async (t) => {
  const { host, writes, join } = await room(t);
  const a = await join("anna");
  a.connection.send({
    type: "edit.text.open",
    path,
    request: crypto.randomUUID(),
  });
  await until(() => host.editingLocks !== null);
  assert.equal(
    typeof a.openText,
    "function",
    "the editor opens a live text buffer",
  );
  a.openText(path);
  await until(() => a.textDocument(path)?.ready);
  const request = crypto.randomUUID();
  host.editLease({ type: "edit.acquire", request, paths: [path] });
  assert.equal(a.editText(path, [{ from: 0, to: 0, insert: "keep " }]), true);
  await until(() => a.textDocument(path)?.conflict);
  assert.equal(
    writes.length,
    0,
    "the current lease prevents the racing edit from committing",
  );
  assert.equal(a.textDocument(path).text, "game");
  assert.equal(a.textDocument(path).conflict?.proposed, "keep game");
  host.editLease({ type: "edit.release", request });
  await until(() => a.textDocument(path)?.text === "keep game");
  assert.equal(
    writes.length,
    1,
    "an unchanged range is replayed after release",
  );
});

test("named text carets follow Unicode edits and stay within the viewed file", async (t) => {
  const { frames, host, join } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  const observer = await join("observer");
  a.openText(path);
  b.openText(path);
  host.openText(path);
  await until(
    () =>
      a.textDocument(path)?.ready &&
      b.textDocument(path)?.ready &&
      host.textDocument(path)?.ready,
  );

  assert.equal(a.editText(path, [{ from: 0, to: 0, insert: "😀" }]), true);
  a.setTextCaret(path, { anchor: 0, head: 2 });
  await until(() => b.textCarets(path)[0]?.head === 2);
  assert.deepEqual(
    b
      .textCarets(path)
      .map(({ name, anchor, head }) => ({ name, anchor, head })),
    [{ name: "anna", anchor: 0, head: 2 }],
  );
  assert.equal(host.textCarets(path)[0]?.name, "anna");
  assert.equal(a.textCarets(path).length, 0);
  assert.equal(
    frames.some(
      ({ to, message }) =>
        to === "observer" && message.type === "edit.text.cursor",
    ),
    false,
  );

  const document = frames.find(
    ({ to, message }) => to === "anna" && message.type === "edit.text.state",
  )?.message.document;
  assert.ok(document);
  const received = () =>
    frames.filter(({ message }) => message.type === "edit.text.cursor").length;
  const beforeSpoof = received();
  observer.connection.send({
    type: "edit.text.cursor",
    path,
    document,
    sequence: 1,
    caret: { anchor: null, head: null },
    from: "anna",
  });
  await new Promise(setImmediate);
  assert.equal(
    received(),
    beforeSpoof,
    "a peer must open the live state before it can publish a caret",
  );

  observer.openText(path);
  await until(() => observer.textCarets(path)[0]?.head === 2);
  assert.equal(
    observer.textCarets(path)[0]?.name,
    "anna",
    "a new viewer receives the current named caret",
  );

  assert.equal(b.editText(path, [{ from: 0, to: 0, insert: "!" }]), true);
  assert.equal(b.textCarets(path)[0]?.head, 3);
  const sent = () =>
    frames.filter(({ message }) => message.type === "edit.text.cursor").length;
  const before = sent();
  a.setTextCaret(path, { anchor: 0, head: 2 });
  a.setTextCaret(path, { anchor: 0, head: 2 });
  await until(() => a.textDocument(path)?.text === "!😀game");
  assert.equal(sent(), before);

  a.setTextCaret(path, null);
  await until(() => b.textCarets(path).length === 0);
  assert.deepEqual(b.textCarets(path), []);
});

test("shared text state chunks never split a UTF-16 surrogate pair", async (t) => {
  // The baseline starts 13 code units into the encoded state.
  const baseline = "x".repeat(20 * 1024 - 14) + "😀end";
  const { frames, join } = await room(t, baseline);
  const a = await join("anna");
  a.openText(path);
  await until(() => a.textDocument(path)?.ready);
  assert.equal(a.textDocument(path)?.text, baseline);
  const chunks = frames
    .filter(({ message }) => message.type === "edit.text.chunk")
    .map(({ message }) => message.data);
  assert.equal(chunks.length, 2);
  assert.ok(chunks.every((chunk) => !/[\ud800-\udfff]/u.test(chunk)));
});

test("lease release waits for current authority state before replaying overlapping input", async (t) => {
  const lagging = [];
  const { host, writes, join } = await room(
    t,
    "game",
    (message, to, deliver) => {
      if (to !== "anna" || message.type !== "edit.text.accepted") return false;
      lagging.push(deliver);
      return true;
    },
  );
  const a = await join("anna");
  a.openText(path);
  host.openText(path);
  await until(
    () => a.textDocument(path)?.ready && host.textDocument(path)?.ready,
  );

  const request = crypto.randomUUID();
  let grant;
  host.onEditLease = (response) => {
    if (response.state === "granted") grant = response;
  };
  host.editLease({ type: "edit.acquire", request, paths: [path] });
  assert.equal(a.editText(path, [{ from: 0, to: 1, insert: "G" }]), true);
  await until(() => a.textDocument(path)?.conflict);
  assert.ok(grant);
  assert.equal(await host.submitAgentText(path, 0, "Xame", grant), true);
  host.editLease({
    type: "edit.release",
    request,
    generation: grant.generation,
  });

  await until(() => a.textDocument(path)?.conflict?.reason === "changed");
  assert.equal(a.textDocument(path)?.text, "Xame");
  assert.equal(a.textDocument(path)?.conflict?.proposed, "Game");
  assert.equal(
    writes.length,
    1,
    "the older pending replacement is never published",
  );
  assert.equal(lagging.length, 1);
  lagging[0]();
  assert.equal(a.textDocument(path)?.text, "Xame");
});

test("native lowercase author IDs acknowledge a browser's optimistic operation", async (t) => {
  const { host, writes, join } = await room(t);
  const a = await join("01234567-89AB-4CDE-8123-456789ABCDEF");
  const send = host.connection.send;
  host.connection.send = (message, to) =>
    send(
      message.type === "edit.text.accepted"
        ? { ...message, author: message.author.toLowerCase() }
        : message,
      to,
    );
  a.openText(path);
  await until(() => a.textDocument(path)?.ready);
  assert.equal(a.editText(path, [{ from: 0, to: 0, insert: "our " }]), true);
  await until(() => a.textDocument(path)?.revision === 1);
  assert.equal(writes.length, 1);
  assert.equal(
    a.textDocument(path).conflict,
    null,
    "an accepted edit is acknowledged regardless of author UUID casing",
  );
  assert.equal(a.textHistory(path, true), true);
  await until(() => writes.length === 2);
  assert.equal(a.textDocument(path).text, "game");
});

test("the text authority compares exact host bytes for mixed and lone CR line endings", async (t) => {
  for (const baseline of ["a\r\nb\nc", "a\rb"]) {
    const { writes, join } = await room(t, baseline);
    const editor = await join("anna");
    editor.openText(path);
    await until(() => editor.textDocument(path)?.ready);
    const index = editor.textDocument(path).text.length;
    assert.equal(
      editor.editText(path, [{ from: index, to: index, insert: "!" }]),
      true,
    );
    await until(
      () => writes.length === 1 || editor.textDocument(path)?.conflict,
    );
    assert.equal(
      writes.length,
      1,
      "typing into an existing portable file reaches the host workspace",
    );
    assert.equal(writes[0].before, baseline);
    assert.equal(writes[0].text, baseline + "!");
  }
});

test("applying a reviewed resolution rechecks the shared revision at the host", async (t) => {
  const { host, writes, join } = await room(
    t,
    "game",
    (message, to) => to === "anna" && message.type === "edit.text.accepted",
  );
  const a = await join("anna");
  a.openText(path);
  host.openText(path);
  await until(
    () => a.textDocument(path)?.ready && host.textDocument(path)?.ready,
  );

  const request = crypto.randomUUID();
  let grant;
  host.onEditLease = (response) => {
    if (response.state === "granted") grant = response;
  };
  host.editLease({ type: "edit.acquire", request, paths: [path] });
  assert.equal(a.editText(path, [{ from: 0, to: 1, insert: "G" }]), true);
  await until(() => a.textDocument(path)?.conflict);
  assert.ok(grant);
  assert.equal(await host.submitAgentText(path, 0, "Xame", grant), true);
  host.editLease({
    type: "edit.release",
    request,
    generation: grant.generation,
  });
  await until(
    () =>
      a.textDocument(path)?.conflict?.reason === "changed" &&
      a.textDocument(path)?.text === "Xame",
  );

  assert.equal(host.editText(path, [{ from: 0, to: 1, insert: "Y" }]), true);
  await until(() => writes.length === 2);
  assert.equal(a.textDocument(path).revision, 1);
  assert.equal(a.resolveText(path, 1, "Game"), true);
  await until(
    () => writes.length === 3 || a.textDocument(path)?.revision === 2,
  );
  assert.equal(
    writes.length,
    2,
    "a reviewed replacement cannot commit over a newer shared value",
  );
  assert.equal(a.textDocument(path)?.text, "Yame");
  assert.equal(a.textDocument(path)?.conflict?.proposed, "Game");
  a.rememberTextResolution(path, "Game after review");
  a.leave();
  assert.deepEqual(a.pendingText, [{ path, text: "Game after review" }]);
});

test("leaving a shared editor preserves its unacknowledged text for recovery", async (t) => {
  const { join } = await room(
    t,
    "game",
    (message, to) => to === "anna" && message.type === "edit.text.accepted",
  );
  const editor = await join("anna");
  editor.openText(path);
  await until(() => editor.textDocument(path)?.ready);
  assert.equal(
    editor.editText(path, [{ from: 0, to: 0, insert: "draft " }]),
    true,
  );
  editor.leave();
  assert.equal(editor.snapshot, null);
  assert.deepEqual(editor.pendingText, [{ path, text: "draft game" }]);
});

test("disjoint replacements retain untouched mixed line endings and Undo restores them", async (t) => {
  const baseline = "a\r\nb\nc\r\nd";
  const { writes, join } = await room(t, baseline);
  const a = await join("anna");
  a.openText(path);
  await until(() => a.textDocument(path)?.ready);
  assert.equal(
    a.editText(path, [
      { from: 0, to: 1, insert: "A" },
      { from: 6, to: 7, insert: "D" },
    ]),
    true,
  );
  await until(
    () => writes.length === 1 && a.textDocument(path)?.revision === 1,
  );
  assert.equal(writes[0].text, "A\r\nb\nc\r\nD");
  assert.equal(a.textHistory(path, true), true);
  await until(() => writes.length === 2);
  assert.equal(writes[1].text, baseline);
});

test("visible CodeMirror anchors survive repeated and disjoint peer edits before redraw", async (t) => {
  const cases = [
    {
      baseline: "abc",
      remote: [{ from: 0, to: 0, insert: "X" }],
      peerText: "Xabc",
      proposed: "aBc",
      result: "XaBc",
    },
    {
      baseline: "aa",
      remote: [{ from: 0, to: 0, insert: "a" }],
      peerText: "aaa",
      proposed: "aB",
      result: "aaB",
    },
    {
      baseline: "abc",
      remote: [
        { from: 0, to: 0, insert: "X" },
        { from: 3, to: 3, insert: "Y" },
      ],
      peerText: "XabcY",
      proposed: "aBc",
      result: "XaBcY",
    },
  ];
  for (const scenario of cases) {
    const { writes, join } = await room(t, scenario.baseline);
    const anna = await join("anna");
    const mia = await join("mia");
    anna.openText(path);
    mia.openText(path);
    await until(
      () => anna.textDocument(path)?.ready && mia.textDocument(path)?.ready,
    );
    const drawn = anna.textDocument(path);
    assert.equal(mia.editText(path, scenario.remote), true);
    await until(() => anna.textDocument(path)?.text === scenario.peerText);
    assert.equal(
      anna.editText(path, [{ from: 1, to: 2, insert: "B" }], {
        identity: drawn.identity,
        editingProjection: drawn.editingProjection,
        startingText: drawn.text,
        proposed: scenario.proposed,
      }),
      true,
    );
    await until(() => writes.length === 2);
    assert.equal(writes[1]?.text, scenario.result);
  }
});

test("the published portable inventory gates live file access even with a workspace reader", async (t) => {
  const local = "Sources/Local.ada";
  const { frames, join } = await room(t, "game", undefined, {
    [local]: "local only",
  });
  const a = await join("anna");
  a.openText(local);
  assert.equal(a.textDocument(local), null);
  const request = crypto.randomUUID();
  a.connection.send({ type: "edit.text.open", path: local, request });
  await until(() => frames.some(({ message }) => message.request === request));
  assert.deepEqual(
    frames.filter(({ message }) => message.request === request),
    [
      {
        to: "anna",
        message: { type: "edit.text.unavailable", path: local, request },
      },
    ],
  );
});
