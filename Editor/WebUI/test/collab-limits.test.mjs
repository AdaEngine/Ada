// Regressions from review: hostile or unlucky traffic must not break a session.
import test from "node:test";
import assert from "node:assert/strict";
import { RelayConnection } from "../src/collab/relay.js";
import { GuestSession, HostSession } from "../src/collab/session.js";
import {
  decodeMessage,
  encodeMessage,
  describeFiles,
  fileChunks,
  sharedSnapshot,
  validPresence,
} from "../src/collab/protocol.js";
import { template } from "../src/documents.js";
import { bytes, decode, encode } from "../src/platform.js";

const wait = (ms = 30) => new Promise((resolve) => setTimeout(resolve, ms));

class FakeSocket {
  static last;
  sent = [];
  bufferedAmount = 0;
  constructor() {
    FakeSocket.last = this;
  }
  send(data) {
    this.sent.push({ at: Date.now(), data });
  }
  close() {}
}

function connection() {
  const relay = new RelayConnection({
    url: "wss://relay.example",
    ticket: "t",
    sessionID: "S",
    peerID: "H",
    role: "host",
    WebSocket: FakeSocket,
  });
  const socket = FakeSocket.last;
  socket.onopen();
  const messages = () =>
    socket.sent.slice(1).map((entry) => ({
      at: entry.at,
      size: entry.data.byteLength,
      ...decodeMessage(
        bytes(JSON.parse(new TextDecoder().decode(entry.data)).payload),
      ),
    }));
  return { relay, socket, messages };
}

test("forwarding a presence flood stays under the relay limit", (context) => {
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  const { relay, messages } = connection();
  const scene = "Assets/" + "a".repeat(500);
  for (let step = 0; step < 100; step++) {
    for (let sequence = 0; sequence < 40; sequence++)
      for (let to = 0; to < 6; to++)
        relay.send(
          {
            type: "presence",
            from: "flooder",
            scene,
            sequence: step * 40 + sequence,
          },
          `P${to}`,
        );
    context.mock.timers.tick(50);
  }
  for (let step = 0; step < 100; step++) context.mock.timers.tick(50);
  const sent = messages();
  for (const frame of sent) {
    const window = sent
      .filter((f) => f.at >= frame.at && f.at < frame.at + 1000)
      .reduce((sum, f) => sum + f.size, 0);
    assert.ok(window <= 1024 * 1024, `window of ${window} bytes`);
  }
  // Only the newest pose matters, and it does arrive.
  assert.equal(sent.at(-1).sequence, 3999);
});

test("a slow uplink pauses bulk data", (context) => {
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  const { relay, socket, messages } = connection();
  socket.bufferedAmount = 4 * 1024 * 1024;
  relay.send({ type: "snapshot.chunk", data: "AAAA" }, "P", { bulk: true });
  context.mock.timers.tick(1000);
  assert.equal(messages().length, 0);
  socket.bufferedAmount = 0;
  context.mock.timers.tick(100);
  assert.equal(messages().length, 1);
});

test("a last message still leaves when the connection closes", () => {
  const { relay, messages } = connection();
  for (let n = 0; n < 4; n++)
    relay.send({ type: "snapshot.chunk", data: "A".repeat(131072) }, "P", {
      bulk: true,
    });
  relay.send({ type: "presence", from: "x", scene: "a".repeat(40000) }, "P");
  relay.send({ type: "remove", reason: "ended" }, "P");
  relay.close();
  assert.ok(messages().some((m) => m.type === "remove"));
});

function guest() {
  const sent = [];
  const session = new GuestSession({
    connection: { send: (message) => sent.push(message), close() {} },
    peerID: "me",
    name: "Me",
  });
  session.control({ kind: "ready", peerID: "host" });
  const deliver = (message) => session.message("host", { v: 1, ...message });
  return { session, deliver, sent };
}

const roster = (extra = {}) => ({
  type: "roster",
  version: 1,
  participants: [
    { id: "host", name: "Host", color: "#8b80f9", host: true },
    { id: "me", name: "Me", color: "#4fc3a1", host: false },
  ],
  ...extra,
});

test("a guest copes with frames delivered out of order", async () => {
  const { session, deliver } = guest();
  const shared = sharedSnapshot(template(3));
  const added = { path: "Sources/Late.ada", data: encode("// late") };
  const camera = { position: [1, 2, 3], rotation: [0, 0, 0, 1] };

  // Presence before its roster entry, files before admission, an update
  // before the snapshot it updates.
  deliver({
    type: "presence",
    from: "host",
    scene: "Assets/A.ascn",
    camera,
    selected: null,
    playing: false,
    sequence: 1,
  });
  deliver({
    type: "files.changed",
    revision: 2,
    title: "Second",
    files: await describeFiles([added]),
    removed: [],
  });
  for (const chunk of fileChunks(added, 2)) deliver(chunk);
  deliver({
    type: "snapshot.begin",
    revision: 1,
    title: "First",
    files: await describeFiles(shared.files),
    removed: [],
  });
  for (const file of shared.files)
    for (const chunk of fileChunks(file, 1)) deliver(chunk);
  deliver({ type: "admit", id: "me" });
  deliver(roster());
  for (let step = 0; step < 300 && session.snapshot?.title !== "Second"; step++)
    await wait(10);

  assert.equal(session.state, "live");
  assert.equal(session.snapshot.title, "Second");
  assert.deepEqual(session.participants.get("host").presence.camera, camera);

  deliver(roster({ version: 0, participants: [] }));
  assert.ok(session.participants.has("host"), "an older roster is ignored");
});

test("a host cannot inject styles through the guest's own roster entry", () => {
  const { session, deliver } = guest();
  deliver(
    roster({
      participants: [{ id: "me", name: "Me", color: { toString: 1 } }],
    }),
  );
  assert.equal(session.own, null);
});

