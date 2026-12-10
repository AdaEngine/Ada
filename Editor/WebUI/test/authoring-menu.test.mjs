import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { template, textFile, scene } from "../src/documents.js";
import { normalizeScene } from "../src/authoring-validation.js";
import { applyOperations } from "../src/scene-tools.js";
import { encode } from "../src/platform.js";
import { file, scenePath } from "../src/documents.js";
import { stringifySceneValue } from "../src/scene-codec.js";
import {
  addComponentOperations,
  assetChoices,
  assetField,
  canPlace,
  componentChoices,
  objectOperation,
  objectPresets,
  placeOperation,
  resetOperation,
} from "../src/authoring-menu.js";

const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
const schema = (typeName) =>
  contract.components.find((c) => c.typeName === typeName);

function project(dimension = 3) {
  const snapshot = template(dimension);
  snapshot.files.push(
    textFile("Assets/Models/Hero.glb", "glb"),
    textFile("Assets/Sounds/jump.wav", "wav"),
    textFile("Assets/Textures/brick.png", "png"),
  );
  return snapshot;
}

/** Applies operations and runs the same normalization as the assistant. */
function apply(snapshot, operations) {
  const value = scene(snapshot);
  applyOperations(value, operations);
  file(snapshot, scenePath(snapshot)).data = encode(
    stringifySceneValue(value, 2),
  );
  return normalizeScene(snapshot, contract, []).value.entities.at(-1);
}

test("every object preset creates a valid entity", () => {
  for (const dimension of [2, 3]) {
    for (const preset of objectPresets(dimension)) {
      const snapshot = project(dimension);
      const asset = preset.asset
        ? assetChoices(snapshot, preset.asset)[0]
        : undefined;
      const entity = apply(snapshot, [
        objectOperation(preset, contract, scene(snapshot), asset),
      ]);
      assert.equal(entity.name, preset.name(), preset.id);
      assert.ok(entity.components["AdaTransform.Transform"], preset.id);
    }
  }
  assert.deepEqual(
    objectPresets(3).map((p) => p.id),
    [
      "empty",
      "cube",
      "sphere",
      "plane",
      "directional-light",
      "point-light",
      "camera",
      "audio",
    ],
  );
});

test("a second camera does not take over the active one", () => {
  const snapshot = project(3);
  const camera = objectPresets(3).find((p) => p.id === "camera");
  const added = apply(snapshot, [
    objectOperation(camera, contract, scene(snapshot)),
  ]);
  assert.equal(added.components["AdaRender.Camera"].isActive, false);
});

test("only assets the project kind can show are placeable", () => {
  assert.equal(canPlace("Assets/Models/Hero.glb", 3), true);
  assert.equal(canPlace("Assets/Models/Hero.glb", 2), false);
  assert.equal(canPlace("Assets/Textures/brick.png", 2), true);
  assert.equal(canPlace("Assets/Textures/brick.png", 3), false);
  assert.equal(canPlace("Assets/Sounds/jump.wav", 3), true);
  assert.equal(canPlace("Docs/jump.wav", 3), false);
  assert.equal(canPlace("Sources/Game.ada", 3), false);
});

test("placing an asset creates a named entity referencing it", () => {
  const snapshot = project(3);
  snapshot.files.push(
    textFile(
      "Assets/Imports/0f8fad5b-d9cb-469f-a165-70867728950e_Big_Rock.glb",
      "glb",
    ),
  );
  const entity = apply(snapshot, [
    placeOperation(
      "Assets/Imports/0f8fad5b-d9cb-469f-a165-70867728950e_Big_Rock.glb",
      contract,
    ),
  ]);
  assert.equal(entity.name, "Big_Rock");
  assert.equal(
    entity.components["AdaScene.Model3DSource"].source,
    "@res://Imports/0f8fad5b-d9cb-469f-a165-70867728950e_Big_Rock.glb",
  );
  const sprite = project(2);
  assert.equal(
    apply(sprite, [placeOperation("Assets/Textures/brick.png", contract)])
      .components["AdaSprite.Sprite"].texture,
    "@res://Textures/brick.png",
  );
});

test("present components are marked and script components are listed apart", () => {
  const snapshot = project(3);
  const camera = scene(snapshot).entities[0];
  const choices = componentChoices(contract, [{ typeName: "Health" }], camera);
  const find = (typeName) => choices.find((c) => c.typeName === typeName);
  assert.equal(find("AdaRender.Camera").present, true);
  assert.equal(find("AdaScene.PointLightComponent").present, false);
  assert.equal(find("Health").group, "script");
  assert.equal(find("AdaScene.PointLightComponent").group, "engine");
});

