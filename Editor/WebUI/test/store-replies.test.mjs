import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { unzipSync } from "fflate";
import {
  Document,
  template,
  file,
  textFile,
  scenePath,
} from "../src/documents.js";
import { decode, encode } from "../src/platform.js";
import {
  attachPack,
  loadPack,
  inspectRoles,
  resource,
} from "../src/quest-store.js";
import { decodeFences, actionEnvelope, receive } from "../src/a2ui.js";
import { identity } from "../src/chat.js";
import { Studio } from "../src/studio.js";

const media = unzipSync(
  await readFile(new URL("../assets/quest/store.zip", import.meta.url)),
);
const fetchAsset = async (url) => new Response(media[url.split("/").pop()]);
const signal = new AbortController().signal;
const pack = await loadPack(
  inspectRoles("store3d/station/control_console,animated_gate"),
  signal,
  fetchAsset,
);

test("transaction names missing references and preserves earlier credits", () => {
  assert.equal(pack.assets.length, 2);
  const snapshot = template(3);
  snapshot.files.push(
    textFile("Sources/Items.ada", JSON.stringify([resource(pack.assets[0])])),
  );
  assert.throws(
    () => attachPack(snapshot, pack),
    /animated_gate/,
    "Missing role should be named",
  );
  const one = (asset) => ({ ...pack, assets: [asset] });
  attachPack(snapshot, one(pack.assets[0]));
  snapshot.files.push(
    textFile("Sources/More.ada", JSON.stringify([resource(pack.assets[1])])),
  );
  attachPack(snapshot, one(pack.assets[1]));
  const credits = JSON.parse(
    decode(file(snapshot, "Docs/Store.json.txt").data),
  );
  assert.deepEqual(
    credits.assets.map((a) => a.role),
    ["control_console", "animated_gate"],
  );
});

test("the model example is accepted, a real Store selection survives reload and expires on edit", async () => {
  const api = await import("../src/store-replies.js");
  const surfaces = [];
  const frames = decodeFences(api.replyGuide, true).frames;
  assert.ok(frames.length >= 2);
  for (const frame of frames)
    receive(surfaces, frame, { sessionID: "a", messageID: "b", owner: "test" });
  assert.ok(surfaces[0].components.root);
  globalThis.window = { addEventListener() {} };
  const s = new Studio();
  s.document = new Document(template(3));
  s.workspace = { id: "lab" };
  s.account = { id: "creator" };
  s.providerID = "fixture";
  s.modelID = "model";
  s.changed = () => {};
  const history = new api.StoreTurn(s);
  for (const a of pack.assets)
    history.observe(
      { assets: [a], gaps: [], failures: [] },
      inspectRoles("store3d/station/" + a.role),
    );
  const more = await loadPack(
    inspectRoles(
      "store3d/station/deck,railing,guardian_body,player,key,score,contact,jump",
    ),
    signal,
    fetchAsset,
  );
  history.observe(
    more,
    inspectRoles(
      "store3d/station/deck,railing,guardian_body,player,key,score,contact,jump",
    ),
  );
  const message = {
    role: "assistant",
    id: "answer",
    agentIdentity: identity(s),
    content: "Choose",
    sessionID: s.session.id,
  };
  const reply = history.finish(message.id);
  assert.equal(reply.entries.length, 10);
  assert.doesNotMatch(JSON.stringify(reply), /base64|data:/);
  s.append({ ...message, storeReply: reply });
  s.finishUI(s.session.id, "ready");
  const r = s.chat.surfaces.at(-1);
  assert.ok(r);
  assert.equal(r.owner, identity(s));
  s.editSurface(r.id, r.generation, "/preset", "custom");
  for (const index of [0, 1])
    s.editSurface(r.id, r.generation, "/item" + index, true);
  s.document = new Document(structuredClone(s.snapshot));
  const restored = s.chat.surfaces.at(-1);
  const choice = api.storeChoice(s, restored);
  assert.equal(
    actionEnvelope(restored, "send").envelope.action.name,
    "store.select",
  );
  assert.equal(choice.entries.length, 2);
  const selected = await api.selectedPack(choice, signal, fetchAsset);
  assert.deepEqual(
    selected.assets.map((a) => a.role),
    ["control_console", "animated_gate"],
  );
  await assert.rejects(
    api.selectedPack(
      choice,
      signal,
      async () => new Response(null, { status: 404 }),
    ),
  );
  const retry = new api.StoreTurn(s, choice);
  s.append({ ...message, id: "retry", storeReply: retry.finish("retry") });
  s.document = new Document(structuredClone(s.snapshot));
  const resumed = new api.StoreTurn(s, null, "давай делать");
  assert.deepEqual(
    resumed.selection.entries,
    choice.entries,
    "Preserve exact subset on retry",
  );
  resumed.applied({}, selected);
  assert.throws(() => resumed.authorizeWrite("editor_project_apply"));
  assert.throws(() => resumed.authorizeWrite("editor_file_write"));
  const before = s.snapshot.files.length;
  s.document.edit((next) => {
    const scene = file(next, scenePath(next));
    const tree = JSON.parse(decode(scene.data));
    tree.entities[0].references = selected.assets.map(resource);
    scene.data = encode(JSON.stringify(tree));
    const report = attachPack(next, selected);
    assert.deepEqual(report.referenced, ["control_console", "animated_gate"]);
  });
  assert.equal(s.snapshot.files.length, before + 3);
  assert.throws(() => api.storeChoice(s, restored));
  s.document.undo();
  assert.equal(s.snapshot.files.length, before);
  s.account = { id: "other" };
  assert.throws(() => api.storeChoice(s, restored));
});

test("example requires an explicit option and an interrupted form stays disabled", async () => {
  const { replyGuide } = await import("../src/store-replies.js");
  const frames = decodeFences(replyGuide, true).frames;
  const surfaces = [];
  for (const f of frames)
    receive(surfaces, f, {
      sessionID: "test",
      messageID: "message",
      owner: "test",
    });
  assert.throws(() => actionEnvelope(surfaces[0], "send"));
  surfaces[0].data.preset = "forest";
  assert.equal(
    actionEnvelope(surfaces[0], "send").envelope.action.context.choice,
    "forest",
  );
  globalThis.window = { addEventListener() {} };
  const s = new Studio();
  s.document = new Document(template(3));
  s.providerID = "fixture";
  s.modelID = "model";
  s.changed = () => {};
  const unfinished =
    "```a2ui\n" + frames.map((f) => JSON.stringify(f)).join("\n") + "\n";
  s.receiveUI(unfinished, "a", s.session.id);
  s.receiveUI(unfinished, "a", s.session.id, true);
  s.finishUI(s.session.id, "ready");
  assert.equal(s.chat.surfaces.at(-1).status, "failed");
});
