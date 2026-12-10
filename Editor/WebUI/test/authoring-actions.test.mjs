import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { Document, scene, template, textFile } from "../src/documents.js";
import { objectPresets } from "../src/authoring-menu.js";
import {
  addComponent,
  createObject,
  listComponents,
  placeAsset,
  removeComponent,
  resetComponent,
} from "../src/authoring-actions.js";

const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
globalThis.fetch = async () => Response.json({ contract });

function studio(dimension = 3) {
  const document = new Document(template(dimension));
  document.snapshot.files.push(textFile("Assets/Models/Hero.glb", "glb"));
  document.snapshot.files.push(textFile("Docs/readme.md", "text"));
  const s = {
    document,
    dimension,
    view: "editor",
    selected: null,
    changes: 0,
    preview: {
      frame: {},
      // The Player checks native values; accept what the schema allowed.
      async message() {
        return { valid: true };
      },
    },
    changed() {
      this.changes++;
    },
    select(id) {
      this.selected = id;
    },
    async stop() {},
  };
  Object.defineProperty(s, "snapshot", { get: () => document.snapshot });
  Object.defineProperty(s, "scene", { get: () => scene(document.snapshot) });
  return s;
}
const preset = (id, dimension = 3) =>
  objectPresets(dimension).find((p) => p.id === id);

test("an object preset is one Undo step and becomes the selection", async () => {
  const s = studio();
  const before = s.scene.entities.length;
  await createObject(s, preset("cube"));
  assert.equal(s.scene.entities.length, before + 1);
  assert.equal(s.document.undoStack.length, 1);
  assert.equal(s.selected, s.scene.entities.at(-1).id);
  assert.equal(s.changes, 1);
  s.document.undo();
  assert.equal(s.scene.entities.length, before);
});

test("placing a model file adds a model object; other files are refused", async () => {
  const s = studio();
  await placeAsset(s, "Assets/Models/Hero.glb");
  const placed = s.scene.entities.at(-1);
  assert.equal(
    placed.components["AdaScene.Model3DSource"].source,
    "@res://Models/Hero.glb",
  );
  const steps = s.document.undoStack.length;
  await assert.rejects(placeAsset(s, "Docs/readme.md"));
  await assert.rejects(placeAsset(s, "Assets/Models/Missing.txt"));
  assert.equal(s.document.undoStack.length, steps);
});

test("a view-only guest cannot change the scene by hand", async () => {
  const s = studio();
  s.document.readOnly = true;
  const before = JSON.stringify(s.snapshot);
  await assert.rejects(createObject(s, preset("cube")));
  await assert.rejects(placeAsset(s, "Assets/Models/Hero.glb"));
  assert.equal(JSON.stringify(s.snapshot), before);
  assert.equal(s.document.undoStack.length, 0);
});

test("components are added, reset and removed one step at a time", async () => {
  const s = studio();
  await createObject(s, preset("empty"));
  const id = s.selected;
  const steps = () => s.document.undoStack.length;
  const choices = await listComponents(s, id);
  const light = choices.find(
    (c) => c.typeName === "AdaScene.PointLightComponent",
  );
  assert.equal(light.present, false);
  const base = steps();
  await addComponent(s, id, light.schema);
  assert.equal(steps(), base + 1);
  const entity = () => s.scene.entities.find((e) => e.id === id);
  assert.ok(entity().components["AdaScene.PointLightComponent"]);
  assert.equal(
    (await listComponents(s, id)).find((c) => c.typeName === light.typeName)
      .present,
    true,
  );
  await assert.rejects(addComponent(s, id, light.schema));
  await resetComponent(s, id, "AdaScene.PointLightComponent");
  await removeComponent(s, id, "AdaScene.PointLightComponent");
  assert.equal(entity().components["AdaScene.PointLightComponent"], undefined);
  s.document.undo();
  assert.ok(entity().components["AdaScene.PointLightComponent"]);
});

test("an entity that vanished is reported instead of edited", async () => {
  const s = studio();
  await assert.rejects(
    removeComponent(s, "missing-id", "AdaTransform.Transform"),
  );
  await assert.rejects(addComponent(s, "missing-id", { typeName: "x" }));
});
