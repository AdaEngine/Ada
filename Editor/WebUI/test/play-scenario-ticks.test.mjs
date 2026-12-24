import assert from "node:assert/strict";
import test from "node:test";
import { executeScenario, parseScenario } from "../src/play-scenario.js";

test("tick scenarios apply concurrent input before the tick and sample completed state", async () => {
  const scenario = parseScenario({
    clock: "ticks",
    steps: [
      { tick: 2, key: "Space", phase: "down" },
      { tick: 2, pointer: { kind: "touch", phase: "down", x: 0.3, y: 0.5 } },
      { tick: 2, snapshot: "pressed" },
      { tick: 3, pointer: { kind: "touch", phase: "move", x: 0.5, y: 0.4 } },
      { tick: 4, pointer: { kind: "touch", phase: "up", x: 0.5, y: 0.4 } },
      { tick: 4, key: "Space", phase: "up" },
      { tick: 4, snapshot: "released" },
    ],
  });
  let tick = 0;
  const events = [];
  const result = await executeScenario(
    {
      async message(type, payload) {
        if (type === "input" || type === "test-pointer")
          events.push([type, payload.phase, tick]);
        if (payload?.name === "test-step")
          return { tick: (tick += payload.count) };
        if (payload?.name === "test-snapshot") return { entities: [], tick };
        if (payload?.name === "runtime-diagnostics") return { diagnostics: [] };
        return [];
      },
    },
    scenario,
    () => {},
  );
  assert.equal(result.status, "completed");
  assert.deepEqual(
    result.snapshots.map((point) => point.tick),
    [2, 4],
  );
  assert.deepEqual(events, [
    ["input", "down", 1],
    ["test-pointer", "down", 1],
    ["test-pointer", "move", 2],
    ["test-pointer", "up", 3],
    ["input", "up", 3],
  ]);
});

test("a mismatched tick acknowledgement fails the requested scenario", async () => {
  const scenario = parseScenario({
    clock: "ticks",
    steps: [{ tick: 4, snapshot: "done" }],
    assertions: [{ checkpoint: "done", entity: "Game", exists: true }],
  });
  const result = await executeScenario(
    {
      async message() {
        return { tick: 3 };
      },
    },
    scenario,
    () => {},
  );
  assert.equal(result.status, "failed");
  assert.equal(result.verdict, "incomplete");
  assert.match(result.error, /tick/i);
});
