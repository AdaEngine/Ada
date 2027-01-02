import assert from "node:assert/strict";
import test from "node:test";
import { StudioEditor } from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor.js";
import { Document, template } from "../src/documents.js";
import { Studio } from "../src/studio.js";

const identity = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

test("the edit overlay draws and hides camera marks without changing the scene", () => {
  const entity = {
    id: "camera",
    visible: true,
    matrix: identity,
    min: [-0.5, -0.5, -0.5],
    max: [0.5, 0.5, 0.5],
    camera: { projection: "perspective", active: true, fieldOfView: 1.1 },
  };
  let marks = [];
  const editor = Object.assign(Object.create(StudioEditor.prototype), {
    enabled: true,
    is3DProject: true,
    state: { entities: [entity], camera: identity, projection: identity },
    svg: {
      replaceChildren: () => {
        marks = [];
      },
    },
    node: (tag, attributes) => {
      marks.push(attributes["data-camera-gizmo"]);
      return {};
    },
    revision: "scene",
    geometry: () => ({ vp: identity, size: [800, 600] }),
  });
  editor.draw();
  assert.ok(
    marks.includes("camera"),
    "the authored camera needs a visible mark",
  );
  editor.command({
    action: "viewportView",
    revision: "scene",
    gizmos: false,
    grid: false,
  });
  assert.ok(!marks.includes("camera"));
  assert.equal(editor.state.entities[0], entity);
});

test("editing one shadow setting preserves other fields and uses scene Undo", () => {
  const document = new Document(template(3, "Viewport", { empty: true }));
  const component = "AdaRender.Environment3D";
  const studio = Object.assign(Object.create(Studio.prototype), {
    document,
    changed() {},
  });
  studio.selected = studio.scene.entities[0].id;
  document.scene((scene) => {
    scene.entities[0].components[component].shadows = {
      cascadeCount: 3,
      resolution: 1024,
      extensionOption: "keep",
    };
  });
  const before = studio.entity.components[component].shadows;
  studio.setField(component, ["shadows", "cascadeCount"], 2);
  assert.equal(
    studio.entity.components[component].shadows.cascadeCount,
    2,
    "editing the inspector must change the nested shadow value",
  );
  assert.deepEqual(studio.entity.components[component].shadows, {
    ...before,
    cascadeCount: 2,
  });
  document.undo();
  assert.deepEqual(studio.entity.components[component].shadows, before);
  studio.setField(component, ["shadows", "cascadeCount"], 4);
  assert.deepEqual(studio.entity.components[component].shadows, {
    ...before,
    cascadeCount: 4,
  });
  document.undo();
  assert.deepEqual(studio.entity.components[component].shadows, before);
});
