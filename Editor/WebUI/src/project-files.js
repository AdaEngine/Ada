import { bytes } from "./platform.js";

/** How a project file previews and opens. */
export function fileKind(path) {
  const extension = path.split(".").at(-1).toLowerCase();
  if (extension === "ascn") return "scene";
  if (["png", "jpg", "jpeg"].includes(extension)) return "image";
  if (["wav", "ogg"].includes(extension)) return "audio";
  if (["glb", "vox"].includes(extension)) return "model";
  if (
    ["ada", "md", "txt", "ui", "json", "tilemap", "tileset", "gltf"].includes(
      extension,
    )
  )
    return "text";
  return "binary";
}

const byName = (a, b) => a.name.localeCompare(b.name);
const nameOf = (path) => path.split("/").at(-1);
// Uploads are stored as <uuid>_<name>; people know them by the name.
export const displayName = (path) =>
  nameOf(path).replace(/^[0-9a-f]{8}-[0-9a-f-]{27}_/i, "");

/** All folders in display order, each with its nesting depth. */
export function folderTree(files) {
  const folders = new Set();
  for (const { path } of files) {
    const parts = path.split("/").slice(0, -1);
    parts.forEach((_, i) => folders.add(parts.slice(0, i + 1).join("/")));
  }
  // Compare by segment so a folder is always followed by its own children.
  const order = (a, b) => {
    const left = a.split("/"),
      right = b.split("/");
    for (let i = 0; i < Math.min(left.length, right.length); i++)
      if (left[i] !== right[i]) return left[i].localeCompare(right[i]);
    return left.length - right.length;
  };
  return [...folders].sort(order).map((path) => ({
    path,
    name: nameOf(path),
    depth: path.split("/").length - 1,
  }));
}

/** Direct children of a folder, or every name match while searching. */
export function folderContents(files, folder, search = "") {
  const query = search.trim().toLowerCase();
  const entry = (f) => ({ ...f, name: displayName(f.path) });
  if (query)
    return {
      folders: [],
      files: files
        .filter((f) => displayName(f.path).toLowerCase().includes(query))
        .map(entry)
        .sort(byName),
    };
  const prefix = folder ? folder + "/" : "";
  const children = new Map();
  const direct = [];
  for (const f of files) {
    if (!f.path.startsWith(prefix)) continue;
    const rest = f.path.slice(prefix.length);
    const slash = rest.indexOf("/");
    if (slash < 0) direct.push(entry(f));
    else {
      const name = rest.slice(0, slash);
      children.set(name, (children.get(name) ?? 0) + 1);
    }
  }
  return {
    folders: [...children]
      .map(([name, count]) => ({ name, count, path: prefix + name }))
      .sort(byName),
    files: direct.sort(byName),
  };
}

/** The first lines of a base64 text file, without decoding all of it. */
export function excerpt(data, lines = 6) {
  const head = bytes(data.slice(0, 1600));
  return new TextDecoder()
    .decode(head, { stream: true })
    .split(/\r?\n/)
    .slice(0, lines)
    .join("\n");
}

/** Peak level of each of `count` equal slices, relative to the loudest. */
export function waveform(samples, count = 24) {
  const peaks = Array.from({ length: count }, (_, i) => {
    const end = Math.floor(((i + 1) * samples.length) / count);
    let peak = 0;
    for (let j = Math.floor((i * samples.length) / count); j < end; j++)
      peak = Math.max(peak, Math.abs(samples[j]));
    return peak;
  });
  const loudest = Math.max(...peaks);
  return loudest ? peaks.map((peak) => peak / loudest) : peaks;
}

const defaults = {
  open: false,
  tab: "project",
  height: 288,
  folder: "Assets",
  layout: "grid",
};

export function readDockState(stored) {
  let value;
  try {
    value = JSON.parse(stored) ?? {};
  } catch {
    value = {};
  }
  return {
    open: value.open === true,
    tab: value.tab === "console" ? "console" : defaults.tab,
    height: Number.isFinite(value.height) ? value.height : defaults.height,
    folder: typeof value.folder === "string" ? value.folder : defaults.folder,
    layout: value.layout === "list" ? "list" : defaults.layout,
  };
}

export const clampDockHeight = (height, windowHeight) =>
  Math.round(Math.max(160, Math.min(height, windowHeight * 0.7)));

/** A short stand-in for a file's content, for caches that must not hold it. */
export function contentKey(data) {
  // cyrb53: fast, and 53 bits are plenty beside the length.
  let a = 0xdeadbeef,
    b = 0x41c6ce57;
  for (let i = 0; i < data.length; i++) {
    const code = data.charCodeAt(i);
    a = Math.imul(a ^ code, 2654435761);
    b = Math.imul(b ^ code, 1597334677);
  }
  a =
    Math.imul(a ^ (a >>> 16), 2246822507) ^
    Math.imul(b ^ (b >>> 13), 3266489909);
  b =
    Math.imul(b ^ (b >>> 16), 2246822507) ^
    Math.imul(a ^ (a >>> 13), 3266489909);
  return `${data.length}:${(4294967296 * (2097151 & b) + (a >>> 0)).toString(36)}`;
}
