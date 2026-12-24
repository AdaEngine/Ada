import assert from "node:assert/strict";
import test from "node:test";
import { starterAssets } from "../scripts/starter-assets.mjs";
import { file, scene, template } from "../src/documents.js";

const meshKey = "AdaScene.Mesh3DComponent";
test("Starter floor, suit and shadow range work together", async () => {
  const snapshot = template(3, "Starter", {
    starterAssets: await starterAssets(),
  });
  const { entities } = scene(snapshot);
  const component = (key) =>
    entities.find((e) => e.components[key]).components[key];
  const ground = entities.find((e) => e.name === "Ground").components;
  assert.deepEqual(
    ground["AdaTransform.Transform"].scale,
    [104, 0.25, 104],
    "Starter floor must span 104 units",
  );
  assert.equal(entities.filter((e) => e.components[meshKey]).length, 1);
  assert.deepEqual(ground[meshKey].textureRepeat, [13, 13]);
  assert.equal(
    ground[meshKey].baseColorTexture,
    "@res://Textures/Kenney/Light/texture_02.png",
  );
  assert.ok(file(snapshot, "Assets/Textures/Kenney/Light/texture_02.png"));
  assert.equal(
    component("AdaScene.DirectionalLightComponent").shadowDistance,
    96,
  );
  assert.deepEqual(component("AdaRender.Environment3D").shadows, {
    cascadeCount: 3,
    resolution: 1024,
  });
  const data = (path) => Buffer.from(file(snapshot, path).data, "base64");
  assert.match(
    data("Sources/ThirdPerson.ada").toString(),
    /groundHalfSize = 52\.0/,
  );
  const model = data("Assets/Characters/Mannequin.glb");
  const gltf = JSON.parse(
    model.toString("utf8", 20, 20 + model.readUInt32LE(12)),
  );
  const mat = (name) =>
    gltf.materials.find((m) => m.name === name).pbrMetallicRoughness;
  assert.deepEqual(mat("M_Main").baseColorFactor, [0.86, 0.9, 0.96, 1]);
  assert.equal(mat("M_Main").metallicFactor, 0.68);
  assert.equal(mat("M_Main").roughnessFactor, 0.32);
  assert.deepEqual(mat("M_Joints").baseColorFactor, [0.009, 0.011, 0.015, 1]);
  assert.equal(mat("M_Joints").metallicFactor, 0);
  assert.equal(mat("M_Joints").roughnessFactor, 0.76);
  assert.equal(gltf.animations.length, 4);
});
import { readFile } from "node:fs/promises";
import { Document, exportZIP, importZIP } from "../src/documents.js";
import { normalizeScene } from "../src/authoring-validation.js";
import { texturePath, loadPrototype } from "../src/prototype-textures.js";
test("the library rejects truncated PNGs and respects Player resource paths", async () => {
  const truncated = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]);
  await assert.rejects(
    loadPrototype(
      "Orange",
      "06",
      async (url) =>
        new Response(url.pathname.endsWith(".png") ? truncated : "CC0"),
    ),
    "Reject a truncated texture",
  );
  assert.equal(texturePath("@res://.hidden/a.png"), null);
  assert.equal(texturePath("@res://dir /a.png"), null);
  assert.equal(texturePath("@res://" + "a".repeat(210) + ".png"), null);
  assert.equal(texturePath("@res://A.PNG"), "Assets/A.PNG");
});
const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
test("primitive texture paths and repeats survive validation and reject invalid input", () => {
  const doc = new Document(template(3));
  const path = "Assets/Textures/Kenney/Light/texture_02.png";
  doc.edit((s) => s.files.push({ path, data: "YQ==" }));
  const edit = (changes) =>
    doc.scene((s) =>
      Object.assign(
        s.entities.find((e) => e.components[meshKey]).components[meshKey],
        changes,
      ),
    );
  edit({
    baseColorTexture: "@res://Textures/Kenney/Light/texture_02.png",
    textureRepeat: [3, 2],
  });
  const check = () => normalizeScene(doc.snapshot, contract);
  assert.doesNotThrow(check, "Mesh texture fields must round-trip");
  for (const bad of [[-1, 2], [0, 2], [2], [1, 1, 1], [2, 1025], ["2", 1]]) {
    edit({ textureRepeat: bad });
    assert.throws(check);
  }
  for (const source of [
    "https://example.org/a.png",
    "@res://../bad.png",
    "@res://missing.png",
  ]) {
    edit({ baseColorTexture: source, textureRepeat: [1, 1] });
    assert.throws(check);
  }
});
test("all patterns are portable, deduplicated and applied in one undoable edit", async () => {
  const { patterns, colors, loadPrototype, applyPrototype, prototypeChoice } =
    await import("../src/prototype-textures.js");
  const doc = new Document(template(3));
  const [a, b] = scene(doc.snapshot).entities.filter(
    (e) => e.components[meshKey],
  );
  const read = async (url) =>
    new Response(
      await readFile(
        new URL(
          "../assets/kenney-prototype/" +
            url.pathname.split("/kenney-prototype/")[1],
          import.meta.url,
        ),
      ),
    );
  assert.equal(patterns.length, 13);
  assert.equal(colors.length, 6);
  for (const color of colors)
    for (const pattern of patterns) {
      const asset = await loadPrototype(color, pattern, read);
      assert.ok(asset.image.startsWith("iVBOR"));
    }
  await assert.rejects(loadPrototype("../", "06", read));
  await assert.rejects(
    loadPrototype("Orange", "06", async () => new Response("bad")),
  );
  const asset = await loadPrototype("Orange", "06", read);
  const path = "Assets/Textures/Kenney/Orange/texture_06.png";
  doc.edit((s) => s.files.push({ path, data: "YQ==" }));
  const before = doc.snapshot;
  const assign = (entity, asset, repeat) =>
    doc.edit((s) => applyPrototype(s, entity.id, asset, repeat));
  assign(a, asset, [4, 6]);
  assert.equal(file(doc.snapshot, path).data, "YQ==");
  doc.undo();
  assert.deepEqual(doc.snapshot.files, before.files);
  doc.redo();
  doc.edit((s) => {
    s.files = s.files.filter((f) => f.path !== path);
  });
  assign(b, asset, [2, 3]);
  const saved = importZIP(exportZIP(doc.snapshot));
  assert.equal(saved.files.filter((f) => f.data === asset.image).length, 1);
  assert.ok(file(saved, "Docs/Kenney-Prototype.txt"));
  const get = (s, e) =>
    scene(s).entities.find((x) => x.id === e.id).components[meshKey];
  const mesh = get(saved, a);
  assert.deepEqual(prototypeChoice(mesh.baseColorTexture), {
    color: "Orange",
    pattern: "06",
  });
  assert.deepEqual(mesh.textureRepeat, [4, 6]);
  assert.deepEqual(get(saved, b).textureRepeat, [2, 3]);
  assert.doesNotThrow(() => normalizeScene(saved, contract));
  assign(a, null);
  assert.deepEqual(get(doc.snapshot, a), a.components[meshKey]);
  const last = doc.snapshot;
  assert.throws(() => assign(b, asset, [0, 3]));
  assert.equal(doc.snapshot, last);
});