test("a declined or removed guest cannot ask again", async () => {
  const host = new HostSession({
    connection: { send() {}, close() {} },
    peerID: "host",
    name: "Host",
  });
  await host.publish(sharedSnapshot(template(3)));
  host.message("a", { type: "hello", name: "A" });
  host.decline("a");
  host.message("a", { type: "hello", name: "A" });
  assert.deepEqual(host.pending, []);
  host.message("b", { type: "hello", name: "B" });
  host.admit("b");
  host.remove("b");
  host.message("b", { type: "hello", name: "B" });
  assert.deepEqual(host.pending, []);
});

test("saves made while a transfer is queued are merged", async () => {
  const sent = [];
  let backlog = 1;
  const host = new HostSession({
    connection: {
      send: (message) => sent.push(message),
      close() {},
      backlog: () => backlog,
    },
    peerID: "host",
    name: "Host",
  });
  const snapshot = sharedSnapshot(template(3));
  backlog = 0;
  await host.publish(snapshot);
  host.message("a", { type: "hello", name: "A" });
  host.admit("a");
  sent.length = 0;
  backlog = 1;
  const version = (text) => ({
    ...snapshot,
    files: [...snapshot.files, { path: "Sources/New.ada", data: encode(text) }],
  });
  const saves = [
    host.publish(version("1")),
    host.publish(version("2")),
    host.publish(version("3")),
  ];
  await wait(150);
  assert.equal(sent.length, 0);
  backlog = 0;
  await Promise.all(saves);
  const chunks = sent.filter((m) => m.type === "snapshot.chunk");
  assert.deepEqual(
    chunks.map((c) => decode(c.data)),
    ["3"],
  );
});

test("chat attachments and editor state of any case are not shared", () => {
  const snapshot = template(3);
  snapshot.files.push(
    { path: "Docs/Attachments/note.txt", data: encode("SECRET") },
    {
      path: "Assets/Scenes/Other.ASCN",
      data: encode('{"format":"ada.scene","editor":{"selected":"SECRET"}}'),
    },
  );
  const shared = sharedSnapshot(snapshot);
  for (const file of shared.files)
    assert.doesNotMatch(decode(file.data), /SECRET/);
});

test("presence accepts only project paths as scenes", () => {
  const presence = {
    scene: "\u0001".repeat(500),
    camera: { position: [0, 0, 0], rotation: [0, 0, 0, 1] },
    selected: null,
    playing: false,
    sequence: 1,
  };
  assert.equal(validPresence(presence), null);
});

test("queued project data is encoded only when it is sent", (context) => {
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  const { relay, messages } = connection();
  for (let n = 0; n < 50; n++)
    relay.send(
      { type: "snapshot.chunk", index: n, data: "A".repeat(131072) },
      "P",
      { bulk: true },
    );
  assert.ok(relay.queue.filter((entry) => entry.frame).length <= 1);
  assert.ok(messages().length <= 1, "one burst at most before the page yields");
});

test("file chunks travel as raw bytes and nothing else does", () => {
  const data = Buffer.alloc(96 * 1024, 200).toString("base64");
  const chunk = {
    type: "snapshot.chunk",
    revision: 1,
    path: "Assets/a.bin",
    index: 0,
    data,
  };
  const frame = encodeMessage(chunk);
  assert.ok(frame.length < 97 * 1024, `${frame.length} bytes`);
  assert.deepEqual(decodeMessage(frame), { v: 1, ...chunk });
  const json = (value) => new TextEncoder().encode(JSON.stringify(value));
  assert.equal(decodeMessage(json({ v: 1, ...chunk, data: "AAAA" })), null);
  assert.equal(decodeMessage(new Uint8Array([1, 255, 255, 255, 255, 0])), null);
  assert.equal(decodeMessage(new Uint8Array([1, 0])), null);
});

test("a presence flood does not stop a project transfer", (context) => {
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  const { relay, messages } = connection();
  for (let n = 0; n < 20; n++)
    relay.send(
      { type: "snapshot.chunk", index: n, data: "A".repeat(131072) },
      "new",
      { bulk: true },
    );
  const scene = "Assets/" + "a".repeat(500);
  for (let step = 0; step < 200; step++) {
    for (let sequence = 0; sequence < 40; sequence++)
      for (const to of ["P1", "P2"])
        relay.send({ type: "presence", from: "flooder", scene, sequence }, to);
    context.mock.timers.tick(50);
  }
  const sent = messages();
  assert.equal(sent.filter((m) => m.type === "snapshot.chunk").length, 20);
});

test("a rename of very many long paths is refused, not sent", async () => {
  const host = new HostSession({
    connection: { send() {}, close() {} },
    peerID: "host",
    name: "Host",
  });
  const files = (folder) =>
    Array.from({ length: 500 }, (_, n) => ({
      path: `Assets/${folder}/${"x".repeat(150)}${n}.bin`,
      data: "",
    }));
  await host.publish({ title: "T", files: files("a") });
  await assert.rejects(host.publish({ title: "T", files: files("b") }));
});

test("a guest removed during a transfer is still told", async (context) => {
  const { relay, messages } = connection();
  const host = new HostSession({
    connection: relay,
    peerID: "host",
    name: "Host",
  });
  const big = { path: "Assets/big.bin", data: "A".repeat(400000) };
  await host.publish({ title: "T", files: [big] });
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  host.message("guest", { type: "hello", name: "Guest" });
  host.admit("guest");
  relay.tokens = 0; // The transfer has used the whole send budget.
  host.remove("guest");
  for (let step = 0; step < 100; step++) context.mock.timers.tick(50);
  assert.ok(messages().some((m) => m.type === "remove"));
  relay.close();
});
