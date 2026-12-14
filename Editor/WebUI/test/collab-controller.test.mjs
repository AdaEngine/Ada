import test from "node:test";
import assert from "node:assert/strict";
import { Studio } from "../src/studio.js";
import { Collaboration } from "../src/collab/controller.js";
import { Document, template, scenePath } from "../src/documents.js";
import { encode } from "../src/platform.js";
import { sharedSnapshot } from "../src/collab/protocol.js";
import { RepositoryWorkspace } from "../src/repository-workspace.js";

const room = (role) => ({
  sessionID: "S",
  peerID: role,
  joinCode: "K7QM4ZPX",
  connectionTicket: "t",
  relayURL: "wss://relay.example/v1/multiplayer/connect",
  expiresAt: Date.now() / 1000 + 7200,
});

function setup(role) {
  const studio = Object.create(Studio.prototype);
  const messages = [];
  const requests = [];
  Object.assign(studio, {
    account: { id: "a", name: "Владислав" },
    repository: { current: null, busy: false },
    config: { enabled: true },
    document: null,
    workspace: null,
    selected: null,
    playing: false,
    view: "editor",
    projectBrowser: false,
    allowedTools: new Set(),
    listeners: new Set(),
    version: 0,
    preview: {
      ready: true,
      stop() {},
      async message(type, payload) {
        messages.push({ type, payload });
      },
    },
    cancelAnnotation() {},
  });
  const sent = [];
  let connection;
  const collab = new Collaboration(studio, {
    request: async (path, body) => {
      requests.push({ path, body });
      return room(role);
    },
    connect: () =>
      (connection = {
        send: (message, to) => sent.push({ message, to }),
        close() {},
        discard() {},
      }),
  });
  studio.collab = collab;
  return {
    studio,
    collab,
    messages,
    requests,
    sent,
    connection: () => connection,
  };
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 30));
/** Hashing takes longer when the whole suite runs in parallel. */
async function until(condition) {
  for (let step = 0; step < 500 && !condition(); step++)
    await new Promise((resolve) => setTimeout(resolve, 10));
  await settle();
}

function openProject(studio) {
  studio.workspace = { id: "w1", revision: 1 };
  studio.document = new Document(template(3));
}

async function joinGuest(context) {
  const { collab, connection } = context;
  await collab.join("k7qm-4zpx", "Миша");
  connection().onControl({ kind: "ready", peerID: "host" });
  const { describeFiles, fileChunks } = await import(
    "../src/collab/protocol.js"
  );
  const shared = sharedSnapshot(template(3));
  const deliver = (message) => connection().onMessage("host", message);
  deliver({ type: "admit", id: "peer" });
  deliver({
    type: "roster",
    version: 1,
    participants: [
      { id: "host", name: "Владислав", color: "#8b80f9", host: true },
      { id: "peer", name: "Миша", color: "#4fc3a1", host: false },
    ],
  });
  deliver({
    type: "snapshot.begin",
    revision: 1,
    title: shared.title,
    files: await describeFiles(shared.files),
    removed: [],
  });
  for (const file of shared.files)
    for (const chunk of fileChunks(file, 1)) deliver(chunk);
  await until(() => context.studio.document);
  return { shared, deliver };
}

test("create and join declare an editor session", async () => {
  const host = setup("host");
  openProject(host.studio);
  await host.collab.host();
  assert.deepEqual(host.requests, [
    { path: "/v1/multiplayer/sessions", body: { purpose: "editor" } },
  ]);
  assert.equal(host.collab.code, "K7QM4ZPX");

  const guest = setup("peer");
  await guest.collab.join(" k7qm 4zpx ", "Миша");
  assert.deepEqual(guest.requests, [
    {
      path: "/v1/multiplayer/join",
      body: { purpose: "editor", joinCode: "K7QM4ZPX" },
    },
  ]);
});

test("joining needs an account and a complete code", async () => {
  const guest = setup("peer");
  await assert.rejects(guest.collab.join("K7QM", "x"));
  guest.studio.account = null;
  await assert.rejects(guest.collab.join("K7QM4ZPX", "x"));
  assert.equal(guest.requests.length, 0);
});

test("a guest's project is read only and never saved", async (context) => {
  const guest = setup("peer");
  const saves = context.mock.method(globalThis, "fetch", async () => {
    throw new Error("a guest must not call the Cloud for the project");
  });
  await joinGuest(guest);
  const { studio } = guest;
  assert.equal(studio.document.readOnly, true);
  const before = studio.document.snapshot;
  assert.throws(() => studio.addEntity());
  assert.throws(() => studio.writeCode("x"));
  assert.throws(() => studio.export());
  studio.undo();
  studio.updateChat(() => {});
  await studio.save(true);
  studio.changed();
  assert.equal(studio.document.snapshot, before);
  assert.equal(saves.mock.callCount(), 0);
});

