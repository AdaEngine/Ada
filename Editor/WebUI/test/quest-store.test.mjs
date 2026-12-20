import assert from "node:assert/strict";
import { test } from "node:test";
import { readFile, mkdtemp } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { adventureGuide, inspectAdventure } from "../src/quest.js";
import {
  template,
  file,
  scene,
  exportZIP,
  importZIP,
} from "../src/documents.js";
import { starterAssets } from "../scripts/starter-assets.mjs";
import { decode } from "../src/platform.js";
import { composeAdventure } from "../src/quest-scene.js";
const inspect = (id) =>
  inspectAdventure({ document: { contentGeneration: 0 }, generation: 0 }, id);
const id = "quest3d/collect/forest/5/line/ru";
const fixtures = [
  "collect/forest",
  "collect/ice",
  "parkour/lava",
  "parkour/roofs",
  "escape/ruins",
  "escape/station",
];
test("the first 3D turn selects real Store roles before generating any missing media", () => {
  assert.match(adventureGuide(true), /Ada Asset Store/);
  const read = inspect(id);
  assert.ok(
    read.store.assets.some(
      (x) => x.role === "player" && x.title.includes("archer"),
    ),
  );
  assert.ok(read.store.assets.some((x) => x.role === "tree"));
  assert.ok(read.store.gaps.includes("score"));
  assert.ok(!JSON.stringify(read.store).includes("base64"));
});
test("ordinary authoring can discover an explicit role selection without importing a game", () => {
  assert.match(adventureGuide(false), /store3d/);
  const read = inspect("store3d/station/player,key");
  assert.deepEqual(
    read.store.assets.map((a) => a.role),
    ["player", "key"],
  );
  assert.throws(() => inspect("store3d/station/../../secret"));
});
test("one HUD brief reuses available icons across settings and generates only gaps", () => {
  const roles =
    "hud_leaderboard,hud_target,hud_fast_forward,hud_pause,hud_audio_on,hud_audio_off,hud_return,hud_trophy,hud_slingshot,hud_phase_jump";
  for (const world of ["station", "forest"]) {
    const { store } = inspect("store3d/" + world + "/" + roles);
    assert.deepEqual(store.gaps, ["hud_slingshot", "hud_phase_jump"]);
    assert.equal(new Set(store.assets.map((a) => a.path)).size, 8);
    assert.ok(store.assets.every((a) => a.path.endsWith(".png")));
  }
});
test("untrusted archives are rejected before files enter the build", async () => {
  assert.ok(inspect(id).store);
  const { publishStore } = await import("../scripts/store-pack.mjs");
  const dir = await mkdtemp(join(tmpdir(), "quest-store-"));
  const bad = await readFile(
    new URL("../assets/quest/store.zip", import.meta.url),
  );
  bad[100] ^= 1;
  await assert.rejects(publishStore(dir, bad));
});
test("a real selection survives export with verified media, credits, dependencies and silent mode", async () => {
  assert.ok(inspect(id).store);
  const { publishStore } = await import("../scripts/store-pack.mjs");
  const { loadPack } = await import("../src/quest-store.js");
  const dir = await mkdtemp(join(tmpdir(), "quest-store-"));
  await publishStore(dir);
  const fetchFile = async (url) => new Response(await readFile(join(dir, url)));
  const starter = template(3, "Adventure", {
    starterAssets: await starterAssets(),
  });
  const read = async (n) =>
    readFile(new URL("../assets/quest/" + n, import.meta.url), "utf8");
  const resources = {
    adventure: await read("Adventure.ada"),
    feedback: await read("Feedback.ada"),
    labels: JSON.parse(await read("labels.json")),
  };
  for (const pair of [...fixtures, "silent"]) {
    const silent = pair === "silent";
    const variant = silent
      ? id + "+silent"
      : "quest3d/" +
        pair +
        "/4/curve/en" +
        (pair === "escape/station" ? "+key" : "");
    const { recipe } = inspect(variant);
    const pack = await loadPack(
      recipe,
      new AbortController().signal,
      fetchFile,
    );
    const project = structuredClone(starter);
    composeAdventure(project, recipe, resources, pack);
    const saved = importZIP(exportZIP(project)),
      entities = scene(saved).entities;
    const record = JSON.parse(decode(file(saved, "Docs/Store.json.txt").data));
    const hud = decode(file(saved, "Assets/UI/Quest.ui").data);
    const used = JSON.stringify(entities) + hud;
    assert.ok(record.assets.length >= 4, pair);
    for (const entry of record.assets) {
      assert.equal(entry.license, "CC0-1.0");
      assert.ok(file(saved, entry.path), entry.path);
      assert.ok(
        used.includes(entry.path.slice(7)) ||
          record.assets.some((a) => a.dependencies?.includes(entry.path)),
        entry.path,
      );
    }
    assert.ok(
      entities.filter((e) => e.components["AdaScene.Model3DSource"]).length > 3,
    );
    assert.match(hud, /\.png/);
    assert.ok(!file(saved, "Assets/Characters/Mannequin.glb"));
    if (silent)
      assert.ok(!saved.files.some((f) => /\.(ogg|wav)$/.test(f.path)));
    else assert.ok(record.assets.some((a) => a.role === "contact"));
    if (pair === "escape/station")
      assert.ok(record.assets.some((a) => a.role === "score"));
  }
  const selected = inspect(id).recipe;
  const bad = await loadPack(
    selected,
    new AbortController().signal,
    async () => new Response("bad"),
  );
  assert.ok(!bad.assets.length && bad.failures.length);
  await assert.rejects(
    loadPack(
      { ...selected, storeOnly: true },
      new AbortController().signal,
      async () => new Response("bad"),
    ),
  );
  await assert.rejects(loadPack(selected, AbortSignal.abort(), fetchFile));
});
