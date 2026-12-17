import assert from "node:assert/strict";
import test from "node:test";
import { Document, template } from "../src/documents.js";
import { normalizeScene } from "../src/authoring-validation.js";

const ui = "AdaUI.UIComponent";
const scripts = "AdaScene.ScriptableComponents";
const contract = {
  components: [
    {
      typeName: ui,
      fields: ["kind", "path", "behaviour", "scriptBindings"].map((name) => ({
        name,
        path: [name],
        kind: "string",
      })),
    },
    { typeName: scripts, fields: [], defaultPayload: { scripts: [] } },
  ],
};

function fixture(type, data) {
  const document = new Document(template(2));
  document.scene((scene) => {
    scene.entities = [{ ...scene.entities[0], components: { [type]: data } }];
  });
  return () => normalizeScene(document.snapshot, contract);
}

test("scene HUD rejects missing assets, broken bindings and invalid script envelopes", () => {
  assert.throws(fixture(ui, { kind: "ui", path: "@res://missing.ui" }), {
    code: "component.asset",
  });
  assert.throws(fixture(ui, { kind: "script", path: "../Private.ada" }), {
    code: "component.asset",
  });
  assert.throws(
    fixture(scripts, {
      scripts: [{ type: "Battle", version: -1, payload: {} }],
    }),
    { code: "component.script" },
  );
  assert.doesNotThrow(
    fixture(scripts, {
      scripts: [{ type: "Battle", version: 1, payload: {} }],
    }),
  );
});
