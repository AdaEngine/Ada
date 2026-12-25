import assert from "node:assert/strict";
import test from "node:test";
import * as testing from "../src/play-scenario.js";

test("AdaScript suite results distinguish failing assertions, no matches and interrupted work", async () => {
  assert.equal(
    typeof testing.executeScriptTests,
    "function",
    "The browser AdaScript test action is unavailable",
  );
  for (const [status, tests] of [
    ["failed", [{ name: "score", passed: false }]],
    ["no_matches", []],
  ]) {
    const calls = [];
    const result = await testing.executeScriptTests(
      {
        async message(name, payload) {
          calls.push([name, payload]);
          return { status, tests };
        },
      },
      { filter: "score" },
      () => {},
    );
    assert.deepEqual(calls, [
      ["agent-tool", { name: "script-tests", filter: "score" }],
    ]);
    assert.equal(result.status, status);
    assert.deepEqual(result.tests, tests);
  }
  await assert.rejects(
    testing.executeScriptTests(
      {
        async message() {
          assert.fail("Cancelled runs cannot invoke tests");
        },
      },
      {},
      () => {
        throw new DOMException("Stopped", "AbortError");
      },
    ),
    { name: "AbortError" },
  );
});
