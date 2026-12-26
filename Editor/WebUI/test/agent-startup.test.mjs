import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { runAgent, runTool } from "../src/agent.js";
import { changeContractPolicy } from "../src/adascript-drafts.js";
import { Document, template } from "../src/documents.js";
import { stream } from "../src/platform.js";
import { Studio } from "../src/studio.js";

const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
const capabilities = {
  adaScriptDrafts: true,
  playScenarios: true,
  adaScriptTests: true,
};

test("a complete final event without a trailing newline survives UTF-8 chunk boundaries", async (t) => {
  const contents =
    'data: {"type":"text","text":"Игра готова"}\r\n\r\ndata: {"type":"complete"}';
  const data = new TextEncoder().encode(contents);
  t.mock.method(
    globalThis,
    "fetch",
    async () =>
      new Response(
        new ReadableStream({
          start(writer) {
            for (const byte of data) writer.enqueue(Uint8Array.of(byte));
            writer.close();
          },
        }),
      ),
  );
  const events = [];
  await stream({ billingMode: "ada" }, new AbortController().signal, (event) =>
    events.push(event),
  );
  assert.deepEqual(
    events,
    [{ type: "text", text: "Игра готова" }, { type: "complete" }],
    "Dropped final complete event",
  );
});

test("an incomplete stream keeps the received text and never replays the request", async (t) => {
  const { studio } = fixture(t);
  const failures = [];
  studio.fail = (e) => failures.push(e.message);
  let count = 0;
  t.mock.method(globalThis, "fetch", async (url) => {
    if (url === "./agent-resources.json")
      return Response.json({ contract, skills: [] });
    count++;
    return new Response('data: {"type":"text","text":"Partial reply"}\n\n');
  });
  assert.equal(await runAgent(studio, "Check the game"), false);
  assert.equal(count, 1);
  assert.equal(failures.length, 1);
  assert.equal(
    studio.snapshot.messages.find((m) => m.role === "assistant" && !m.kind)
      ?.content,
    "Partial reply",
  );
});

test("a legacy hosted conversation does not wait on irrelevant Player capabilities", async (t) => {
  const { studio, requests } = fixture(t);
  studio.providers[0].toolContracts = [2];
  let queries = 0;
  studio.preview = {
    ready: true,
    frame: {},
    async message() {
      queries++;
      return capabilities;
    },
  };
  await runAgent(studio, "What are the controls?");
  assert.equal(queries, 0, "Legacy contract needlessly waits for the Player");
  assert.equal(requests[0].toolContract, 2);
});

test("Stop during cold startup keeps the submitted brief available to resume", async (t) => {
  const { studio, requests } = fixture(t);
  const started = Promise.withResolvers(),
    pending = Promise.withResolvers();
  studio.preview = {
    frame: {},
    ready: true,
    async message() {
      started.resolve();
      return pending.promise;
    },
  };
  const brief = "Move with the arrow keys";
  const operation = runAgent(studio, brief);
  await started.promise;
  studio.stopAgent();
  pending.resolve(capabilities);
  assert.equal(await operation, false);
  assert.equal(requests.length, 0);
  assert.ok(
    studio.snapshot.messages.some(
      (m) => m.role === "user" && m.content === brief,
    ),
    "Stop lost the submitted game idea",
  );
  assert.equal(
    studio.chat.events.find((e) => e.type === "run").status,
    "cancelled",
  );
});

function fixture(t) {
  globalThis.window = { addEventListener() {} };
  const studio = new Studio();
  const requests = [];
  t.mock.method(globalThis, "fetch", async (url, options) => {
    if (url === "./agent-resources.json")
      return Response.json({ contract, skills: [] });
    assert.equal(url, "/v1/ai/generate");
    requests.push(JSON.parse(options.body));
    return new Response(
      'data: {"type":"text","text":"Ready"}\n\ndata: {"type":"complete"}\n\n',
    );
  });
  Object.assign(studio, {
    document: new Document(template(2)),
    workspace: { id: "level", revision: 1 },
    account: { id: "owner" },
    providerID: "openrouter",
    modelID: "coder",
    providers: [
      {
        id: "openrouter",
        hosted: true,
        toolContract: 2,
        toolContracts: [2, 7, 8],
        models: [{ id: "coder", tools: true }],
      },
    ],
    async refreshAI() {
      this.aiCatalog = { enabled: true, capabilities: ["llm"] };
      this.aiBalance = { allowance: 500, available: 500 };
    },
    changed() {},
    async save() {},
    fail(error) {
      throw error;
    },
  });
  return { studio, requests };
}

for (const mode of ["auto", "project", "off"]) {
  test(
    "draft guidance follows the current contract policy in " + mode,
    async (t) => {
      const { studio, requests } = fixture(t);
      if (mode !== "auto") changeContractPolicy(studio, mode);
      studio.preview = {
        ready: true,
        frame: {},
        message: async () => capabilities,
      };
      const generation = studio.document.contentGeneration;
      await runAgent(studio, "Write the game controller.");
      const guide = requests[0].messages[0].content;
      assert.ok(
        guide.includes("Contract policy " + mode),
        "No current AdaScript policy in the tool guidance",
      );
      assert.match(guide, /editor_adascript\/context/);
      assert.match(guide, /editor_adascript\/check/);
      if (mode === "off") {
        assert.doesNotMatch(guide, /@contracts|@requires|@pure/);
      } else {
        assert.match(guide, /typed free functions/);
        assert.match(guide, /@requires\(.+?\)/);
        assert.match(guide, /@ensures\(.+?\)/);
        assert.equal(guide.includes("@contracts"), mode === "auto");
      }
      assert.equal(studio.document.contentGeneration, generation);
    },
  );
}

