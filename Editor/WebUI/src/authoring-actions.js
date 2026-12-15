import { file, scene, scenePath } from "./documents.js";
import { encode, decode } from "./platform.js";
import { stringifySceneValue } from "./scene-codec.js";
import { applyOperations } from "./scene-tools.js";
import { authoringEdit } from "./authoring.js";
import { resources } from "./knowledge.js";
import { projectSchemas } from "./project-schemas.js";
import { LocalizedError } from "./localization.js";
import {
  addComponentOperations,
  canPlace,
  componentChoices,
  objectOperation,
  placeOperation,
  resetOperation,
} from "./authoring-menu.js";

// Hand edits use the assistant's validated operations: one action, one Undo.
async function applyScene(s, operations) {
  if (s.collab?.sharesScene(scenePath(s.snapshot)))
    return s.editScene((value) => applyOperations(value, operations));
  s.document.assertEditable();
  await authoringEdit(s, (snapshot) => {
    const value = scene(snapshot);
    applyOperations(value, operations);
    file(snapshot, scenePath(snapshot)).data = encode(
      stringifySceneValue(value, 2),
    );
  });
}

async function createEntity(s, operation) {
  await applyScene(s, [operation]);
  s.select(operation.id);
}

export async function createObject(s, item, asset) {
  const { contract } = await resources();
  await createEntity(s, objectOperation(item, contract, s.scene, asset));
}

export async function placeAsset(s, path) {
  if (!canPlace(path, s.dimension))
    throw new LocalizedError("This file cannot be added to the scene");
  const { contract } = await resources();
  await createEntity(s, placeOperation(path, contract));
  if (s.view !== "editor") await s.stop();
}

async function catalog(s) {
  const { contract } = await resources();
  const declaresComponents = s.snapshot.files.some(
    (f) => f.path.startsWith("Sources/") && /@component\b/.test(decode(f.data)),
  );
  const scripts = declaresComponents ? (await projectSchemas(s)).schemas : [];
  return { contract, scripts };
}

export async function listComponents(s, entityID) {
  const { contract, scripts } = await catalog(s);
  const entity = s.scene?.entities.find((e) => e.id === entityID);
  return entity ? componentChoices(contract, scripts, entity) : [];
}

const entityByID = (s, id) => {
  const entity = s.scene?.entities.find((e) => e.id === id);
  if (!entity)
    throw new LocalizedError("The selected object is no longer in the scene");
  return entity;
};

export async function addComponent(s, entityID, schema, asset) {
  const { contract } = await resources();
  await applyScene(
    s,
    addComponentOperations(
      entityByID(s, entityID),
      schema,
      contract,
      asset,
      s.scene,
    ),
  );
}

export async function resetComponent(s, entityID, typeName) {
  const choice = (await listComponents(s, entityID)).find(
    (c) => c.typeName === typeName,
  );
  if (!choice) throw new LocalizedError("This component cannot be reset");
  await applyScene(s, [
    resetOperation(entityByID(s, entityID), typeName, choice.schema),
  ]);
}

export async function removeComponent(s, entityID, typeName) {
  await applyScene(s, [{ op: "removeComponent", entityID, typeName }]);
}
