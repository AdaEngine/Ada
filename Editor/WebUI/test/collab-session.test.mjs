import test from "node:test";
import assert from "node:assert/strict";
import { GuestSession, HostSession } from "../src/collab/session.js";
import { RelayConnection } from "../src/collab/relay.js";
import { decodeMessage, sharedSnapshot } from "../src/collab/protocol.js";
import { template } from "../src/documents.js";
import { encode } from "../src/platform.js";

/** Same routing rules as the Cloud relay: guests reach only the host. */
class FakeRelay {
  constructor() {
    this.peers = new Map();
    this.host = null;
    this.log = [];
  }
  connection(id, role) {
    return {
      send: (message, to) => {
        const target = role === "host" ? this.peers.get(to) : this.host;
        this.log.push({ from: id, to: role === "host" ? to : "host", message });
        const copy = structuredClone(message);
        queueMicrotask(() => target?.message(id, copy));
      },
      close: () => {
        if (role === "host") {
          this.host = null;
          for (const peer of this.peers.values())
            queueMicrotask(() =>
              peer.control({ kind: "disconnected", peerID: id }),
            );
        } else {
          this.peers.delete(id);
          queueMicrotask(() =>
            this.host?.control({ kind: "disconnected", peerID: id }),
          );
        }
      },
    };
  }
  open(name = "Host", snapshot = sharedSnapshot(template(3))) {
    this.host = new HostSession({
      connection: this.connection("host", "host"),
      peerID: "host",
      name,
      presenceInterval: 1,
    });
    return this.host.publish(snapshot).then(() => this.host);
  }
  join(id, name = id) {
    const guest = new GuestSession({
      connection: this.connection(id, "peer"),
      peerID: id,
      name,
      presenceInterval: 1,
    });
    this.peers.set(id, guest);
    queueMicrotask(() => {
      guest.control({ kind: "ready", peerID: "host" });
      this.host.control({ kind: "connected", peerID: id });
    });
    return guest;
  }
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 30));
/** Hashing takes longer when the whole suite runs in parallel. */
async function until(condition) {
  for (let step = 0; step < 500 && !condition(); step++)
    await new Promise((resolve) => setTimeout(resolve, 10));
  await settle();
}
const presence = (x, extra = {}) => ({
  scene: "Assets/Scenes/Main.ascn",
  camera: { position: [x, 0, 0], rotation: [0, 0, 0, 1] },
  selected: null,
  playing: false,
  ...extra,
});

test("a guest receives nothing until the host admits them", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  host.setPresence(presence(1));
  const guest = relay.join("anna", "Аня");
  await settle();
  assert.equal(guest.state, "waiting");
  assert.deepEqual(host.pending, [{ id: "anna", name: "Аня" }]);
  assert.equal(relay.log.filter((e) => e.from === "host").length, 0);

  host.admit("anna");
  await until(() => guest.state === "live");

  assert.equal(guest.state, "live");
  assert.deepEqual(guest.snapshot.files, host.shared.files);
  assert.equal(guest.participants.get("host").presence.camera.position[0], 1);
});

test("a declined guest gets no project data", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  const guest = relay.join("anna");
  await settle();
  host.decline("anna");
  await settle();
  assert.equal(guest.state, "declined");
  assert.equal(guest.snapshot, null);
  assert.deepEqual(
    relay.log.filter((e) => e.from === "host").map((e) => e.message.type),
    ["decline"],
  );
});

test("an unadmitted guest cannot publish presence or appear in the roster", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  const member = relay.join("member");
  await settle();
  host.admit("member");
  await settle();
  const stranger = relay.join("stranger");
  await settle();
  stranger.connection.send({ type: "presence", ...presence(9), sequence: 1 });
  await settle();

  assert.equal(host.participants.has("stranger"), false);
  assert.equal(member.participants.has("stranger"), false);
  assert.equal(
    relay.log.some((e) => e.from === "host" && e.to === "stranger"),
    false,
  );
});

test("cameras reach the host and other guests, and newcomers get the latest ones", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  const first = relay.join("first");
  await settle();
  host.admit("first");
  await until(() => first.state === "live");
  first.setPresence(presence(5, { selected: "cube" }));
  await settle();
  assert.equal(host.participants.get("first").presence.selected, "cube");

  const second = relay.join("second");
  await settle();
  host.admit("second");
  await until(() => second.participants.get("first")?.presence);
  assert.equal(second.participants.get("first").presence.camera.position[0], 5);

  first.setPresence(presence(6));
  await settle();
  assert.equal(second.participants.get("first").presence.camera.position[0], 6);
  assert.equal(second.participants.get("first").name, "first");
  assert.notEqual(
    second.participants.get("first").color,
    second.participants.get("host").color,
  );
});

test("unchanged presence is not sent again", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  relay.join("anna");
  await settle();
  host.admit("anna");
  await settle();
  const count = () =>
    relay.log.filter((e) => e.message.type === "presence").length;
  host.setPresence(presence(1));
  await settle();
  const sent = count();
  host.setPresence(presence(1));
  await settle();
  assert.equal(count(), sent);
});

