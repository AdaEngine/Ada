import assert from "node:assert/strict";
import test from "node:test";

import { Collaboration } from "../src/collab/controller.js";
import { sharedSnapshot } from "../src/collab/protocol.js";
import { Document, scenePath, template } from "../src/documents.js";
import { encode } from "../src/platform.js";
import { stringifySceneValue } from "../src/scene-codec.js";
import { Studio } from "../src/studio.js";

async function until(predicate) {
  for (let attempt = 0; attempt < 160; attempt++) {
    if (predicate()) return;
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  assert.ok(predicate(), "the session reached the expected state");
}

async function room(t) {
  const members = new Map(),
    frames = [];
  let changes = 0;
  let host;
  function make(peerID) {
    const s = Object.create(Studio.prototype);
    Object.assign(s, {
      account: { id: peerID, name: peerID },
      repository: { current: null, busy: false },
      config: { enabled: true },
      document: null,
      workspace: null,
      view: "editor",
      selected: null,
      allowedTools: new Set(),
      listeners: new Set(),
      version: 0,
      preview: { ready: false, stop() {} },
      cancelAnnotation() {},
      changed() {
        changes++;
        this.emit();
      },
    });
    let wire;
    s.collab = new Collaboration(s, {
      request: async () => ({
        sessionID: "scene",
        peerID,
        joinCode: "K7QM4ZPX",
        connectionTicket: "t",
        relayURL: "wss://relay.example/v1/multiplayer/connect",
        expiresAt: Date.now() / 1000 + 7200,
      }),
      connect: () =>
        (wire = {
          send(message, to) {
            const target =
              peerID === "host" ? members.get(to)?.wire : host.wire;
            frames.push({ from: peerID, to, message });
            queueMicrotask(() =>
              target?.onMessage(peerID, structuredClone(message)),
            );
          },
          close() {},
        }),
    });
    const client = {
      studio: s,
      get wire() {
        return wire;
      },
    };
    members.set(peerID, client);
    return client;
  }
  host = make("host");
  const s = host.studio;
  s.document = new Document(template(3));
  s.workspace = { id: "host-workspace", revision: 1 };
  await s.collab.host();
  t.after(() => s.collab.stop());

  async function join(peerID, { scenes = true } = {}) {
    const guest = make(peerID);
    await guest.studio.collab.join("k7qm-4zpx", peerID);
    if (!scenes) {
      const current = guest.wire.send;
      guest.wire.send = (message) => {
        if (message.type === "hello") {
          const { scenes, ...legacy } = message;
          current(legacy);
        } else current(message);
      };
    }
    guest.wire.onControl({ kind: "ready", peerID: "host" });
    await until(() => s.collab.session.waiting.has(peerID));
    s.collab.admit(peerID);
    await until(() => !!guest.studio.document);
    return guest.studio;
  }
  return { host: s, join, frames, changes: () => changes };
}

const object = (s) => s.scene.entities.find(({ name }) => name === "Player");
const selected = (s) => s.scene.entities.find(({ id }) => id === s.selected);
const component = "AdaTransform.Transform";

function rename(s, name) {
  return s.editScene((value) => {
    value.entities.find(({ id }) => id === s.selected).name = name;
  });
}

async function prepare(...editors) {
  for (const s of editors) {
    s.selected = object(s).id;
    const path = scenePath(s.snapshot);
    s.collab.openSharedScene?.(path);
    if (s.collab.sharedScene)
      await until(() => s.collab.sharedScene(path)?.ready);
  }
}

test("recreating a published scene opens a fresh buffer in both editors", async (t) => {
  const { host, join } = await room(t);
  const path = "Assets/Scenes/Other.ascn";
  const publish = async (name) => {
    host.snapshot.files = host.snapshot.files.filter(
      (entry) => entry.path !== path,
    );
    if (name) {
      const value = structuredClone(host.scene);
      value.entities.find((entity) => entity.name === "Player").name = name;
      host.snapshot.files.push({
        path,
        data: encode(stringifySceneValue(value)),
      });
    }
    await host.collab.session.publish(sharedSnapshot(host.snapshot));
  };
  await publish("Original");
  const guest = await join("anna");
  const open = async () => {
    host.collab.openSharedScene(path);
    guest.collab.openSharedScene(path);
    await until(
      () =>
        host.collab.sharedScene(path)?.ready &&
        guest.collab.sharedScene(path)?.ready,
    );
  };
  await open();
  assert.ok(
    guest.collab
      .sharedScene(path)
      .accepted.entities.some(({ name }) => name === "Original"),
  );
  await publish(null);
  await until(() => !guest.snapshot.files.some((entry) => entry.path === path));
  assert.equal(guest.collab.sharedScene(path), null);
  await publish("Replacement");
  await until(() => guest.snapshot.files.some((entry) => entry.path === path));
  await open();
  for (const editor of [host, guest])
    assert.ok(
      editor.collab
        .sharedScene(path)
        .accepted.entities.some(({ name }) => name === "Replacement"),
    );
});

test("ordinary Studio scene edits from two guests merge and make the host workspace dirty", async (t) => {
  const { host, join, changes } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  await prepare(host, a, b);
  const player = a.selected;

  rename(a, "Explorer");
  b.setField(component, "position", [5, 2, 1]);
  await until(
    () =>
      selected(host).name === "Explorer" &&
      selected(host).components[component].position[0] === 5,
  );
  await until(
    () =>
      selected(b).name === "Explorer" &&
      selected(a).components[component].position[0] === 5,
  );
  assert.equal(a.selected, player);
  assert.equal(b.selected, player);
  assert.equal(a.document.readOnly, true);
  assert.equal(b.document.readOnly, true);
  assert.ok(changes() >= 2);
});

test("disjoint vector axes merge but a stale overlapping property waits for a decision", async (t) => {
  const { host, join } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  await prepare(host, a, b);
  const initial = selected(host).components[component].position;
  a.setField(component, "position", [10, initial[1], initial[2]]);
  b.setField(component, "position", [initial[0], 11, initial[2]]);
  await until(
    () =>
      selected(host).components[component].position[0] === 10 &&
      selected(host).components[component].position[1] === 11,
  );
  await until(
    () =>
      selected(a).components[component].position[1] === 11 &&
      selected(b).components[component].position[0] === 10,
  );

  rename(a, "First");
  rename(b, "Second");
  const path = scenePath(b.snapshot);
  await until(() => !!b.collab.sharedScene?.(path)?.conflict);
  assert.equal(selected(host).name, "First");
  assert.equal(
    b.collab.sharedScene(path).conflict.fields[0].proposed,
    '"Second"',
  );
  assert.equal(
    b.collab.resolveScene(path, b.collab.sharedScene(path).revision, true),
    true,
  );
  await until(() => selected(host).name === "Second");
});

test("compound scene conflict exposes every field before applying the proposed change", async (t) => {
  const { host, join } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  await prepare(host, a, b);
  const path = scenePath(b.snapshot);
  a.setField(component, "position", [4, 2, 1]);
  b.editScene((value) => {
    const entity = value.entities.find(({ id }) => id === b.selected);
    entity.name = "Explorer";
    entity.components[component].position[0] = 6;
  });
  await until(() => !!b.collab.sharedScene(path)?.conflict);
  const review = b.collab.sharedScene(path);
  assert.deepEqual(
    review.conflict.fields.map(({ field, axis, current, proposed }) => ({
      field,
      axis,
      current,
      proposed,
    })),
    [
      {
        field: "name",
        axis: null,
        current: '"Player"',
        proposed: '"Explorer"',
      },
      { field: "position", axis: "X", current: "4", proposed: "6" },
    ],
  );
  assert.equal(b.collab.resolveScene(path, review.revision, true), true);
  await until(
    () =>
      selected(host).name === "Explorer" &&
      selected(host).components[component].position[0] === 6,
  );
});

test("one editor's undo preserves a teammate's disjoint accepted field", async (t) => {
  const { host, join } = await room(t);
  const a = await join("anna");
  const b = await join("brian");
  await prepare(host, a, b);
  rename(a, "Explorer");
  await until(() => selected(host).name === "Explorer");
  b.setField(component, "position", [7, 2, 1]);
  await until(() => selected(host).components[component].position[0] === 7);
  a.undo();
  await until(() => selected(host).name === "Player");
  assert.deepEqual(selected(host).components[component].position, [7, 2, 1]);
});

test("unsafe hierarchy and prototype changes cannot partially update a shared scene", async (t) => {
  const { host, join, frames, changes } = await room(t);
  const a = await join("anna");
  await prepare(host, a);
  const path = scenePath(a.snapshot);
  const before = changes();
  const id = a.selected;
  a.editScene((value) => {
    const entity = value.entities.find((e) => e.id === id);
    entity.name = "Invalid batch";
    entity.parent = id;
  });
  await until(() => !!a.collab.sharedScene(path)?.conflict);
  assert.equal(selected(host).name, "Player");
  assert.notEqual(selected(host).parent, id);
  assert.equal(changes(), before);
  assert.equal(a.collab.resolveScene(path, 0, true), false);
  assert.equal(a.collab.resolveScene(path, 0, false), true);

  const state = frames.find(
    ({ to, message }) => to === "anna" && message.type === "edit.scene.state",
  );
  const request = crypto.randomUUID();
  a.collab.session.connection.send({
    type: "edit.scene.submit",
    path,
    request,
    document: state.message.document,
    base: 0,
    changes: [
      {
        entity: id,
        route: ["components", component, "__proto__", "unsafe"],
        before: null,
        after: "true",
      },
      {
        entity: id,
        route: ["name"],
        before: '"Player"',
        after: '"Unsafe"',
      },
    ],
  });
  await until(() =>
    frames.some(
      ({ message }) =>
        message.type === "edit.scene.rejected" && message.request === request,
    ),
  );
  assert.equal(selected(host).name, "Player");
  assert.equal({}.unsafe, undefined);
});

test("a lease makes only the claimed shared scene read only", async (t) => {
  const { host, join } = await room(t);
  const a = await join("anna");
  await prepare(host, a);
  const path = scenePath(a.snapshot);
  const request = crypto.randomUUID();
  host.collab.session.editLease({
    type: "edit.acquire",
    request,
    paths: [path],
  });
  await until(() => !a.sceneEditable);
  assert.throws(
    () => rename(a, "Blocked"),
    /shared scene could not be edited/i,
  );
  assert.equal(selected(host).name, "Player");
  host.collab.session.editLease({ type: "edit.release", request });
  await until(() => a.sceneEditable);
  rename(a, "Available");
  await until(() => selected(host).name === "Available");
});

test("legacy viewers negotiate no scene frames and late editing guests receive live changes", async (t) => {
  const { host, join, frames } = await room(t);
  const legacy = await join("viewer", { scenes: false });
  await prepare(host);
  rename(host, "Unstored live change");
  await until(
    () => host.collab.sharedScene(scenePath(host.snapshot)).revision === 1,
  );
  const late = await join("anna");
  late.collab.openSharedScene(scenePath(late.snapshot));
  await until(() =>
    late.scene.entities.some(({ name }) => name === "Unstored live change"),
  );
  assert.equal(legacy.collab.canEditSharedScenes, false);
  assert.equal(
    legacy.scene.entities.some(({ name }) => name === "Unstored live change"),
    false,
  );
  assert.equal(
    frames.some(
      ({ to, message }) =>
        to === "viewer" && message.type.startsWith("edit.scene."),
    ),
    false,
  );
});

test("built-in scene agents acquire the same file lease and apply validated scene operations", async (t) => {
  const { host, join, frames } = await room(t);
  const a = await join("anna");
  await prepare(host, a);
  const path = scenePath(a.snapshot);
  const current = await a.runTool("editor_scene_get", { path });
  const result = await a.runTool("editor_scene_apply", {
    path,
    expectedRevision: current.revision,
    operations: [
      { op: "renameEntity", entityID: a.selected, name: "Agent changed this" },
    ],
  });
  assert.equal(result.accepted, true);
  assert.equal(result.saved, false);
  assert.notEqual(result.revision, current.revision);
  assert.equal(selected(host).name, "Agent changed this");
  assert.equal(selected(a).name, "Agent changed this");
  assert.ok(
    frames.some(
      ({ from, message }) =>
        from === "anna" &&
        message.type === "edit.scene.submit" &&
        message.lease,
    ),
  );
  await until(() => host.collab.session.editingLocks.leases.length === 0);
});