test("host updates reach the open guest document", async () => {
  const guest = setup("peer");
  const { deliver } = await joinGuest(guest);
  const generation = guest.studio.document.contentGeneration;
  const { describeFiles, fileChunks } = await import(
    "../src/collab/protocol.js"
  );
  const added = { path: "Sources/New.ada", data: encode("// new") };
  deliver({
    type: "files.changed",
    revision: 2,
    title: "Renamed",
    files: await describeFiles([added]),
    removed: [],
  });
  for (const chunk of fileChunks(added, 2)) deliver(chunk);
  await until(() => guest.studio.document.snapshot.title === "Renamed");
  assert.equal(guest.studio.document.snapshot.title, "Renamed");
  assert.ok(
    guest.studio.document.snapshot.files.some((f) => f.path === added.path),
  );
  assert.ok(guest.studio.document.contentGeneration > generation);
});

test("the copy is discarded when the host ends the session", async () => {
  const guest = setup("peer");
  const { deliver } = await joinGuest(guest);
  deliver({ type: "remove", reason: "ended" });
  await settle();
  assert.equal(guest.studio.document, null);
  assert.equal(guest.studio.workspace, null);
  assert.equal(guest.collab.role, null);
  assert.equal(guest.collab.notice, "ended");
});

test("opening another project ends a hosted session", async () => {
  const host = setup("host");
  openProject(host.studio);
  await host.collab.host();
  host.studio.workspace = { id: "w2", revision: 1 };
  host.studio.document = new Document(template(2));
  host.studio.emit();
  assert.equal(host.collab.role, null);
});

test("remote cameras of the same scene go to the viewport and can be followed", async () => {
  const guest = setup("peer");
  const { deliver } = await joinGuest(guest);
  const camera = { position: [1, 2, 3], rotation: [0, 0, 0, 1] };
  const presence = {
    type: "presence",
    from: "host",
    scene: scenePath(guest.studio.snapshot),
    camera,
    selected: null,
    playing: false,
    sequence: 1,
  };
  deliver(presence);
  await settle();
  const peers = () =>
    guest.messages.filter((m) => m.payload.action === "peers").at(-1).payload
      .peers;
  assert.deepEqual(peers(), [
    {
      id: "host",
      label: "Владислав",
      color: "#8b80f9",
      ...camera,
      selected: null,
      playing: false,
    },
  ]);

  guest.collab.follow("host");
  await settle();
  assert.deepEqual(
    guest.messages.filter((m) => m.payload.action === "follow").at(-1).payload
      .camera,
    camera,
  );
  guest.studio.editorEvent("follow-stop", {});
  assert.equal(guest.collab.following, null);

  deliver({ ...presence, scene: "Assets/Scenes/Other.ascn", sequence: 2 });
  await settle();
  assert.deepEqual(peers(), []);
});

test("the own camera is shared when the player reports it", async () => {
  const guest = setup("peer");
  await joinGuest(guest);
  guest.studio.selected = guest.studio.scene.entities[0].id;
  guest.studio.editorEvent("camera", {
    position: [4, 5, 6],
    rotation: [0, 0, 0, 1],
  });
  await settle();
  const own = guest.sent
    .filter((s) => s.message.type === "presence")
    .at(-1).message;
  assert.deepEqual(own.camera.position, [4, 5, 6]);
  assert.equal(own.selected, guest.studio.selected);
});

test("a host who stands still is visible to newcomers", async () => {
  const host = setup("host");
  openProject(host.studio);
  // The viewport reported its camera before the session was shared.
  host.studio.editorEvent("camera", {
    position: [7, 1, 1],
    rotation: [0, 0, 0, 1],
  });
  await host.collab.host();
  host.connection().onMessage("anna", { type: "hello", name: "Anna" });
  host.collab.admit("anna");
  await until(() => host.sent.some((s) => s.message.type === "presence"));
  const pose = host.sent.find((s) => s.message.type === "presence").message;
  assert.deepEqual(pose.camera.position, [7, 1, 1]);
});

test("a cancelled join never replaces the open project", async () => {
  const guest = setup("peer");
  const joining = guest.collab.join("K7QM4ZPX", "Миша");
  guest.collab.cancelJoin();
  await joining;
  assert.equal(guest.collab.role, null);
  assert.equal(guest.connection(), undefined);
});

test("an expired or unreachable session says so", async () => {
  const guest = setup("peer");
  await guest.collab.join("K7QM4ZPX", "Миша");
  guest.connection().onClose();
  assert.equal(guest.collab.notice, "unreachable");
  await guest.collab.join("K7QM4ZPX", "Миша");
  guest.connection().onControl({ kind: "ended", message: "Session expired" });
  assert.equal(guest.collab.notice, "expired");
});