test("a fresh project waits for the Player and advertises the supported checks on the first request", async (t) => {
  const { studio, requests } = fixture(t);
  studio.config = { previewURL: "https://preview.invalid/studio-preview.html" };
  studio.createSnapshot = async (value) => {
    studio.document = new Document(value);
    studio.preview.host = {};
  };
  let loads = 0,
    queries = 0;
  studio.syncViewport = async () => {
    loads++;
    studio.preview.frame = {};
    studio.preview.ready = true;
  };
  studio.preview.message = async (type, payload) => {
    assert.equal(payload.name, "capabilities");
    queries++;
    return capabilities;
  };
  assert.equal(
    await runAgent(studio, "Build a runner", {
      newProject: true,
      creation: { dimension: 2 },
    }),
    true,
  );
  assert.equal(requests.length, 1);
  assert.equal(
    requests[0].toolContract,
    8,
    "First turn lost the supported gameplay checks",
  );
  assert.equal(loads, 1);
  assert.equal(queries, 1);
});

for (const cancel of [false, true]) {
  test(
    "a pending capability query has one cancellable owner, cancel=" + cancel,
    async (t) => {
      const { studio, requests } = fixture(t);
      const started = Promise.withResolvers(),
        response = Promise.withResolvers();
      let queries = 0;
      studio.preview = {
        frame: {},
        ready: true,
        async message() {
          queries++;
          started.resolve();
          return response.promise;
        },
      };
      const first = runAgent(studio, "Check my game");
      await started.promise;
      const second = runAgent(studio, "Duplicate");
      if (cancel) studio.stopAgent();
      response.resolve(capabilities);
      await Promise.all([first, second]);
      assert.equal(
        requests.length,
        cancel ? 0 : 1,
        "The same admission dispatched extra requests",
      );
      assert.equal(queries, 1);
      assert.equal(studio.running, false);
      assert.equal(studio.admitting, false);
    },
  );
}

for (const stop of [false, true]) {
  test(
    "the Player bridge holds inspection until load settles, stop=" + stop,
    async (t) => {
      const { studio } = fixture(t);
      const { preview } = studio;
      const loaded = Promise.withResolvers(),
        start = Promise.withResolvers();
      const sent = [];
      preview.frame = {
        remove() {},
        contentWindow: {
          postMessage({ type, id }) {
            sent.push(type);
            const reply = () =>
              preview.receive({
                source: preview.frame?.contentWindow,
                origin: preview.origin,
                data: {
                  protocol: "ada-studio-preview-v1",
                  id,
                  value: { schemas: [] },
                },
              });
            if (type === "load") {
              start.resolve();
              loaded.promise.then(reply);
            } else reply();
          },
        },
      };
      const load = preview.load(studio.snapshot, {}, true);
      await start.promise;
      const inspection = preview.message("agent-tool", {
        name: "inspect-sources",
      });
      const before = [...sent];
      if (stop) preview.stop();
      loaded.resolve();
      const [frame, result] = await Promise.allSettled([load, inspection]);
      assert.deepEqual(
        before,
        ["load"],
        "Inspection reached a partially initialized Player",
      );
      if (stop) {
        assert.equal(frame.reason?.name, "AbortError");
        assert.equal(result.reason?.name, "AbortError");
        assert.deepEqual(sent, ["load"]);
      } else {
        assert.equal(result.status, "fulfilled");
        assert.deepEqual(sent, ["load", "agent-tool"]);
      }
    },
  );
}

for (const name of [
  "editor_file_write",
  "editor_file_patch",
  "editor_file_delete",
  "editor_scene_set",
  "editor_project_configure",
  "editor_sprite_generate",
]) {
  test(
    "Stop during validation prevents a late commit from " + name,
    async (t) => {
      const { studio } = fixture(t);
      const controller = new AbortController();
      const path = "Sources/Move.ada";
      studio.document.write(path, "// move");
      studio.document.write("Sources/GameRule.ada", "// @component");
      const snapshot = studio.snapshot,
        undo = studio.document.undoStack.length;
      const args = {
        editor_file_write: { path, content: "// changed" },
        editor_file_patch: { path, oldText: "move", newText: "changed" },
        editor_file_delete: { path },
        editor_scene_set: {
          entity: studio.scene.entities[1].id,
          component: "AdaTransform.Transform",
          field: "position",
          value: [4, 0, 1],
        },
        editor_project_configure: { inputActions: [] },
        editor_sprite_generate: {
          source: "star",
          destination: "Assets/Star.png",
        },
      }[name];
      studio.preview = {
        ready: true,
        frame: {},
        async message() {
          controller.abort();
          return { valid: true, schemas: [], data: "AQID", bytes: 3 };
        },
      };
      await assert.rejects(
        runTool(studio, name, args, { signal: controller.signal }),
        { name: "AbortError" },
      );
      assert.equal(studio.snapshot, snapshot);
      assert.equal(studio.document.undoStack.length, undo);
    },
  );
}
