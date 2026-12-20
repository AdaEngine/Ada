import { createHash } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { unzipSync } from "fflate";
import index from "../assets/quest/store-index.json" with { type: "json" };

function digest(bytes) {
  if (
    !Array.isArray(bytes) ||
    bytes.length !== 32 ||
    !bytes.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)
  )
    throw Error("Invalid Store SHA-256");
  return Buffer.from(bytes);
}
const hash = (bytes) => createHash("sha256").update(bytes).digest();
function verifyModel(entry, bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (
    view.getUint32(4, true) !== 2 ||
    view.getUint32(8, true) !== bytes.length ||
    view.getUint32(16, true) !== 0x4e4f534a
  )
    throw Error("Invalid GLB");
  const doc = JSON.parse(
    new TextDecoder().decode(bytes.subarray(20, 20 + view.getUint32(12, true))),
  );
  const dependencies = new Set(entry.dependencies);
  for (const resource of [...(doc.buffers || []), ...(doc.images || [])]) {
    if (resource.uri === undefined) continue;
    if (
      !/^[a-zA-Z0-9_-]+\/[a-zA-Z0-9_-]+\.png$/.test(resource.uri) ||
      !dependencies.has(
        entry.path.slice(0, entry.path.lastIndexOf("/") + 1) + resource.uri,
      )
    )
      throw Error("Unlisted Store dependency");
  }
  const clips = (doc.animations || []).map((a) => a.name);
  if (entry.clips?.some((name) => !clips.includes(name)))
    throw Error("Missing Store clip");
  if (entry.role === "player" && !doc.skins?.length)
    throw Error("Missing Store rig");
}

// The archive is a maintainer-reviewed public CC0 snapshot. Nothing from a
// provider message or an arbitrary Store ZIP can be unpacked in a project.
export async function publishStore(output, archive) {
  archive ??= await readFile(
    new URL("../assets/quest/store.zip", import.meta.url),
  );
  if (
    index.version !== 1 ||
    archive.length > 32 * 1024 * 1024 ||
    !hash(archive).equals(digest(index.archiveSHA256))
  )
    throw Error("Unverified Store snapshot");
  const approved = new Map(),
    paths = new Map();
  const signatures = { glb: "glTF", png: "\u0089PNG", wav: "RIFF" };
  for (const e of index.assets) {
    const ext = e.path.split(".").pop();
    const key = digest(e.sha256).toString("hex") + "." + ext;
    const path = e.path.toLowerCase();
    if (
      e.license !== "CC0-1.0" ||
      !/^[a-f0-9-]{36}$/.test(e.storeID) ||
      !Object.hasOwn(signatures, ext) ||
      !/^Assets\/(?:[A-Za-z0-9_-]+\/)+[A-Za-z0-9_-]+\.[a-z]+$/.test(e.path) ||
      (paths.has(path) && paths.get(path) !== key) ||
      e.size <= 0 ||
      e.size > 16 * 1024 * 1024
    )
      throw Error("Invalid Store entry");
    approved.set(key, e);
    paths.set(path, key);
  }
  let total = 0;
  const seen = new Set();
  const files = unzipSync(archive, {
    filter: ({ name, originalSize }) => {
      const e = approved.get(name);
      if (
        !e ||
        seen.has(name) ||
        originalSize !== e.size ||
        (total += originalSize) > 64 * 1024 * 1024
      )
        throw Error("Unexpected Store member");
      seen.add(name);
      return true;
    },
  });
  for (const [name, e] of approved) {
    const data = files[name],
      ext = name.split(".").pop();
    if (
      !data ||
      data.length !== e.size ||
      !hash(data).equals(digest(e.sha256)) ||
      String.fromCharCode(...data.slice(0, 4)) !== signatures[ext]
    )
      throw Error("Corrupt Store member: " + name);
    if (e.dependencies?.some((p) => !paths.has(p.toLowerCase())))
      throw Error("Incomplete Store model");
    if (ext === "glb") verifyModel(e, data);
  }
  await mkdir(join(output, "store"), { recursive: true });
  await Promise.all(
    Object.entries(files).map(([name, data]) =>
      writeFile(join(output, "store", name), data),
    ),
  );
}
