import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { runnable, scene, validate } from "../src/documents.js";
import { normalizeScene } from "../src/authoring-validation.js";
import { ModelThumbnails, modelScene } from "../src/model-thumbnails.js";
import { previewConfig } from "../src/preview.js";

const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
const wait = (ms = 30) => new Promise((resolve) => setTimeout(resolve, ms));

test("a thumbnail scene holds only the model, a camera and light", () => {
  const { snapshot, entityID } = modelScene("Assets/Models/Hero.glb", "Z2xi");
  validate(snapshot);
  const value = scene(runnable(snapshot));
  assert.equal(value.entities.length, 3);
  const model = value.entities.find((e) => e.id === entityID);
  assert.equal(
    model.components["AdaScene.Model3DSource"].source,
    "@res://Models/Hero.glb",
  );
  normalizeScene(snapshot, contract, []);
});

function fake({ fail = () => false } = {}) {
  const log = [];
  let players = 0;
  const create = () => {
    const id = ++players;
    return {
      async load(snapshot, config) {
        const model = snapshot.files.at(-1);
        log.push(["load", id, model.path, config.previewURL]);
        if (fail(model.path)) throw new Error("bad model");
        await wait(5);
      },
      async message(type, payload) {
        log.push([type, id, payload.action ?? ""]);
        return type === "capture" ? `data:image/jpeg;base64,${id}` : {};
      },
      async geometry() {
        log.push(["geometry", id]);
      },
      stop() {
        log.push(["stop", id]);
      },
    };
  };
  return { create, log, players: () => players };
}

test("models render one at a time and are cached by content", async () => {
  const player = fake();
  const thumbnails = new ModelThumbnails(player.create, {
    idle: 10,
    settle: 0,
  });
  const [first, second] = await Promise.all([
    thumbnails.render("Assets/a.glb", "AAAA"),
    thumbnails.render("Assets/b.glb", "BBBB"),
  ]);
  assert.equal(first, second);
  // The camera is framed again once the model's size is known.
  const one = ["load", "editor", "geometry", "editor", "capture"];
  assert.deepEqual(
    player.log.map(([type]) => type),
    [...one, ...one],
  );
  assert.equal(player.log[1][2], "focus");
  assert.equal(player.log[3][2], "focus");
  await thumbnails.render("Assets/copy-of-a.glb", "AAAA");
  assert.equal(player.log.length, 10);
  await wait();
  assert.deepEqual(player.log.at(-1), ["stop", 1]);
});

test("repository thumbnails use the repository runtime and honor its gate", async () => {
  const player = fake();
  const config = { previewURL: "https://studio.example/player" };
  const runtime = { previewURL: "https://repo.example/player", enabled: false };
  const thumbnails = new ModelThumbnails(player.create, {
    config: () => previewConfig(config, { runtime }),
    idle: 10,
    settle: 0,
  });

  await assert.rejects(
    thumbnails.render("Assets/a.glb", "AAAA"),
    /not enabled/,
  );
  assert.equal(player.players(), 0);
  runtime.enabled = true;
  await thumbnails.render("Assets/a.glb", "AAAA");
  assert.deepEqual(player.log[0], [
    "load",
    1,
    "Assets/a.glb",
    runtime.previewURL,
  ]);
});

test("queued thumbnail requests use their own Player URL", async () => {
  const player = fake();
  const firstURL = "https://first.example/player";
  const secondURL = "https://second.example/player";
  let previewURL = firstURL;
  const thumbnails = new ModelThumbnails(player.create, {
    config: () => ({ previewURL }),
    idle: 10,
    settle: 0,
  });

  const first = thumbnails.render("Assets/a.glb", "AAAA");
  previewURL = secondURL;
  const second = thumbnails.render("Assets/a.glb", "AAAA");

  assert.notEqual(await first, await second);
  assert.deepEqual(
    player.log.filter(([type]) => type === "load"),
    [
      ["load", 1, "Assets/a.glb", firstURL],
      ["load", 2, "Assets/a.glb", secondURL],
    ],
  );
});

test("a model that cannot render does not block the next one", async () => {
  const player = fake({ fail: (path) => path.endsWith("broken.glb") });
  const thumbnails = new ModelThumbnails(player.create, {
    idle: 10,
    settle: 0,
  });
  const broken = thumbnails.render("Assets/broken.glb", "CCCC");
  const good = thumbnails.render("Assets/good.glb", "DDDD");
  await assert.rejects(broken);
  await good;
  assert.equal(player.players(), 2);
  // A failure is not remembered: the same model is tried again.
  await assert.rejects(thumbnails.render("Assets/broken.glb", "CCCC"));
  assert.equal(
    player.log.filter(
      ([type, , path]) => type === "load" && path === "Assets/broken.glb",
    ).length,
    2,
  );
});

test("renders nobody waits for any more are skipped", async () => {
  const player = fake();
  const thumbnails = new ModelThumbnails(player.create, {
    idle: 10,
    settle: 0,
  });
  const gone = new AbortController();
  const first = thumbnails.render("Assets/a.glb", "AAAA");
  const skipped = thumbnails.render("Assets/b.glb", "BBBB", gone.signal);
  gone.abort();
  await first;
  await assert.rejects(skipped);
  assert.equal(player.log.filter(([type]) => type === "load").length, 1);
  // Asking again later renders it.
  await thumbnails.render("Assets/b.glb", "BBBB");
  assert.equal(player.log.filter(([type]) => type === "load").length, 2);
});

test("a model outside Assets is refused without starting a Player", async () => {
  const player = fake();
  const thumbnails = new ModelThumbnails(player.create, { settle: 0 });
  await assert.rejects(thumbnails.render("Docs/a.glb", "AAAA"));
  assert.equal(player.players(), 0);
});
