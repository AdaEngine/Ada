import test from "node:test";
import assert from "node:assert/strict";
import { template, textFile } from "../src/documents.js";
import {
  clampDockHeight,
  contentKey,
  excerpt,
  fileKind,
  folderTree,
  folderContents,
  readDockState,
  waveform,
} from "../src/project-files.js";

const snapshot = () => {
  const value = template(3);
  value.files.push(
    textFile("Assets/Models/Hero.glb", "glb"),
    textFile("Docs/Plan.md", "# Plan"),
    textFile("README.md", "read me"),
    textFile(".ada/skills/ui/SKILL.md", "skill"),
  );
  return value;
};

test("every project file is reachable through the folder tree", () => {
  const value = snapshot();
  const walk = (folder) => [
    ...folderContents(value.files, folder).files.map((f) => f.path),
    ...folderContents(value.files, folder).folders.flatMap((f) => walk(f.path)),
  ];
  assert.deepEqual(walk("").sort(), value.files.map((f) => f.path).sort());
  const root = folderContents(value.files, "");
  assert.deepEqual(
    root.folders.map((f) => f.name),
    [".ada", "Assets", "Docs", "Sources"],
  );
  assert.deepEqual(
    root.files.map((f) => f.path),
    ["README.md"],
  );
  assert.equal(root.folders.find((f) => f.name === ".ada").count, 2);
  const names = folderTree(value.files).map((f) => [f.path, f.depth]);
  assert.ok(
    names.some(([path, depth]) => path === "Assets/Models" && depth === 1),
  );
});

test("search matches file names in every folder", () => {
  const found = folderContents(snapshot().files, "Docs", "hero");
  assert.deepEqual(
    found.files.map((f) => f.path),
    ["Assets/Models/Hero.glb"],
  );
  assert.equal(found.folders.length, 0);
});

test("file kinds decide how a file previews and opens", () => {
  const kinds = {
    "Assets/Scenes/Main.ascn": "scene",
    "Assets/a.PNG": "image",
    "Assets/a.jpeg": "image",
    "Assets/a.wav": "audio",
    "Assets/a.ogg": "audio",
    "Assets/a.glb": "model",
    "Assets/a.vox": "model",
    "Sources/Game.ada": "text",
    "Assets/a.tilemap": "text",
    ".ada/project.json": "text",
    "Assets/a.bin": "binary",
  };
  for (const [path, kind] of Object.entries(kinds))
    assert.equal(fileKind(path), kind, path);
});

test("a text excerpt reads only the beginning of a file", () => {
  const long = textFile(
    "Sources/a.ada",
    Array.from({ length: 500 }, (_, i) => `строка ${i}`).join("\n"),
  );
  const lines = excerpt(long.data).split("\n");
  assert.equal(lines.length, 6);
  assert.equal(lines[0], "строка 0");
  assert.equal(lines.join("").includes("�"), false);
});

test("a waveform is normalized to its loudest sample", () => {
  const samples = new Float32Array(100);
  samples[10] = 0.5;
  samples[60] = -0.25;
  assert.deepEqual(waveform(samples, 4), [1, 0, 0.5, 0]);
  assert.deepEqual(waveform(new Float32Array(8), 2), [0, 0]);
});

test("the dock restores its tab, height and folder for the session", () => {
  assert.deepEqual(readDockState(null), {
    open: false,
    tab: "project",
    height: 288,
    folder: "Assets",
    layout: "grid",
  });
  const stored = JSON.stringify({
    open: true,
    tab: "console",
    height: 320,
    folder: "Sources",
    layout: "list",
  });
  assert.equal(readDockState(stored).height, 320);
  assert.equal(readDockState(stored).tab, "console");
  assert.equal(readDockState("{broken").tab, "project");
  assert.equal(readDockState('{"tab":"x","height":"tall"}').height, 288);
});

test("the dock height stays usable in any window", () => {
  assert.equal(clampDockHeight(20, 900), 160);
  assert.equal(clampDockHeight(2000, 900), 630);
  assert.equal(clampDockHeight(300, 900), 300);
});

test("content keys tell files apart without holding their data", () => {
  const big = "A".repeat(2_000_000);
  assert.equal(contentKey(big), contentKey("A".repeat(2_000_000)));
  assert.notEqual(contentKey(big), contentKey(big.slice(1) + "B"));
  assert.ok(contentKey(big).length < 40);
});
