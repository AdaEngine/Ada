import {
  file,
  metadata,
  scene,
  scenePath,
  startupScenePath,
  template,
  textFile,
} from "./documents.js";
import { encode } from "./platform.js";
import { stringifySceneValue } from "./scene-codec.js";
import { LocalizedError } from "./localization.js";

export function listScenes(snapshot) {
  const open = scenePath(snapshot);
  const startup = startupScenePath(snapshot);
  return snapshot.files
    .filter((f) => /\.ascn$/i.test(f.path))
    .map(({ path }) => ({
      path,
      name: path.split("/").at(-1),
      startup: path === startup,
      open: path === open,
    }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

/** Creates a scene with a camera (and a sun in 3D) and opens it. */
export function newScene(document, input) {
  const name = String(input).trim().replace(/\s+/g, "_");
  if (!/^[A-Za-z0-9_-]{1,64}$/.test(name))
    throw new LocalizedError("Use Latin letters, digits, _ or - for the name");
  const path = `Assets/Scenes/${name}.ascn`;
  const taken = path.toLowerCase();
  if (document.snapshot.files.some((f) => f.path.toLowerCase() === taken))
    throw new LocalizedError("A scene with this name already exists");
  const dimension =
    metadata(document.snapshot).runtime.plugins?.preset === "game2d" ? 2 : 3;
  // The empty project template already holds the right camera and light.
  const blank = template(dimension, name, { empty: true });
  const value = scene(blank);
  if (dimension === 2)
    value.entities = value.entities.filter(
      (e) => "AdaRender.Camera" in e.components,
    );
  document.edit((s) => {
    s.files.push(textFile(path, stringifySceneValue(value, 2)));
    s.openScene = path;
  });
  return path;
}

export function setStartupScene(document) {
  const path = scenePath(document.snapshot);
  document.edit((s) => {
    const meta = metadata(s);
    meta.runtime.entry.scene = path;
    file(s, ".ada/project.json").data = encode(JSON.stringify(meta, null, 2));
  });
}
