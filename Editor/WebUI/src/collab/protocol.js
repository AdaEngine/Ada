// Messages of an editor collaboration session. Everything received from another
// participant is untrusted and passes through this module.
import { runnable, validPath } from "../documents.js";
import { parseSceneValue, stringifySceneValue } from "../scene-codec.js";
import { base64, bytes, decode, encode, encoder } from "../platform.js";
import { LocalizedError } from "../localization.js";

/** Base64 characters per file chunk: 96 KiB of source bytes, so the relay frame
 * stays below its 256 KiB limit after both encodings. */
export const CHUNK = 131072;
const MESSAGE_LIMIT = 256 * 1024;
const FILE_LIMIT = 16 * 1024 * 1024;
const PROJECT_LIMIT = 64 * 1024 * 1024;
const COUNT_LIMIT = 512;

const invalid = () => new LocalizedError("The session sent invalid data");

/** First byte of a file chunk: header length, JSON header, then the file's own
 * bytes. JSON messages start with "{". */
const BINARY = 1;

export function encodeMessage(message) {
  if (message.type !== "snapshot.chunk")
    return encoder.encode(JSON.stringify({ v: 1, ...message }));
  const { data, ...header } = message;
  const head = encoder.encode(JSON.stringify({ v: 1, ...header }));
  const body = bytes(data);
  const frame = new Uint8Array(5 + head.length + body.length);
  frame[0] = BINARY;
  new DataView(frame.buffer).setUint32(1, head.length);
  frame.set(head, 5);
  frame.set(body, 5 + head.length);
  return frame;
}

export function decodeMessage(data) {
  if (data.byteLength > MESSAGE_LIMIT) return null;
  try {
    let head = data;
    let body = null;
    if (data[0] === BINARY) {
      const length = new DataView(data.buffer, data.byteOffset).getUint32(1);
      if (length > data.byteLength - 5) return null;
      head = data.subarray(5, 5 + length);
      body = data.subarray(5 + length);
    }
    const value = JSON.parse(new TextDecoder().decode(head));
    if (value?.v !== 1 || typeof value.type !== "string") return null;
    // Only chunks are binary, and a chunk is only binary.
    if ((body !== null) !== (value.type === "snapshot.chunk")) return null;
    return body === null ? value : { ...value, data: base64(body) };
  } catch {
    return null;
  }
}

export function normalizeCode(text) {
  const code = String(text).replace(/[\s-]/g, "").toUpperCase();
  return /^[A-HJ-NP-Z2-9]{8}$/.test(code) ? code : null;
}

export function cleanName(name) {
  if (typeof name !== "string") return null;
  const text = Array.from(
    name.replace(/[\u0000-\u001f\u007f‎‏‪-‮⁦-⁩]/g, "").trim(),
  )
    .slice(0, 64)
    .join("");
  return text || null;
}

/** The portable project without chat, provider settings or editor state. */
export function sharedSnapshot(snapshot) {
  const copy = runnable(snapshot);
  // Files attached to the assistant chat are part of that chat.
  const shared = copy.files.filter(
    (entry) => !/^docs\/attachments\//i.test(entry.path),
  );
  const files = shared.map((entry) => {
    if (!/\.ascn$/i.test(entry.path)) return entry;
    let value;
    try {
      value = parseSceneValue(decode(entry.data));
    } catch {
      throw new LocalizedError("Invalid file: {0}", entry.path);
    }
    if (!value || value.editor === undefined) return entry;
    delete value.editor;
    return { path: entry.path, data: encode(stringifySceneValue(value, 2)) };
  });
  return { formatVersion: 1, title: copy.title, files };
}

async function sha256(data) {
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest), (b) =>
    b.toString(16).padStart(2, "0"),
  ).join("");
}

export function describeFiles(files) {
  return Promise.all(
    files.map(async (file) => {
      const data = bytes(file.data);
      return { path: file.path, size: data.length, sha256: await sha256(data) };
    }),
  );
}

const encodedLength = (size) => 4 * Math.ceil(size / 3);
const chunkCount = (size) =>
  Math.max(1, Math.ceil(encodedLength(size) / CHUNK));

