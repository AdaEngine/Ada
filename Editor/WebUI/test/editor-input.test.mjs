import test from "node:test";
import assert from "node:assert/strict";
import { StudioEditor } from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor.js";
import * as M from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor-math.js";

test("the orthographic camera frame retains the inherited world scale", () => {
  const matrix = [...M.identity];
  matrix[0] = 2;
  matrix[5] = 3;
  matrix[12] = 8;
  const lines = M.cameraLines(
    matrix,
    { projection: "orthographic", viewport: [100, 50], scale: 2 },
    [800, 600],
    false,
  );
  assert.deepEqual(lines[0], [
    [-42, -37.5, 0],
    [58, -37.5, 0],
  ]);
  assert.deepEqual(lines[1], [
    [58, -37.5, 0],
    [58, 37.5, 0],
  ]);
});

test("ground guide follows the project mode and visible geometry", () => {
  const editor = Object.create(StudioEditor.prototype);
  const drawn = [];
  Object.assign(editor, {
    enabled: true,
    svg: { replaceChildren() {} },
    geometry: () => ({}),
    drawGroundGrid: () => drawn.push(true),
    state: { zoom: 1, entities: [] },
    is3DProject: true,
  });
  editor.draw();
  assert.equal(drawn.length, 1, "orthographic 3D keeps the guide");
  editor.is3DProject = false;
  editor.state.zoom = undefined;
  editor.draw();
  assert.equal(drawn.length, 1, "perspective 2D stays without guides");
  editor.is3DProject = true;
  editor.state.entities.push({ id: "cube", visible: true, pickable: true });
  editor.draw();
  assert.equal(drawn.length, 1, "visible geometry hides the guide");
});

function viewport() {
  globalThis.innerWidth = 1000;
  globalThis.innerHeight = 600;
  globalThis.document = {
    elementFromPoint: () => ({ closest: () => ({ getAttribute: () => "0" }) }),
  };
  const editor = Object.create(StudioEditor.prototype),
    events = [],
    commands = [];
  const matrix = [...M.identity],
    camera = [...M.identity];
  camera[14] = -10;
  Object.assign(editor, {
    enabled: true,
    revision: "scene-1",
    selected: "object",
    tool: "move",
    local: false,
    snapping: false,
    keys: new Set(),
    svg: { hasPointerCapture: () => false },
    draw() {},
    notify: (...event) => events.push(event),
    state: {
      camera,
      projection: [
        1,
        0,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        100 / 99.9,
        1,
        0,
        0,
        -10 / 99.9,
        0,
      ],
      entities: [
        {
          id: "object",
          matrix,
          parent: [...M.identity],
          position: [0, 0, 0],
          rotation: [0, 0, 0, 1],
          scale: [1, 1, 1],
          min: [-0.5, -0.5, -0.5],
          max: [0.5, 0.5, 0.5],
        },
      ],
    },
    native(value) {
      commands.push(value);
      if (value.type === "transform" || value.type === "previewTransform") {
        const e = this.state.entities[0];
        Object.assign(e, structuredClone(value.transform));
        e.matrix = [...M.identity];
        e.matrix.splice(12, 3, ...e.position);
      }
      return this.state;
    },
  });
  const input = (phase, x = 270, more = {}) =>
    editor.input({
      revision: "scene-1",
      phase,
      x,
      y: 150,
      width: 500,
      height: 300,
      button: 0,
      pointerId: 1,
      ...more,
    });
  return { editor, events, commands, input };
}
test("inspector previews preserve the authored quaternion and emit no scene edit", () => {
  const { editor, events, commands } = viewport();
  const transform = {
    position: [1, 0, 0],
    rotation: [0.5, 0, 0, 1],
    scale: [1, 1, 1],
  };
  const command = { action: "previewTransform", id: "object", transform };
  assert.deepEqual(editor.command({ ...command, revision: "old" }), {
    ok: false,
  });
  assert.equal(commands.length, 0);
  assert.deepEqual(editor.command({ ...command, revision: "scene-1" }), {
    ok: true,
  });
  assert.deepEqual(commands, [
    { type: "previewTransform", id: "object", transform },
  ]);
  assert.deepEqual(editor.state.entities[0].rotation, transform.rotation);
  assert.equal(events.length, 0);
});
test("captured input maps Studio coordinates to engine coordinates and commits one gesture", () => {
  const h = viewport();
  h.input("down");
  for (const x of [275, 280, 285, 290, 295]) h.input("move", x, { button: -1 });
  assert.equal(h.events.length, 0);
  h.input("up", 295);
  assert.equal(h.events.length, 1);
  assert.equal(h.events[0][0], "transform");
  assert.ok(Math.abs(h.events[0][1].transform.position[0] - 1) < 1e-6);
  assert.equal(h.events[0][1].revision, "scene-1");
});
test("pointer cancellation rolls back live edits without a document commit", () => {
  const h = viewport();
  h.input("down");
  h.input("move", 295, { button: -1 });
  h.input("cancel");
  assert.equal(h.events.length, 0);
  assert.deepEqual(h.editor.state.entities[0].position, [0, 0, 0]);
  assert.equal(h.editor.drag, null);
});
test("input rejects invalid coordinates and ignores stale scenes or Play mode", () => {
  const h = viewport();
  assert.throws(() => h.input("down", Infinity), /Invalid editor pointer/);
  assert.throws(
    () => h.input("down", 270, { button: 8 }),
    /Invalid editor pointer/,
  );
  assert.deepEqual(h.input("down", 270, { revision: "old" }), { ok: false });
  h.editor.enabled = false;
  assert.deepEqual(h.input("down"), { ok: false });
  assert.equal(h.commands.length, 0);
});
test("right-drag looks around and never commits a scene transform", () => {
  const h = viewport();
  globalThis.requestAnimationFrame = () => 0;
  h.input("down", 270, { button: 2 });
  h.input("move", 295, { button: -1 });
  h.input("up", 295, { button: 2 });
  const command = h.commands.find((c) => c.type === "camera");
  assert.ok(command);
  assert.ok(command.rotation[1] > 0);
  assert.equal(h.events.length, 0);
  assert.equal(h.editor.drag, null);
});
test("camera-only replies retain entities and picking refreshes them", () => {
  const { editor } = viewport();
  delete editor.native;
  const oldEntities = editor.state.entities;
  editor.selected = null;
  const commands = [];
  globalThis.__adaStudioEditor = (payload) => {
    const request = JSON.parse(payload);
    commands.push(request);
    const response = {
      camera: editor.state.camera,
      projection: editor.state.projection,
    };
    if (!request.cameraOnly)
      response.entities = [{ ...oldEntities[0], pickable: false }];
    return JSON.stringify(response);
  };
  try {
    editor.setCamera(editor.pose());
    assert.equal(commands[0].cameraOnly, true);
    assert.equal(editor.state.entities, oldEntities);
    editor.hit([500, 300]);
    assert.equal(commands[1].type, "state");
    assert.equal(editor.state.entities[0].pickable, false);
    editor.selected = "object";
    editor.setCamera(editor.pose());
    assert.equal(commands[2].cameraOnly, false);
  } finally {
    delete globalThis.__adaStudioEditor;
  }
});

