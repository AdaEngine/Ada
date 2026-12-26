import assert from "node:assert/strict";
import test from "node:test";
import { Document, textFile } from "../src/documents.js";
import { Preview } from "../src/preview.js";

const scenario = {
  steps: [
    { key: "Space", phase: "down", t: 0 },
    { key: "Space", phase: "up", t: 0 },
    { snapshot: "score", t: 0 },
  ],
  assertions: [
    {
      checkpoint: "score",
      entity: "Game",
      component: "runner.state",
      field: "score",
      equals: 1,
    },
  ],
};

async function runner() {
  const module = await import("../src/play-scenario.js").catch((error) => {
    if (
      error.code !== "ERR_MODULE_NOT_FOUND" ||
      !error.message.includes("play-scenario.js")
    )
      throw error;
    return {};
  });
  assert.equal(
    typeof module.executeScenario,
    "function",
    "Play scenario execution is unavailable",
  );
  return module;
}

function fixture(score) {
  const messages = [];
  return {
    messages,
    async message(type, payload) {
      messages.push([type, payload]);
      if (payload?.name === "test-snapshot")
        return {
          entities: [
            {
              id: 1,
              name: "Game",
              componentFields: { "runner.state": { score } },
            },
          ],
        };
      if (payload?.name === "runtime-diagnostics") return { diagnostics: [] };
      return [];
    },
  };
}

test("the same scenario distinguishes a score regression from a correct run", async () => {
  const { executeScenario, parseScenario } = await runner();
  for (const [score, expected] of [
    [1, "passed"],
    [2, "failed"],
    [1, "passed"],
  ]) {
    const preview = fixture(score);
    const result = await executeScenario(
      preview,
      parseScenario(scenario),
      () => {},
    );
    assert.equal(result.status, "completed");
    assert.equal(result.verdict, expected);
    assert.equal(result.assertions[0].actual, score);
    assert.deepEqual(
      preview.messages
        .slice(0, 3)
        .map(([type, value]) => value.phase ?? value.name ?? type),
      ["down", "up", "test-snapshot"],
    );
  }
});

test("preflight rejects bad steps and a missing field fails explicitly", async () => {
  const { executeScenario, parseScenario } = await runner();
  assert.throws(
    () => parseScenario({ steps: [{ t: -1, key: "Space", phase: "up" }] }),
    /step/i,
  );
  const args = {
    ...scenario,
    assertions: [{ ...scenario.assertions[0], field: "missing" }],
  };
  const result = await executeScenario(
    fixture(1),
    parseScenario(args),
    () => {},
  );
  assert.equal(result.verdict, "failed");
  assert.match(result.assertions[0].error, /field/i);
});

test("cancellation leaves unreached assertions incomplete", async () => {
  const { executeScenario, parseScenario } = await runner();
  let checks = 0;
  const result = await executeScenario(
    fixture(1),
    parseScenario(scenario),
    () => {
      if (++checks > 2) throw new DOMException("Stopped", "AbortError");
    },
  );
  assert.equal(result.status, "cancelled");
  assert.equal(result.verdict, "incomplete");
  assert.equal(result.assertions[0].status, "incomplete");
});

test("a stale scenario is distinguished from a user cancellation", async () => {
  const { executeScenario, parseScenario } = await runner();
  const result = await executeScenario(
    fixture(1),
    parseScenario(scenario),
    () => {
      throw new DOMException("Project was edited", "StaleRevisionError");
    },
  );
  assert.equal(result.status, "stale");
  assert.equal(result.verdict, "incomplete");
});

