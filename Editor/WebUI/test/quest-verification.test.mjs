import assert from "node:assert/strict";
import { test } from "node:test";
import { checkAdventure, adventureReceipt } from "../src/quest.js";
import { parseScenario } from "../src/play-scenario.js";

async function probe(recipe, fault, enabled = true) {
  const document = { contentGeneration: 3 };
  const turn = { document, example: { recipe }, verifyMechanic: enabled };
  let scenario;
  let input;
  const studio = {
    document,
    async runTool(name, args) {
      if (name === "editor_play_run_scenario") {
        scenario = parseScenario(args);
        if (fault === "edited") document.contentGeneration++;
        const assertions = scenario.assertions.map((rule, index) => ({
          ...rule,
          status: fault === "wrong" && index === 1 ? "failed" : "passed",
          actual:
            fault === "absent" ? undefined : (rule.equals ?? rule.near ?? 1),
        }));
        return {
          generation: fault === "stale" ? 1 : 3,
          verdict: fault === "wrong" ? "failed" : "passed",
          status:
            fault === "timeout"
              ? "timed_out"
              : fault === "runtime"
                ? "failed"
                : "completed",
          assertions:
            fault === "empty"
              ? []
              : fault === "duplicated"
                ? assertions.fill(assertions[0])
                : assertions,
          diagnostics: fault === "runtime" ? ["Script exception"] : [],
        };
      }
      if (name === "editor_play_input") input = true;
      return {
        valid: true,
        currentFrame: true,
        running: true,
        logs: input ? ["quest:move 0.1"] : [],
      };
    },
  };
  const result = await checkAdventure(
    studio,
    turn,
    new AbortController().signal,
  );
  return { result, scenario };
}

for (const mode of ["collect", "parkour", "escape"]) {
  test("mechanic evidence and reset for " + mode, async () => {
    const { result, scenario } = await probe({
      mode,
      count: 5,
      route: "line",
      world: "forest",
    });
    assert.equal(result.mechanic, "passed", "missing mechanic evidence");
    assert.equal(result.restart, "passed");
    assert.equal(result.objective, "manual");
    assert.equal(scenario.clock, "ticks");
    assert.ok(scenario.steps.some((s) => s.key === "r" && s.phase === "down"));
    assert.ok(scenario.assertions.some((a) => a.checkpoint === "reset"));
    assert.ok(
      scenario.assertions.some(
        (a) =>
          a.checkpoint === "action" &&
          (mode === "collect"
            ? a.equals === "1 / 5"
            : mode === "parkour"
              ? a.field === "position.1"
              : a.equals === true),
      ),
    );
    const receipt = adventureReceipt({}, result, false, "game");
    assert.doesNotMatch(receipt.validation, /restart still|game verified/i);
    assert.ok(receipt.validation.includes(result.action));
  });
}

test("curved collections require steering even on the first pickup", async () => {
  for (const [route, key] of [
    ["curve", "d"],
    ["zigzag", "d"],
  ]) {
    const { scenario } = await probe({ mode: "collect", count: 3, route });
    assert.ok(scenario?.steps.some((s) => s.key === key && s.phase === "down"));
  }
});

test("incomplete or stale evidence cannot verify gameplay", async () => {
  for (const fault of [
    "stale",
    "wrong",
    "timeout",
    "empty",
    "edited",
    "duplicated",
    "absent",
    "runtime",
  ]) {
    const { result } = await probe({ mode: "parkour" }, fault);
    assert.notEqual(result.mechanic, "passed");
    assert.notEqual(result.restart, "passed");
    assert.equal(result.repairable, fault === "wrong" || fault === "runtime");
    assert.ok(result.failedAt || result.diagnostics?.length);
  }
});

test("without scenario support retain the limited movement check", async () => {
  const { result, scenario } = await probe(
    { mode: "escape" },
    undefined,
    false,
  );
  assert.equal(scenario, undefined);
  assert.equal(result.moved, true);
  assert.equal(result.restart, "manual");
});