export function fileChunks(file, revision) {
  const count = Math.max(1, Math.ceil(file.data.length / CHUNK));
  return Array.from({ length: count }, (_, index) => ({
    type: "snapshot.chunk",
    revision,
    path: file.path,
    index,
    data: file.data.slice(index * CHUNK, (index + 1) * CHUNK),
  }));
}

/** Collects one revision. Completion is by chunk count, not message order. */
export class SnapshotAssembler {
  constructor({ revision, files, removed }) {
    if (
      !Number.isSafeInteger(revision) ||
      !Array.isArray(files) ||
      !Array.isArray(removed) ||
      files.length > COUNT_LIMIT ||
      removed.length > COUNT_LIMIT ||
      !removed.every(validPath)
    )
      throw invalid();
    this.revision = revision;
    this.removed = removed;
    this.files = new Map();
    this.total = 0;
    this.received = 0;
    this.missing = 0;
    const names = new Set();
    for (const meta of files) {
      if (
        !validPath(meta?.path) ||
        names.has(meta.path.toLowerCase()) ||
        !Number.isSafeInteger(meta.size) ||
        meta.size < 0 ||
        meta.size > FILE_LIMIT ||
        typeof meta.sha256 !== "string"
      )
        throw invalid();
      names.add(meta.path.toLowerCase());
      this.total += meta.size;
      if (this.total > PROJECT_LIMIT) throw invalid();
      const count = chunkCount(meta.size);
      this.missing += count;
      this.files.set(meta.path, {
        size: meta.size,
        sha256: meta.sha256,
        chunks: new Array(count),
      });
    }
  }
  add({ revision, path, index, data }) {
    const file = this.files.get(path);
    if (
      revision !== this.revision ||
      !file ||
      !Number.isInteger(index) ||
      index < 0 ||
      index >= file.chunks.length ||
      file.chunks[index] !== undefined ||
      typeof data !== "string" ||
      data.length !== Math.min(CHUNK, encodedLength(file.size) - index * CHUNK)
    )
      throw invalid();
    file.chunks[index] = data;
    this.missing--;
    this.received = Math.min(this.total, this.received + (data.length / 4) * 3);
  }
  get complete() {
    return this.missing === 0;
  }
  async finish(base) {
    if (!this.complete) throw invalid();
    const next = new Map(base.map((file) => [file.path, file]));
    for (const path of this.removed) next.delete(path);
    for (const [path, file] of this.files) {
      const data = file.chunks.join("");
      const raw = bytes(data);
      if (raw.length !== file.size || (await sha256(raw)) !== file.sha256)
        throw invalid();
      next.set(path, { path, data });
    }
    return [...next.values()];
  }
}

const vector = (value, length) =>
  Array.isArray(value) &&
  value.length === length &&
  value.every((n) => Number.isFinite(n) && Math.abs(n) < 1_000_000);

/** Returns a copy with only known fields, or null. */
export function validPresence(value) {
  const camera = value?.camera;
  if (
    typeof value?.scene !== "string" ||
    !/^[a-zA-Z0-9_./-]{1,512}$/.test(value.scene) ||
    !vector(camera?.position, 3) ||
    !vector(camera?.rotation, 4) ||
    !camera.rotation.some((n) => n !== 0) ||
    (camera.zoom !== undefined &&
      !(
        Number.isFinite(camera.zoom) &&
        camera.zoom > 0 &&
        camera.zoom <= 10000
      )) ||
    !(
      value.selected === null ||
      (typeof value.selected === "string" && value.selected.length <= 128)
    ) ||
    typeof value.playing !== "boolean" ||
    !Number.isSafeInteger(value.sequence) ||
    value.sequence < 0
  )
    return null;
  return {
    scene: value.scene,
    camera: {
      position: [...camera.position],
      rotation: [...camera.rotation],
      ...(camera.zoom === undefined ? {} : { zoom: camera.zoom }),
    },
    selected: value.selected,
    playing: value.playing,
    sequence: value.sequence,
  };
}