test("isolated sessions release held input and reject changed or unsupported runs", async (t) => {
  const { runPlayScenario } = await runner();
  const scene = "Assets/Scenes/Main.ascn";
  const document = new Document({
    formatVersion: 1,
    title: "Test session",
    messages: [],
    files: [
      textFile(
        ".ada/project.json",
        JSON.stringify({
          build: { system: "adascript" },
          runtime: { entry: { scene } },
        }),
      ),
      textFile(scene, '{"format":"ada.scene","schemaVersion":1,"entities":[]}'),
      textFile("Sources/Game.ada", "var score = 0;"),
    ],
  });
  const studio = {
    document,
    get snapshot() {
      return this.document.snapshot;
    },
    preview: { frame: { shared: true } },
    session: { id: "original" },
  };
  const containers = new Set();
  const window = Object.assign(new EventTarget(), {
    document: {
      createElement() {
        return {
          setAttribute() {},
          style: {},
          remove() {
            containers.delete(this);
          },
        };
      },
      body: { append: (value) => containers.add(value) },
    },
  });
  const previousWindow = globalThis.window;
  globalThis.window = window;
  t.after(() => {
    globalThis.window = previousWindow;
  });
  const sessions = [];
  t.mock.method(Preview.prototype, "load", function () {
    const heldKeys = new Set();
    this.ready = true;
    this.frame = { remove: () => heldKeys.clear() };
    this.heldKeys = heldKeys;
    sessions.push(heldKeys);
  });
  let action;
  const fakeGame = fixture(1);
  t.mock.method(Preview.prototype, "message", function (type, payload) {
    if (payload?.name === "capabilities")
      return { playScenarios: action !== "unavailable" };
    if (type === "input") {
      if (payload.phase === "down") {
        assert.equal(this.heldKeys.size, 0);
        this.heldKeys.add(payload.key);
        if (typeof action === "function") action();
      } else {
        this.heldKeys.delete(payload.key);
      }
    }
    return fakeGame.message(type, payload);
  });
  const controller = new AbortController();
  action = () => controller.abort();
  const cancelled = await runPlayScenario(studio, scenario, controller.signal);
  action = () => (studio.session = { id: "switched" });
  const stale = await runPlayScenario(studio, scenario);
  action = "unavailable";
  const unavailable = await runPlayScenario(studio, scenario);
  action = null;
  const next = await runPlayScenario(studio, scenario);

  assert.deepEqual(
    [cancelled, stale, unavailable, next].map(({ status }) => status),
    ["cancelled", "stale", "unavailable", "completed"],
  );
  assert.deepEqual(
    [cancelled, stale, unavailable, next].map(({ verdict }) => verdict),
    ["incomplete", "incomplete", "incomplete", "passed"],
  );
  assert.equal(sessions.length, 4);
  assert.ok(sessions.every((keys) => keys.size === 0));
  assert.equal(containers.size, 0);
  assert.deepEqual(studio.preview.frame, { shared: true });
  assert.equal(document.contentGeneration, 0);
});

test("a missing ancestor does not satisfy a field absence assertion", async () => {
  const { executeScenario, parseScenario } = await runner();
  const base = { ...scenario.assertions[0], equals: undefined };
  const assertion = {
    checkpoint: base.checkpoint,
    entity: base.entity,
    component: base.component,
    field: "missing",
    exists: false,
  };
  const result = await executeScenario(
    fixture(1),
    parseScenario({ ...scenario, assertions: [assertion] }),
    () => {},
  );
  assert.equal(result.verdict, "passed");
  assert.equal(result.assertions[0].actual, false);
  const invalid = await executeScenario(
    fixture(1),
    parseScenario({
      ...scenario,
      assertions: [{ ...assertion, component: "typo" }],
    }),
    () => {},
  );
  assert.equal(invalid.verdict, "failed");
  assert.match(invalid.assertions[0].error, /component/i);
  const missingParent = await executeScenario(
    fixture(1),
    parseScenario({
      ...scenario,
      assertions: [{ ...assertion, field: "missing.child" }],
    }),
    () => {},
  );
  assert.equal(missingParent.verdict, "failed");
  assert.match(missingParent.assertions[0].error, /parent field/i);
});

test("an ambiguous watched name cannot satisfy an absence assertion", async () => {
  const { executeScenario, parseScenario } = await runner();
  const result = await executeScenario(
    {
      async message(type, payload) {
        return payload?.name === "test-snapshot"
          ? { entities: [], ambiguous: ["Twins"] }
          : [];
      },
    },
    parseScenario({
      steps: [{ t: 0, snapshot: "score" }],
      assertions: [{ checkpoint: "score", entity: "Twins", exists: false }],
    }),
    () => {},
  );
  assert.equal(result.verdict, "failed");
  assert.match(result.assertions[0].error, /ambiguous/i);
  assert.equal(
    Object.hasOwn(result.assertions[0], "actual"),
    false,
    "An ambiguous name must not report an observed value",
  );
});

test("unreadable integer and container values never satisfy assertions", async () => {
  const { executeScenario, parseScenario } = await runner();
  assert.throws(() =>
    parseScenario({
      ...scenario,
      assertions: [
        { ...scenario.assertions[0], equals: Number.MAX_SAFE_INTEGER + 1 },
      ],
    }),
  );
  const result = await executeScenario(
    fixture({ $adaTestUnavailable: "Array exceeds the snapshot limit." }),
    parseScenario({
      ...scenario,
      assertions: [
        {
          checkpoint: "score",
          entity: "Game",
          component: "runner.state",
          field: "score.64",
          exists: false,
        },
      ],
    }),
    () => {},
  );
  assert.equal(result.verdict, "failed");
  assert.match(result.assertions[0].error, /snapshot limit/);
});
