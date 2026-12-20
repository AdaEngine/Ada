import assert from "node:assert/strict";
import { test } from "node:test";
import { mkdtemp, readFile, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { publishStore } from "../scripts/store-pack.mjs";
import { agentResources } from "../scripts/agent-resources.mjs";
import { starterAssets } from "../scripts/starter-assets.mjs";
import { Studio } from "../src/studio.js";
import { runAgent } from "../src/agent.js";
import {
  Document,
  file,
  scene,
  metadata,
  exportZIP,
  importZIP,
} from "../src/documents.js";
import { decode } from "../src/platform.js";
import { checkAdventure, inspectAdventure } from "../src/quest.js";

const dir = await mkdtemp(join(tmpdir(), "ada-quest-"));
await agentResources(dir);
const catalog = JSON.parse(await readFile(join(dir, "agent-resources.json")));
await publishStore(dir);
const media = new Map();
for (const name of await readdir(join(dir, "store")))
  media.set("./store/" + name, await readFile(join(dir, "store", name)));
await rm(dir, { recursive: true });
const starter = await starterAssets();

test("movement evidence survives the 40-line Player log rolling over without accepting an old marker", async () => {
  const document = { contentGeneration: 1 };
  const before = [
    "quest:move 0.01",
    ...Array.from({ length: 39 }, (_, i) => "old " + i),
  ];
  for (const [next, expected] of [
    [["quest:move 0.01"], true],
    [[], false],
    [["idle"], false],
  ]) {
    let input = false;
    const studio = {
      document,
      runTool: async (name) => {
        if (name === "editor_play_input") input = true;
        const logs = input ? before.concat(next).slice(-40) : before;
        return { currentFrame: true, valid: true, diagnostics: [], logs };
      },
    };
    const check = await checkAdventure(
      studio,
      { document },
      new AbortController().signal,
    );
    assert.equal(check.moved, expected);
  }
});

// Simulate the Player boundary only. The real browser must independently compile and play these files.
const components = {
  "playground.player": ["speed", "runSpeed"],
  "playground.avatar": ["useController"],
  "playground.camera": ["distance"],
  "quest.item": ["order"],
  "quest.surface": ["order"],
  "quest.exit": [],
  "quest.gate": [],
  "quest.enemy": [],
  "quest.effect": ["index"],
  "quest.cue": ["index"],
  "quest.display": [],
};
async function create(id, option = "") {
  globalThis.window = { addEventListener() {} };
  const s = new Studio();
  s.billingMode = "byok";
  s.apiKey = crypto.randomUUID();
  s.providerID = "provider";
  s.modelID = "model";
  s.providers = [{ id: "provider", models: [{ id: "model", tools: true }] }];
  s.createSnapshot = async (value) => {
    s.document = new Document(value);
    s.workspace = { id: "new", revision: 1 };
    s.updateChat((c) => {
      if (option === "deny") c.sessions[0].permission = "ask";
    });
  };
  s.emit = () => {
    if (s.permissionRequest) s.permissionRequest.decide(null);
  };
  s.save = async () => {};
  s.changed = () => {};
  s.syncViewport = async () => {};
  s.presentAgentSceneEdit = () => {};
  s.fail = (e) => {
    throw e;
  };
  s.preview = {
    frame: {},
    ready: true,
    message: async (type, args) => {
      if (args?.name === "inspect-sources") {
        if (option === "cancel") s.agent.abort();
        return {
          schemas: Object.entries(components).map(([typeName, fields]) => ({
            typeName,
            kind: "component",
            fields: fields.map((name) => ({
              name,
              path: [name],
              kind: name === "useController" ? "bool" : "float",
            })),
          })),
        };
      }
      if (type === "input" && option !== "failed") s.sentMovement = args.key;
      if (type === "logs") return s.sentMovement ? ["quest:move 0.21"] : [];
      return { valid: true, diagnostics: [] };
    },
  };
  s.play = async (edit) => {
    s.renderedGeneration = s.document.contentGeneration;
    s.runtimeValidation = { valid: true, generation: s.renderedGeneration };
    s.playing = !edit;
  };
  s.stop = async () => {
    s.playing = false;
  };
  let step = 0;
  globalThis.fetch = async (url, options) => {
    if (media.has(url)) return new Response(media.get(url));
    if (url === "./agent-resources.json") return Response.json(catalog);
    if (String(url).includes("starter-3d-")) return Response.json(starter);
    assert.equal(url, "/v1/ai/generate");
    const calls = [
      ["editor_examples_read", { id }],
      ["editor_examples_apply", { id, expectedGeneration: 0 }],
    ];
    if (option === "ordinary" && step === 0) {
      const read = inspectAdventure(
        { document: s.document, generation: 0 },
        id,
      );
      const project = scene(s.snapshot);
      const avatar = project.entities.find(
        (e) => e.components["playground.avatar"],
      );
      const source = avatar.components["AdaScene.Model3DSource"];
      const asset = read.store.assets[0];
      source.source = "@res://" + asset.path.slice(7);
      source.animation = "idle";
      calls[1] = [
        "editor_project_apply",
        {
          expectedGeneration: 0,
          operations: [],
          files: [
            {
              path: "Assets/Scenes/Main.ascn",
              content: JSON.stringify(project),
            },
          ],
        },
      ];
    }
    if (option === "ordinary") {
      const attempt = (path) => [
        "editor_file_write",
        { path, content: "attempt" },
      ];
      calls.unshift(attempt("Docs/before.txt"));
      calls.push(attempt("Docs/after.txt"));
    }
    const events = [];
    if (step === 0) {
      for (const [name, args] of calls)
        events.push({
          type: "tool",
          call: {
            id: name,
            function: { name, arguments: JSON.stringify(args) },
          },
        });
      if (option === "stale") s.document.write("Docs/manual.txt", "mine");
    } else if (option === "failed" && step <= 2) {
      events.push({
        type: "tool",
        call: {
          id: "repair-" + step,
          function: {
            name: "editor_file_write",
            arguments: JSON.stringify({
              path: "Docs/attempt" + step + ".txt",
              content: "revision",
            }),
          },
        },
      });
    } else events.push({ type: "text", text: "Done" });
    step++;
    events.push({ type: "complete" });
    return new Response(
      events.map((e) => "data: " + JSON.stringify(e) + "\n").join(""),
    );
  };
  await runAgent(s, "Build a third-person quest", {
    newProject: true,
    creation: { dimension: 3 },
  });
  return s;
}
test("a chosen adventure creates an editable game, HUD, sounds and one Undo", async () => {
  for (const [mode, world, flags] of [
    ["collect", "forest", ""],
    ["collect", "ice", ""],
    ["parkour", "lava", ""],
    ["parkour", "roofs", "+checkpoint"],
    ["escape", "ruins", ""],
    ["escape", "station", "+key"],
    ["escape", "forest", "+silent"],
  ]) {
    const s = await create(
      "quest3d/" + mode + "/" + world + "/4/curve/ru" + flags,
    );
    const files = s.snapshot.files;
    assert.ok(
      file(s.snapshot, "Sources/Adventure.ada"),
      "game missing: " +
        s.snapshot.messages
          .filter((m) => m.role === "tool")
          .map((m) => m.content)
          .join(" "),
    );
    const snapshot = importZIP(exportZIP(s.snapshot));
    const entities = scene(snapshot).entities;
    const count = (k) => entities.filter((e) => e.components[k]).length;
    assert.equal(
      count("quest.item"),
      mode === "collect" ? 4 : flags === "+key" ? 1 : 0,
    );
    assert.equal(count("quest.surface"), mode === "parkour" ? 5 : 0);
    assert.equal(count("quest.enemy"), mode === "escape" ? 1 : 0);
    assert.equal(count("quest.exit"), 1);
    assert.equal(count("AdaUI.UIComponent"), 1);
    const hudEntity = entities.find((e) => e.components["AdaUI.UIComponent"]);
    assert.ok(
      hudEntity.components["quest.display"],
      "HUD needs shared game state",
    );
    assert.equal(s.sentMovement, "w");
    assert.equal(s.playing, false);
    const applied = s.snapshot.messages.find(
      (m) => m.toolCallID === "editor_examples_apply",
    );
    assert.equal(JSON.parse(applied.content).playCheck.moved, true);
    const store = JSON.parse(applied.content).store;
    assert.ok(
      store.used.includes("player") && store.used.includes("hud_trophy"),
    );
    assert.deepEqual(store.failures, []);
    if (world === "station") assert.deepEqual(store.generated, []);
    if (world === "ice")
      assert.deepEqual(
        store.generated.map((g) => g.role),
        ["battery", "score"],
      );
    assert.ok(file(snapshot, store.credits));
    assert.equal(count("quest.effect") > 3, true);
    const hud = JSON.parse(decode(file(snapshot, "Assets/UI/Quest.ui").data));
    assert.equal(hud.format, "ada.ui");
    const preview =
      hudEntity.components["AdaScene.ScriptableComponents"].scripts[0].payload;
    for (const { name } of hud.inputs)
      assert.ok(Object.hasOwn(preview, name), "missing preview field " + name);
    assert.ok(preview.goal.length && preview.progress.length);
    assert.equal(preview.finished, false);
    assert.equal(preview.fill, 0);
    const controller = decode(file(snapshot, "Sources/Adventure.ada").data);
    assert.match(controller, /modelAnimationPlayback3DComponent\.speed = /);
    assert.ok(
      metadata(snapshot).inputActions.find((a) => a.name === "Restart"),
    );
    const sounds = files.filter((f) => f.path.endsWith(".wav"));
    if (flags === "+silent") assert.equal(sounds.length, 0);
    else {
      assert.ok(sounds.length >= 4);
      const loop = Buffer.from(
        file(snapshot, "Assets/Audio/Score.wav").data,
        "base64",
      );
      assert.equal(loop.toString("ascii", 0, 4), "RIFF");
      assert.ok(loop.length > loop.readUInt32LE(28) * 6);
      let peak = 0;
      for (let i = 44; i < loop.length; i += 2)
        peak = Math.max(peak, Math.abs(loop.readInt16LE(i)));
      assert.ok(peak > 1500 && peak < 32000);
    }
    assert.equal(s.document.undoStack.length, 1);
    s.document.undo();
    assert.ok(file(s.snapshot, "Sources/ThirdPerson.ada"));
    assert.ok(!file(s.snapshot, "Sources/Adventure.ada"));
  }
});
test("ordinary authoring imports the selected Store file in the same project edit", async () => {
  const s = await create("store3d/forest/player", "ordinary");
  const result = JSON.parse(
    s.snapshot.messages.find((m) => m.toolCallID === "editor_project_apply")
      .content,
  );
  assert.ok(
    !file(s.snapshot, "Docs/before.txt") && !file(s.snapshot, "Docs/after.txt"),
  );
  assert.deepEqual(result.store?.used, ["player"], JSON.stringify(result));
  assert.equal(s.document.undoStack.length, 1);
  assert.ok(file(s.snapshot, "Docs/Store.json.txt"));
  s.document.undo();
  assert.ok(!file(s.snapshot, "Docs/Store.json.txt"));
});
test("failed Play permits only a single checked repair in the originating turn", async () => {
  const s = await create("quest3d/collect/forest/5/line/ru", "failed");
  assert.ok(file(s.snapshot, "Docs/attempt1.txt"));
  assert.ok(!file(s.snapshot, "Docs/attempt2.txt"));
  const response = (id) =>
    JSON.parse(s.snapshot.messages.find((m) => m.toolCallID === id).content);
  assert.equal(response("editor_examples_apply").repairAvailable, true);
  const repair = response("repair-1");
  assert.equal(repair.playCheck.moved, false);
  assert.equal(repair.playCheck.generation, s.document.contentGeneration);
  assert.equal(repair.repairAvailable, false);
  assert.ok(response("repair-2").error);
});
test("a rejected, interrupted or stale import cannot touch the starter", async () => {
  for (const opt of ["deny", "cancel", "stale"]) {
    const s = await create("quest3d/collect/ice/7/line/en", opt);
    assert.ok(file(s.snapshot, "Sources/ThirdPerson.ada"));
    assert.ok(!file(s.snapshot, "Sources/Adventure.ada"));
    if (opt === "stale") assert.ok(file(s.snapshot, "Docs/manual.txt"));
  }
});
test("example IDs are bounded and cannot contain arbitrary script, paths or conflicting rules", () => {
  for (const tail of [
    "forest/99/line/en",
    "../4/line/en",
    "ice/4/line/en+key",
    "ice/4/line/en;print(1)",
  ])
    assert.throws(
      () => inspectAdventure({}, "quest3d/collect/" + tail),
      /Unknown example/,
    );
});

test("unavailable Store roles try alternate rigs and distinguish omissions from generated effects", async () => {
  const { prepareSelection, loadPack } = await import("../src/quest-store.js");
  const { composeAdventure } = await import("../src/quest-scene.js");
  const { template } = await import("../src/documents.js");
  const snapshot = template(3, "Quest", { starterAssets: starter });
  const document = new Document(snapshot);
  const turn = { document, generation: 0 };
  const signal = new AbortController().signal;
  const initial = inspectAdventure(turn, "store3d/forest/player,glider");
  let requests = 0;
  const original = globalThis.fetch;
  try {
    globalThis.fetch = async (url) =>
      requests++ === 0
        ? new Response(null, { status: 404 })
        : new Response(media.get(url));
    const alternative = await prepareSelection(turn, { document }, signal);
    assert.notEqual(
      alternative.byRole.player.path,
      initial.store.assets[0].path,
    );
    assert.deepEqual(alternative.gaps, ["glider"]);
    assert.equal(
      await prepareSelection(turn, { document }, signal),
      alternative,
    );
  } finally {
    globalThis.fetch = original;
  }
  const { recipe } = inspectAdventure(turn, "quest3d/escape/ruins/4/line/ru");
  const complete = await loadPack(
    recipe,
    signal,
    async (url) => new Response(media.get(url)),
  );
  const missing = ["gate_sound", "hud_trophy", "fx_smoke_02"];
  const excluded = missing.map((role) =>
    Buffer.from(complete.byRole[role].sha256).toString("hex"),
  );
  const pack = await loadPack(recipe, signal, async (url) =>
    excluded.some((key) => url.includes(key))
      ? new Response(null, { status: 404 })
      : new Response(media.get(url)),
  );
  const report = composeAdventure(snapshot, recipe, catalog.quest, pack);
  assert.deepEqual(report.omitted, ["gate_sound", "hud_trophy"]);
  assert.deepEqual(
    report.generated.map((a) => a.role),
    ["fx_smoke_02", "score"],
  );
  assert.ok(report.generated.every((a) => file(snapshot, a.path)));
});