test("a repository project is shared, and its draft saves reach guests", async () => {
  const host = setup("host");
  openProject(host.studio);
  await host.collab.host();
  host.connection().onMessage("anna", { type: "hello", name: "Anna" });
  host.collab.admit("anna");
  const repository = new RepositoryWorkspace(host.studio, {
    drafts: { save: async () => null },
    provider: {},
    auth: {},
  });
  const snapshot = host.studio.document.snapshot;
  repository.current = {
    key: "r",
    baseline: snapshot,
    base: "abc",
    handle: null,
    queue: Promise.resolve(),
  };
  host.studio.repository = repository;
  host.sent.length = 0;
  host.studio.savedGeneration = 0;
  host.studio.document.write("Sources/New.ada", "// new");
  await repository.save();
  await until(() => host.sent.some((s) => s.message.type === "files.changed"));
  assert.ok(host.sent.some((s) => s.message.type === "files.changed"));
});

test("sharing needs an account even for a project opened signed out", async () => {
  const host = setup("host");
  openProject(host.studio);
  host.studio.account = null;
  await assert.rejects(host.collab.host(), /Sign in to share a session/);
  assert.equal(host.requests.length, 0);
});

test("accepted shared text reaches the host workspace without enabling guest saves", async (t) => {
  const host = setup("host");
  const guest = setup("peer");
  openProject(host.studio);
  let hostChanges = 0;
  host.studio.changed = () => {
    hostChanges++;
    host.studio.emit();
  };
  await host.collab.host();
  t.after(() => host.collab.stop());
  await guest.collab.join("k7qm-4zpx", "Миша");

  const hostWire = host.connection();
  const guestWire = guest.connection();
  hostWire.send = (message) =>
    queueMicrotask(() => guestWire.onMessage("host", structuredClone(message)));
  guestWire.send = (message) =>
    queueMicrotask(() => hostWire.onMessage("peer", structuredClone(message)));
  guestWire.onControl({ kind: "ready", peerID: "host" });
  await until(() => host.collab.waiting === 1);
  host.collab.admit("peer");
  await until(() => guest.studio.document);
  assert.equal(
    guest.collab.canEditSharedText,
    true,
    "negotiated source editing is available to an admitted guest",
  );

  const path = "Sources/Game.ada";
  guest.studio.activeFile = path;
  guest.collab.openSharedText(path);
  await until(() => guest.collab.sharedText(path)?.ready);
  const previous = guest.collab.sharedText(path).text;
  guest.studio.writeCode("// Team edit\n" + previous, path, [
    { from: 0, to: 0, insert: "// Team edit\n" },
  ]);
  await until(() => hostChanges > 0);
  const { decode } = await import("../src/platform.js");
  const written = host.studio.snapshot.files.find(
    (entry) => entry.path === path,
  );
  assert.equal(decode(written.data), "// Team edit\n" + previous);
  assert.equal(
    guest.studio.document.readOnly,
    true,
    "the guest does not save a separate project",
  );
});

test("built-in agent patches arbitrate through the shared file lease", async (t) => {
  const host = setup("host");
  const guest = setup("peer");
  openProject(host.studio);
  host.studio.changed = () => host.studio.emit();
  const path = "Sources/Game.ada";
  host.studio.document.write(path, "value = 1\n");
  await host.collab.host();
  t.after(() => host.collab.stop());
  await guest.collab.join("k7qm-4zpx", "Миша");

  const hostWire = host.connection();
  const guestWire = guest.connection();
  hostWire.send = (message) =>
    queueMicrotask(() => guestWire.onMessage("host", structuredClone(message)));
  guestWire.send = (message) =>
    queueMicrotask(() => hostWire.onMessage("peer", structuredClone(message)));
  guestWire.onControl({ kind: "ready", peerID: "host" });
  await until(() => host.collab.waiting === 1);
  host.collab.admit("peer");
  await until(() => guest.studio.document);
  const waiting = [];
  const first = host.studio.runTool("editor_file_patch", {
    path,
    oldText: "value = 1",
    newText: "value = 2",
  });
  const second = guest.studio.runTool(
    "editor_file_patch",
    { path, oldText: "value = 2", newText: "value = 3" },
    { onWaiting: (value) => waiting.push(value) },
  );
  const results = await Promise.allSettled([first, second]);
  assert.deepEqual(
    results.map(({ status }) => status),
    ["fulfilled", "fulfilled"],
    "both sanctioned agent writes must run in lease order",
  );
  assert.deepEqual(waiting, [true, false]);
  const { decode } = await import("../src/platform.js");
  assert.equal(
    decode(
      host.studio.snapshot.files.find((entry) => entry.path === path).data,
    ),
    "value = 3\n",
  );
  assert.equal(host.collab.session.editingLocks.leases.length, 0);
});