test("annotation picking uses scene bounds without selecting, dragging or transforming an object", () => {
  const h = viewport();
  h.editor.state.entities[0].visible = true;
  h.editor.state.entities[0].pickable = true;
  h.editor.selected = "previous";
  const hit = h.editor.command({
    action: "annotate",
    point: { x: 0.5, y: 0.5 },
    revision: "scene-1",
  });
  assert.equal(hit.entityID, "object");
  assert.equal(h.editor.selected, "previous");
  assert.equal(h.events.length, 0);
  assert.equal(h.commands.length, 0);
  assert.throws(
    () =>
      h.editor.command({
        action: "annotate",
        point: { x: -1, y: 0.5 },
        revision: "scene-1",
      }),
    /Invalid annotation/,
  );
  assert.throws(
    () =>
      h.editor.command({
        action: "annotate",
        point: { x: 0.5, y: 0.5 },
        revision: "stale",
      }),
    /Invalid annotation/,
  );
});

test("overlay follows the frame on screen, not the newest camera", () => {
  const { editor } = viewport();
  let draws = 0;
  editor.draw = () => draws++;
  const cameraX = () => {
    const g = editor.geometry();
    return M.project([0, 0, 0], g.vp, g.size)[0];
  };
  const first = editor.state;
  editor.framePresented(editor.framePrepared());
  const onScreen = cameraX();

  const camera = [...first.camera];
  camera[12] = 2;
  editor.state = { ...first, camera };
  const next = editor.framePrepared();
  assert.equal(cameraX(), onScreen, "a queued frame must not move the overlay");

  const before = draws;
  editor.framePresented(next);
  assert.notEqual(cameraX(), onScreen);
  assert.equal(draws, before + 1);

  editor.framePresented(next);
  editor.framePresented(999);
  assert.equal(draws, before + 1, "repeated or unknown frames redraw nothing");
});