test("host edits reach guests as changed files only", async () => {
  const relay = new FakeRelay();
  const snapshot = sharedSnapshot(template(3));
  const host = await relay.open("Host", snapshot);
  const guest = relay.join("anna");
  await settle();
  host.admit("anna");
  await until(() => guest.state === "live");
  relay.log.length = 0;
  const next = structuredClone(snapshot);
  next.files.push({ path: "Sources/New.ada", data: encode("// new") });
  next.files = next.files.filter((f) => f.path !== "Sources/Game.ada");

  await host.publish(next);
  await until(() =>
    guest.snapshot.files.some((f) => f.path === "Sources/New.ada"),
  );

  assert.deepEqual(
    guest.snapshot.files.map((f) => f.path).sort(),
    next.files.map((f) => f.path).sort(),
  );
  const chunks = relay.log.filter((e) => e.message.type === "snapshot.chunk");
  assert.deepEqual(
    chunks.map((e) => e.message.path),
    ["Sources/New.ada"],
  );

  relay.log.length = 0;
  await host.publish(next);
  await settle();
  assert.equal(relay.log.length, 0);
});

test("removal and ending are reported to guests", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  const removed = relay.join("removed");
  const stays = relay.join("stays");
  await settle();
  host.admit("removed");
  host.admit("stays");
  await settle();

  host.remove("removed");
  await settle();
  assert.equal(removed.state, "removed");
  assert.equal(removed.snapshot, null);
  assert.equal(stays.participants.has("removed"), false);

  host.end();
  await settle();
  assert.equal(stays.state, "ended");
  assert.equal(stays.snapshot, null);
});

test("a leaving guest disappears for everyone", async () => {
  const relay = new FakeRelay();
  const host = await relay.open();
  const leaving = relay.join("leaving");
  const stays = relay.join("stays");
  await settle();
  host.admit("leaving");
  host.admit("stays");
  await settle();
  leaving.leave();
  await settle();
  assert.equal(host.participants.has("leaving"), false);
  assert.equal(stays.participants.has("leaving"), false);
});

test("a guest ignores frames that do not come from the host", async () => {
  const relay = new FakeRelay();
  await relay.open();
  const guest = relay.join("anna");
  await settle();
  guest.message("intruder", { v: 1, type: "admit", id: "anna" });
  await settle();
  assert.equal(guest.state, "waiting");
});

class FakeSocket {
  static instances = [];
  sent = [];
  constructor(url) {
    this.url = url;
    FakeSocket.instances.push(this);
  }
  send(data) {
    this.sent.push({ at: Date.now(), data });
  }
  close() {
    this.onclose?.({});
  }
}

test("the relay envelope authenticates first and then routes", () => {
  const received = [];
  const controls = [];
  const connection = new RelayConnection({
    url: "wss://relay.example/v1/multiplayer/connect",
    ticket: "t",
    sessionID: "S",
    peerID: "P",
    role: "peer",
    WebSocket: FakeSocket,
  });
  connection.onMessage = (source, message) => received.push([source, message]);
  connection.onControl = (control) => controls.push(control);
  const socket = FakeSocket.instances.at(-1);
  socket.onopen();
  assert.deepEqual(JSON.parse(socket.sent[0].data), {
    kind: "hello",
    ticket: "t",
    sessionID: "S",
    peerID: "P",
    role: "peer",
  });
  socket.onmessage({ data: '{"kind":"ready","peerID":"H"}' });
  connection.send({ type: "hello", name: "x" });
  const packet = JSON.parse(new TextDecoder().decode(socket.sent[1].data));
  assert.equal(packet.target, "host");
  const payload = Buffer.from(packet.payload, "base64").toString();
  assert.deepEqual(JSON.parse(payload), { v: 1, type: "hello", name: "x" });
  const incoming = {
    source: "H",
    target: "peer",
    payload: Buffer.from('{"v":1,"type":"admit"}').toString("base64"),
  };
  socket.onmessage({
    data: new TextEncoder().encode(JSON.stringify(incoming)).buffer,
  });
  assert.deepEqual(received, [["H", { v: 1, type: "admit" }]]);
  assert.equal(controls[0].kind, "ready");
  connection.close();
});

test("bulk frames are paced below the relay bandwidth limit", async (context) => {
  context.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  const connection = new RelayConnection({
    url: "wss://relay.example",
    ticket: "t",
    sessionID: "S",
    peerID: "H",
    role: "host",
    WebSocket: FakeSocket,
  });
  const socket = FakeSocket.instances.at(-1);
  socket.onopen();
  const data = "A".repeat(131072);
  for (let index = 0; index < 40; index++)
    connection.send({ type: "snapshot.chunk", index, data }, "P", {
      bulk: true,
    });
  connection.send({ type: "presence" }, "P");
  const types = () =>
    socket.sent
      .slice(1)
      .map(
        (entry) =>
          decodeMessage(
            new Uint8Array(
              Buffer.from(
                JSON.parse(new TextDecoder().decode(entry.data)).payload,
                "base64",
              ),
            ),
          ).type,
      );
  assert.equal(
    types().at(-1),
    "presence",
    "presence does not wait for bulk data",
  );
  for (let step = 0; step < 400; step++) context.mock.timers.tick(50);
  const frames = socket.sent.slice(1);
  assert.equal(frames.length, 41);
  for (const frame of frames) {
    const window = frames
      .filter((f) => f.at >= frame.at && f.at < frame.at + 1000)
      .reduce((sum, f) => sum + f.data.byteLength, 0);
    assert.ok(window <= 1024 * 1024, `window of ${window} bytes`);
  }
  connection.close();
});
