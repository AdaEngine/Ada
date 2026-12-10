import test from "node:test";
import assert from "node:assert/strict";
import {
  CHUNK,
  SnapshotAssembler,
  decodeMessage,
  describeFiles,
  encodeMessage,
  fileChunks,
  normalizeCode,
  sharedSnapshot,
  validPresence,
} from "../src/collab/protocol.js";
import { template } from "../src/documents.js";
import { decode, encode } from "../src/platform.js";

const project = () => template(3);

test("shared snapshot carries source files and nothing private", () => {
  const snapshot = project();
  const metaFile = snapshot.files.find((f) => f.path === ".ada/project.json");
  const meta = JSON.parse(decode(metaFile.data));
  meta.ai = { provider: "SECRET" };
  meta.editor = { machinePath: "SECRET" };
  meta.run = { command: "SECRET" };
  metaFile.data = encode(JSON.stringify(meta));
  const scene = snapshot.files.find((f) => f.path.endsWith(".ascn"));
  const value = JSON.parse(decode(scene.data));
  value.editor = { selectedEntity: "SECRET" };
  scene.data = encode(JSON.stringify(value));
  snapshot.messages = [{ id: "1", role: "user", content: "SECRET" }];

  const shared = sharedSnapshot(snapshot);

  assert.equal(shared.messages, undefined);
  for (const file of shared.files)
    assert.doesNotMatch(decode(file.data), /SECRET/);
});

test("files survive chunking even when chunks arrive out of order", async () => {
  const big = {
    path: "Assets/big.bin",
    data: Buffer.alloc(250_000, 7).toString("base64"),
  };
  const files = [...project().files, big];
  const metas = await describeFiles(files);
  const assembler = new SnapshotAssembler({
    revision: 1,
    files: metas,
    removed: [],
  });
  const chunks = files.flatMap((file) => fileChunks(file, 1));
  assert.ok(chunks.every((c) => c.data.length <= CHUNK));
  for (const chunk of chunks.reverse()) assembler.add(chunk);
  assert.ok(assembler.complete);
  const result = await assembler.finish([]);
  assert.deepEqual(
    result.find((f) => f.path === big.path),
    big,
  );
});

test("a changed-files update replaces and removes only what it names", async () => {
  const before = [
    { path: "Sources/A.ada", data: encode("a") },
    { path: "Sources/B.ada", data: encode("b") },
  ];
  const next = { path: "Sources/A.ada", data: encode("a2") };
  const assembler = new SnapshotAssembler({
    revision: 2,
    files: await describeFiles([next]),
    removed: ["Sources/B.ada"],
  });
  for (const chunk of fileChunks(next, 2)) assembler.add(chunk);
  assert.deepEqual(await assembler.finish(before), [next]);
});

test("corrupted content is rejected", async () => {
  const file = { path: "Sources/A.ada", data: encode("a") };
  const assembler = new SnapshotAssembler({
    revision: 1,
    files: await describeFiles([file]),
    removed: [],
  });
  assembler.add({ revision: 1, path: file.path, index: 0, data: encode("z") });
  await assert.rejects(assembler.finish([]));
});

test("unsafe paths and oversized declarations are rejected before any data", () => {
  const file = (path, size = 1) => ({ path, size, sha256: "0".repeat(64) });
  const make = (files, removed = []) =>
    new SnapshotAssembler({ revision: 1, files, removed });
  assert.throws(() => make([file("../escape.ada")]));
  assert.throws(() => make([file("Sources/A.ada", 17 * 1024 * 1024)]));
  assert.throws(() => make([file("Sources/A.ada"), file("sources/a.ada")]));
  assert.throws(() =>
    make(Array.from({ length: 513 }, (_, n) => file(`Assets/${n}.bin`))),
  );
  assert.throws(() =>
    make(
      Array.from({ length: 5 }, (_, n) =>
        file(`Assets/${n}.bin`, 15 * 1024 * 1024),
      ),
    ),
  );
  assert.throws(() => make([], ["../escape.ada"]));
});

test("unrequested or repeated chunks are rejected", async () => {
  const file = { path: "Sources/A.ada", data: encode("a") };
  const assembler = new SnapshotAssembler({
    revision: 1,
    files: await describeFiles([file]),
    removed: [],
  });
  assert.throws(() =>
    assembler.add({ revision: 1, path: "Sources/B.ada", index: 0, data: "" }),
  );
  assert.throws(() =>
    assembler.add({ revision: 1, path: file.path, index: 1, data: file.data }),
  );
  assembler.add({ revision: 1, path: file.path, index: 0, data: file.data });
  assert.throws(() =>
    assembler.add({ revision: 1, path: file.path, index: 0, data: file.data }),
  );
});

test("messages are versioned and bounded", () => {
  const bytes = encodeMessage({ type: "hello", name: "Миша" });
  assert.deepEqual(decodeMessage(bytes), { v: 1, type: "hello", name: "Миша" });
  assert.equal(
    decodeMessage(new TextEncoder().encode('{"v":2,"type":"hello"}')),
    null,
  );
  assert.equal(decodeMessage(new TextEncoder().encode("not json")), null);
  assert.equal(decodeMessage(new Uint8Array(300 * 1024)), null);
});

test("presence accepts only finite, bounded camera values", () => {
  const presence = {
    scene: "Assets/Scenes/Main.ascn",
    camera: { position: [1, 2, 3], rotation: [0, 0, 0, 1] },
    selected: null,
    playing: false,
    sequence: 4,
  };
  assert.deepEqual(validPresence(presence), presence);
  assert.deepEqual(
    validPresence({
      ...presence,
      extra: 1,
      camera: { ...presence.camera, zoom: 2 },
    }),
    { ...presence, camera: { ...presence.camera, zoom: 2 } },
  );
  for (const camera of [
    null,
    { position: [1, 2], rotation: [0, 0, 0, 1] },
    { position: [1, 2, null], rotation: [0, 0, 0, 1] },
    { position: [1, 2, 3], rotation: [0, 0, 0, 0] },
    { position: [1, 2, 1e9], rotation: [0, 0, 0, 1] },
    { position: [1, 2, 3], rotation: [0, 0, 0, 1], zoom: -1 },
  ])
    assert.equal(validPresence({ ...presence, camera }), null);
  assert.equal(validPresence({ ...presence, scene: "x".repeat(600) }), null);
  assert.equal(validPresence({ ...presence, selected: 5 }), null);
});

test("join codes tolerate spaces, dashes and lower case", () => {
  assert.equal(normalizeCode(" k7qm-4zpx "), "K7QM4ZPX");
  assert.equal(normalizeCode("K7QM4ZP"), null);
  assert.equal(normalizeCode("K7QM4ZP0"), null);
});
