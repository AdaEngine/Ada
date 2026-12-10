import test from "node:test";
import assert from "node:assert/strict";
import {
  Document,
  template,
  textFile,
  exportZIP,
  importZIP,
  metadata,
  runnable,
  scene,
  scenePath,
  startupScenePath,
} from "../src/documents.js";
import { listScenes, newScene, setStartupScene } from "../src/scenes.js";

const main = "Assets/Scenes/Main.ascn";
const rename = (document, name) =>
  document.scene((value) => (value.entities[0].name = name));

test("a new scene is opened without changing the startup scene", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Level 2");
  assert.equal(path, "Assets/Scenes/Level_2.ascn");
  assert.equal(scenePath(document.snapshot), path);
  assert.equal(startupScenePath(document.snapshot), main);
  assert.deepEqual(
    scene(document.snapshot).entities.map(
      (e) =>
        "AdaRender.Camera" in e.components ||
        "AdaScene.DirectionalLightComponent" in e.components,
    ),
    [true, true],
  );
  assert.deepEqual(listScenes(document.snapshot), [
    { path, name: "Level_2.ascn", startup: false, open: true },
    { path: main, name: "Main.ascn", startup: true, open: false },
  ]);
});

test("a new 2D scene starts with a camera only", () => {
  const document = new Document(template(2));
  newScene(document, "Menu");
  assert.equal(scene(document.snapshot).entities.length, 1);
});

test("scene names are validated", () => {
  const document = new Document(template(3));
  for (const name of ["", "   ", "../x", "a".repeat(65), "main"])
    assert.throws(() => newScene(document, name), `accepted ${name}`);
  assert.equal(document.undoStack.length, 0);
});

test("edits go to the open scene and each scene keeps them", () => {
  const document = new Document(template(3));
  rename(document, "Main camera");
  const path = newScene(document, "Second");
  rename(document, "Second camera");
  document.openScene(main);
  assert.equal(scene(document.snapshot).entities[0].name, "Main camera");
  document.openScene(path);
  assert.equal(scene(document.snapshot).entities[0].name, "Second camera");
});

test("switching reloads the viewport without counting as a change", () => {
  const document = new Document(template(3));
  newScene(document, "Second");
  const { generation, contentGeneration } = document;
  const undo = document.undoStack.length;
  document.openScene(main);
  assert.equal(document.generation, generation);
  assert.equal(document.contentGeneration, contentGeneration + 1);
  assert.equal(document.undoStack.length, undo);
});

test("the open scene runs but is not saved or exported as the startup scene", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  const copy = runnable(document.snapshot);
  assert.equal(metadata(copy).runtime.entry.scene, path);
  assert.equal(copy.openScene, undefined);
  const exported = importZIP(exportZIP(document.snapshot));
  assert.equal(startupScenePath(exported), main);
  assert.equal(exported.openScene, undefined);
});

test("the startup scene is validated while another scene is open", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  assert.throws(() =>
    document.edit((snapshot) => {
      snapshot.files = snapshot.files.map((entry) =>
        entry.path === main ? textFile(main, "{}") : entry,
      );
    }),
  );
  assert.equal(scenePath(document.snapshot), path);
});

test("Set as startup scene is the only thing that changes the entry scene", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  setStartupScene(document);
  assert.equal(startupScenePath(document.snapshot), path);
  document.undo();
  assert.equal(startupScenePath(document.snapshot), main);
});

test("a broken scene is refused and the current one stays open", () => {
  const document = new Document(template(3));
  document.edit((s) =>
    s.files.push(textFile("Assets/Scenes/Broken.ascn", "{ not a scene")),
  );
  assert.throws(() => document.openScene("Assets/Scenes/Broken.ascn"));
  assert.throws(() => document.openScene("Assets/Scenes/Missing.ascn"));
  assert.equal(scenePath(document.snapshot), main);
});

test("Undo and Redo reopen the scene in which the edit was made", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  rename(document, "Second camera");
  document.openScene(main);
  document.undo();
  assert.equal(scenePath(document.snapshot), path);
  assert.notEqual(scene(document.snapshot).entities[0].name, "Second camera");
  document.openScene(main);
  document.redo();
  assert.equal(scenePath(document.snapshot), path);
  assert.equal(scene(document.snapshot).entities[0].name, "Second camera");
});

test("redoing a new scene opens it again", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  document.undo();
  document.redo();
  assert.equal(scenePath(document.snapshot), path);
  assert.equal(listScenes(document.snapshot).find((s) => s.open).path, path);
});

test("undoing a new scene returns to the previous one", () => {
  const document = new Document(template(3));
  const path = newScene(document, "Second");
  document.undo();
  assert.equal(scenePath(document.snapshot), main);
  assert.equal(
    listScenes(document.snapshot).some((s) => s.path === path),
    false,
  );
});

test("Undo after Redo of a second new scene still lands on the first", () => {
  const document = new Document(template(3));
  const first = newScene(document, "A");
  const second = newScene(document, "B");
  document.undo();
  assert.equal(scenePath(document.snapshot), first);
  document.redo();
  assert.equal(scenePath(document.snapshot), second);
  document.undo();
  assert.equal(scenePath(document.snapshot), first);
  document.undo();
  assert.equal(scenePath(document.snapshot), main);
});
