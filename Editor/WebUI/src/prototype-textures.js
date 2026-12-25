import { file, scene, scenePath, validPath } from "./documents.js";
import { stringifySceneValue } from "./scene-codec.js";
import { LocalizedError } from "./localization.js";
import { base64, encode } from "./platform.js";

export const colors = ["Light", "Dark", "Green", "Orange", "Purple", "Red"];
export const patterns = Array.from({ length: 13 }, (_, i) =>
  String(i + 1).padStart(2, "0"),
);
const libraryURL = (path) =>
  new URL("./kenney-prototype/" + path, import.meta.url);
const missing = () =>
  new LocalizedError("Could not load the texture. Try again.");

function textureName(color, pattern) {
  if (!colors.includes(color) || !patterns.includes(pattern)) throw missing();
  return color + "/texture_" + pattern + ".png";
}

export function previewURL(color, pattern) {
  return libraryURL(textureName(color, pattern));
}

export function prototypeChoice(path) {
  const match =
    /^@res:\/\/Textures\/Kenney\/([A-Za-z]+)\/texture_(\d\d)(?:-\d+)?\.png$/.exec(
      path,
    );
  return match && colors.includes(match[1]) && patterns.includes(match[2])
    ? { color: match[1], pattern: match[2] }
    : null;
}

export function validRepeat(value) {
  return (
    Array.isArray(value) &&
    value.length === 2 &&
    value.every((n) => Number.isFinite(n) && n > 0 && n <= 1024)
  );
}

export function texturePath(source) {
  if (
    typeof source !== "string" ||
    !source.startsWith("@res://") ||
    !source.toLowerCase().endsWith(".png")
  )
    return null;
  const path = "Assets/" + source.slice(7);
  return path.length <= 220 && validPath(path) && !path.includes("/.")
    ? path
    : null;
}

export async function loadPrototype(color, pattern, read = fetch, signal) {
  async function load(url) {
    const response = await read(url, { signal });
    if (!response.ok) throw missing();
    const data = new Uint8Array(await response.arrayBuffer());
    if (!data.length || data.length > 1024 * 1024) throw missing();
    return data;
  }
  const [image, notice] = await Promise.all([
    load(previewURL(color, pattern)),
    load(libraryURL("License.txt")),
  ]);
  if (
    image.length < 45 ||
    ![137, 80, 78, 71, 13, 10, 26, 10].every((v, i) => image[i] === v) ||
    ![73, 69, 78, 68, 174, 66, 96, 130].every(
      (v, i) => image[image.length - 8 + i] === v,
    ) ||
    !new TextDecoder().decode(notice).includes("CC0")
  )
    throw missing();
  // Decode before committing, so a failed download cannot break the next preview.
  if (typeof createImageBitmap === "function") {
    const bitmap = await createImageBitmap(
      new Blob([image], { type: "image/png" }),
    );
    bitmap.close();
  }
  return { color, pattern, image: base64(image), notice: base64(notice) };
}

// A filename collision must never replace a user's file, even on a case-insensitive disk.
function install(snapshot, path, data) {
  const [stem, ext] = [path.slice(0, -4), path.slice(-4)];
  const match = snapshot.files.find(
    (entry) =>
      entry.data === data &&
      (entry.path === path ||
        (entry.path.startsWith(stem + "-") &&
          entry.path.endsWith(ext) &&
          /^\d+$/.test(entry.path.slice(stem.length + 1, -ext.length)))),
  );
  if (match) return match.path;
  for (let n = 0; ; n++) {
    const name = n ? stem + "-" + n + ext : path;
    const existing = snapshot.files.find(
      (f) => f.path.toLowerCase() === name.toLowerCase(),
    );
    if (!existing) {
      snapshot.files.push({ path: name, data });
      return name;
    }
  }
}

export function applyPrototype(snapshot, id, asset, repeat) {
  const level = scene(snapshot);
  const mesh = level.entities.find((e) => e.id === id)?.components[
    "AdaScene.Mesh3DComponent"
  ];
  if (!mesh) throw new LocalizedError("The selected object has changed.");
  if (asset) {
    if (!validRepeat(repeat))
      throw new LocalizedError(
        "Repeat must be greater than 0 and at most 1024.",
      );
    const path = install(
      snapshot,
      "Assets/Textures/Kenney/" + textureName(asset.color, asset.pattern),
      asset.image,
    );
    install(snapshot, "Docs/Kenney-Prototype.txt", asset.notice);
    mesh.baseColorTexture = "@res://" + path.slice(7);
    mesh.textureRepeat = [...repeat];
  } else {
    delete mesh.baseColorTexture;
    delete mesh.textureRepeat;
  }
  file(snapshot, scenePath(snapshot)).data = encode(
    stringifySceneValue(level, 2),
  );
}