test("adding a component attaches what it requires and its asset", () => {
  const snapshot = project(3);
  const empty = objectPresets(3)[0];
  apply(snapshot, [
    { ...objectOperation(empty, contract, scene(snapshot)), components: {} },
  ]);
  const entity = scene(snapshot).entities.at(-1);
  assert.equal(assetField("AdaAudio.AudioSource").name, "source");
  const operations = addComponentOperations(
    entity,
    schema("AdaAudio.AudioSource"),
    contract,
    "Assets/Sounds/jump.wav",
  );
  assert.deepEqual(
    operations.map((o) => o.typeName),
    ["AdaTransform.Transform", "AdaAudio.AudioSource"],
  );
  const added = apply(snapshot, operations);
  assert.equal(
    added.components["AdaAudio.AudioSource"].source,
    "@res://Sounds/jump.wav",
  );
});

test("a component cannot be added twice and Reset keeps its asset", () => {
  const snapshot = project(3);
  apply(snapshot, [placeOperation("Assets/Models/Hero.glb", contract)]);
  const entity = scene(snapshot).entities.at(-1);
  assert.throws(() =>
    applyOperations(
      scene(snapshot),
      addComponentOperations(
        entity,
        schema("AdaScene.Model3DSource"),
        contract,
        "Assets/Models/Hero.glb",
      ),
    ),
  );
  entity.components["AdaScene.Model3DSource"].autoplay = true;
  const reset = resetOperation(
    entity,
    "AdaScene.Model3DSource",
    schema("AdaScene.Model3DSource"),
  );
  assert.equal(reset.payload.autoplay, false);
  assert.equal(reset.payload.source, "@res://Models/Hero.glb");
});

test("engine fields the web schema does not list survive an edit", () => {
  const snapshot = project(3);
  const value = scene(snapshot);
  const camera = value.entities.find((e) => e.components["AdaRender.Camera"]);
  camera.components["AdaRender.Environment3D"] = {
    ...structuredClone(schema("AdaRender.Environment3D").defaultPayload),
    shadows: { cascadeCount: 1, resolution: 256 },
  };
  file(snapshot, scenePath(snapshot)).data = encode(
    stringifySceneValue(value, 2),
  );
  const saved = scene(snapshot);
  const edited = scene(snapshot);
  edited.entities.push({
    id: crypto.randomUUID(),
    name: "Added",
    enabled: true,
    parent: null,
    components: {},
  });
  const write = () =>
    (file(snapshot, scenePath(snapshot)).data = encode(
      stringifySceneValue(edited, 2),
    ));
  write();
  const result = normalizeScene(snapshot, contract, [], saved);
  assert.deepEqual(
    result.value.entities.find((e) => e.id === camera.id).components[
      "AdaRender.Environment3D"
    ].shadows,
    { cascadeCount: 1, resolution: 256 },
  );
  // Introducing or changing such a field is still refused.
  assert.throws(() => normalizeScene(snapshot, contract, []));
  edited.entities.find((e) => e.id === camera.id).components[
    "AdaRender.Environment3D"
  ].shadows.resolution = 512;
  write();
  assert.throws(
    () => normalizeScene(snapshot, contract, [], saved),
    (e) => e.code === "component.field",
  );
});

test("a camera added to an object never takes over the active one", () => {
  const snapshot = project(3);
  const value = scene(snapshot);
  const cube = value.entities.find((e) => !e.components["AdaRender.Camera"]);
  assert.ok(value.entities.some((e) => e.components["AdaRender.Camera"]));
  for (const typeName of ["AdaRender.Camera", "AdaRender.Environment3D"]) {
    const operations = addComponentOperations(
      cube,
      schema(typeName),
      contract,
      undefined,
      value,
    );
    const camera = operations.find((o) => o.typeName === "AdaRender.Camera");
    assert.equal(camera.payload.isActive, false, typeName);
  }
  const lone = structuredClone(value);
  lone.entities = lone.entities.filter(
    (e) => !e.components["AdaRender.Camera"],
  );
  const [camera] = addComponentOperations(
    cube,
    schema("AdaRender.Camera"),
    contract,
    undefined,
    lone,
  );
  assert.equal(camera.payload.isActive, true);
});

test("every format the audio component accepts can be placed", () => {
  for (const dimension of [2, 3])
    for (const name of ["a.wav", "a.mp3", "a.MP3", "a.flac"])
      assert.equal(canPlace("Assets/" + name, dimension), true, name);
  assert.equal(canPlace("Assets/a.ogg", 3), false);
  assert.equal(canPlace("Docs/a.wav", 3), false);
});
