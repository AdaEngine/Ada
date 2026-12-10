// Runs the shared accept and refuse vectors against the browser implementation.
// The native editor reads the same file (EditorSessionVectorTests.swift), so a
// change that makes one side accept what the other refuses fails a test.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  SnapshotAssembler,
  cleanName,
  decodeMessage,
  validPresence,
} from "../src/collab/protocol.js";
import { validPath } from "../src/documents.js";

const vectors = JSON.parse(
  readFileSync(
    new URL(
      "../../Tests/Fixtures/SessionProtocol/vectors.json",
      import.meta.url,
    ),
    "utf8",
  ),
);

/** A string, or {parts: [text | {unit, count}]}, anywhere in a value. */
function expand(value) {
  if (Array.isArray(value)) return value.map(expand);
  if (value && typeof value === "object") {
    if (Array.isArray(value.parts))
      return value.parts
        .map((part) =>
          typeof part === "string" ? part : part.unit.repeat(part.count),
        )
        .join("");
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, expand(item)]),
    );
  }
  return value;
}

const bytesOf = (text) => new TextEncoder().encode(text);

function frame(entry) {
  if (entry.text !== undefined) return bytesOf(entry.text);
  if (entry.padTo !== undefined) {
    const head = JSON.stringify({ ...entry.json, pad: "" });
    const padding = entry.padTo - bytesOf(head).length;
    return bytesOf(JSON.stringify({ ...entry.json, pad: "x".repeat(padding) }));
  }
  if (entry.json !== undefined) return bytesOf(JSON.stringify(entry.json));
  const { header, body, headerLength, truncateTo } = entry.binary;
  if (truncateTo !== undefined)
    return new Uint8Array([1, 0, 0].slice(0, truncateTo));
  const head = bytesOf(JSON.stringify(header));
  const content = bytesOf(body);
  const out = new Uint8Array(5 + head.length + content.length);
  out[0] = 1;
  new DataView(out.buffer).setUint32(1, headerLength ?? head.length);
  out.set(head, 5);
  out.set(content, 5 + head.length);
  return out;
}

function snapshot(entry) {
  if (entry.raw !== undefined) return JSON.parse(entry.raw);
  const files =
    entry.fileCount === undefined
      ? (entry.files ?? [])
      : Array.from({ length: entry.fileCount }, (_, i) => ({
          path: `Sources/f${i}.ada`,
          size: 1,
          sha256: "00",
        }));
  const removed =
    entry.removedCount === undefined
      ? (entry.removed ?? [])
      : Array.from(
          { length: entry.removedCount },
          (_, i) => `Sources/r${i}.ada`,
        );
  return { revision: entry.revision, files, removed };
}

test("the native result is never looser than the browser result", () => {
  for (const group of ["paths", "presence", "snapshots"])
    for (const entry of vectors[group])
      if (entry.native === true)
        assert.equal(
          entry.valid,
          true,
          `${group}: ${entry.name ?? entry.path}`,
        );
});

test("path vectors", () => {
  for (const entry of vectors.paths) {
    const path = expand(entry.path);
    assert.equal(
      validPath(path),
      entry.valid,
      `${JSON.stringify(path).slice(0, 80)} (${entry.why ?? ""})`,
    );
  }
});

test("name vectors", () => {
  for (const entry of vectors.names)
    assert.equal(
      cleanName(expand(entry.input)),
      expand(entry.expected),
      entry.why ?? JSON.stringify(entry.input).slice(0, 60),
    );
});

test("presence vectors", () => {
  for (const entry of vectors.presence) {
    const value =
      entry.raw !== undefined ? JSON.parse(entry.raw) : expand(entry.value);
    assert.equal(validPresence(value) !== null, entry.valid, entry.name);
  }
});

test("frame vectors", () => {
  for (const entry of vectors.frames)
    assert.equal(
      decodeMessage(frame(expand(entry))) !== null,
      entry.valid,
      entry.name,
    );
});

test("snapshot vectors", () => {
  for (const entry of vectors.snapshots) {
    let accepted = true;
    try {
      new SnapshotAssembler(expand(snapshot(entry)));
    } catch {
      accepted = false;
    }
    assert.equal(accepted, entry.valid, entry.name);
  }
});
