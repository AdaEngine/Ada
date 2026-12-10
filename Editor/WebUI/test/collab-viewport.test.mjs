import test from "node:test";
import assert from "node:assert/strict";
import { StudioEditor } from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor.js";
import { PeerOverlay } from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-peers.js";
import * as M from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor-math.js";

const projection = [
  1, 0, 0, 0, 0, 1.6, 0, 0, 0, 0, 1.0001, 1, 0, 0, -0.10001, 0,
];
const wait = (ms = 600) => new Promise((resolve) => setTimeout(resolve, ms));

function viewport() {
  globalThis.innerWidth = 1000;
  globalThis.innerHeight = 600;
  const editor = Object.create(StudioEditor.prototype);
  const nodes = [];
  const events = [];
  const camera = [...M.identity];
  camera[14] = -10;
  Object.assign(editor, {
    enabled: true,
    revision: "r",
    selected: null,
    tool: "move",
    keys: new Set(),
    agentTargets: [],
    is3DProject: false,
    state: { camera, projection, entities: [] },
    svg: {
      replaceChildren: () => (nodes.length = 0),
      hasPointerCapture: () => false,
    },
    node(name, attributes) {
      const node = { name, attributes, textContent: "" };
      nodes.push(node);
      return node;
    },
    notify: (type, value) => events.push({ type, value }),
    native(payload) {
      if (payload.type !== "camera") return this.state;
      const [x, y, z, w] = payload.rotation;
      const columns = [
        M.rotate([x, y, z, w], [1, 0, 0]),
        M.rotate([x, y, z, w], [0, 1, 0]),
        M.rotate([x, y, z, w], [0, 0, 1]),
      ];
      this.state.camera = [
        ...columns[0],
        0,
        ...columns[1],
        0,
        ...columns[2],
        0,
        ...payload.position,
        1,
      ];
      return this.state;
    },
  });
  editor.peers = new PeerOverlay(() => editor.draw());
  return { editor, nodes, events };
}

const peer = (extra = {}) => ({
  id: "host",
  label: "Миша",
  color: "#4fc3a1",
  position: [0, 0, 0],
  rotation: [0, 0, 0, 1],
  selected: null,
  ...extra,
});

test("a remote camera is drawn with its name and never blocks the pointer", () => {
  const { editor, nodes } = viewport();
  editor.command({ action: "peers", peers: [peer()] });
  // The view cone is filled triangles that fade out, not wire lines.
  const cone = nodes.filter((n) =>
    String(n.attributes.fill).startsWith("url("),
  );
  assert.equal(cone.length, 4);
  assert.ok(cone.every((n) => n.attributes.points.split(" ").length === 3));
  const stops = nodes.filter((n) => n.name === "stop");
  assert.ok(stops.some((n) => n.attributes["stop-opacity"] === 0));
  assert.equal(
    nodes.filter((n) => ["path", "line"].includes(n.name)).length,
    0,
  );
  assert.equal(nodes.find((n) => n.name === "text").textContent, "Миша");
  assert.equal(
    nodes.find((n) => n.name === "g").attributes["pointer-events"],
    "none",
  );
  editor.command({ action: "peers", peers: [] });
  assert.equal(nodes.length, 0);
});

test("invalid peers are ignored", () => {
  const { editor, nodes } = viewport();
  editor.command({
    action: "peers",
    peers: [
      peer({ position: [0, NaN, 0] }),
      peer({ color: "red;}" }),
      peer({ rotation: [0, 0, 0] }),
      null,
    ],
  });
  assert.equal(nodes.length, 0);
});

test("a camera update does not cancel the local drag", () => {
  const { editor } = viewport();
  const drag = { kind: "gizmo", pointer: 1, entity: { id: "a" }, start: {} };
  editor.drag = drag;
  editor.command({ action: "peers", peers: [peer()] });
  editor.command({ action: "follow", token: 1, camera: peer() });
  assert.equal(editor.drag, drag);
});

test("following moves the own camera until the viewer takes over", async () => {
  const { editor, events } = viewport();
  const target = { position: [4, 2, -3], rotation: [0, 0, 0, 1] };
  editor.command({ action: "follow", token: 1, camera: target });
  await wait();
  assert.deepEqual(
    editor.pose().position.map((v) => Math.round(v * 100) / 100),
    target.position,
  );
  assert.ok(events.some((e) => e.type === "camera"));

  editor.wheel({ preventDefault() {}, deltaY: -100 });
  assert.ok(events.some((e) => e.type === "follow-stop"));
  const moved = editor.pose().position;
  // A command already in flight must not pull the camera back.
  editor.command({ action: "follow", token: 1, camera: target });
  await wait(100);
  assert.deepEqual(editor.pose().position, moved);
  editor.command({ action: "follow", token: 2, camera: target });
  await wait();
  assert.notDeepEqual(editor.pose().position, moved);
  editor.command({ action: "follow", camera: null });
});

test("the camera is reported after editor commands", async () => {
  const { editor, events } = viewport();
  editor.command({ selected: null });
  await wait(100);
  const report = events.find((e) => e.type === "camera");
  assert.deepEqual(report.value.position, [0, 0, -10]);
  assert.equal(report.value.rotation.length, 4);
});

test("a view only scene has no transform handles", () => {
  const { editor, nodes } = viewport();
  const entity = {
    id: "cube",
    matrix: [...M.identity],
    min: [-1, -1, -1],
    max: [1, 1, 1],
  };
  editor.state.entities = [entity];
  editor.command({ selected: "cube", tool: "move" });
  assert.ok(nodes.some((n) => n.attributes["data-handle"] !== undefined));
  editor.command({ selected: "cube", readOnly: true });
  assert.equal(
    nodes.some((n) => n.attributes["data-handle"] !== undefined),
    false,
  );
});

test("a camera crossing the near plane still draws finite shapes", () => {
  const { editor, nodes } = viewport();
  editor.command({
    action: "peers",
    peers: [
      peer({ position: [0.4, 0, -10.5] }),
      peer({ id: "b", position: [0, 0, -40] }),
    ],
  });
  for (const node of nodes)
    for (const value of Object.values(node.attributes))
      assert.doesNotMatch(String(value), /NaN|Infinity/);
});

test("a peer selection box moves together with the frame on screen", () => {
  const { editor, nodes } = viewport();
  const cube = {
    id: "cube",
    matrix: [...M.identity],
    min: [-1, -1, -1],
    max: [1, 1, 1],
  };
  editor.state.entities = [cube];
  const box = () =>
    nodes.find((n) => n.attributes["stroke-dasharray"]).attributes.d;
  editor.command({ action: "peers", peers: [peer({ selected: "cube" })] });
  editor.framePresented(editor.framePrepared());
  const onScreen = box();

  const matrix = [...M.identity];
  matrix[12] = 2;
  editor.state = { ...editor.state, entities: [{ ...cube, matrix }] };
  const next = editor.framePrepared();
  editor.draw();
  assert.equal(box(), onScreen, "a queued frame must not move the box");

  editor.framePresented(next);
  assert.notEqual(box(), onScreen);
});
