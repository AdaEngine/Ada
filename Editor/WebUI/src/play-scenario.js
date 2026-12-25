import testContract from "../../Sources/AdaEditor/Assets/AdaAIPlaygroundTestContract.json" with { type: "json" };
import { identity } from "./chat.js";
import { runnable, scenePath } from "./documents.js";
import { Preview, previewConfig } from "./preview.js";
import { boundedRuntimeLines } from "./runtime-output.js";
import { sceneRevision } from "./scene-tools.js";

const keyPattern =
  /^([a-zA-Z0-9]|Arrow(Left|Right|Up|Down)|Space|Enter|Escape)$/;
const short = (value) =>
  typeof value === "string" && value.length > 0 && value.length <= 120;
const scalar = (value) =>
  value === null ||
  typeof value === "boolean" ||
  short(value) ||
  value === "" ||
  (Number.isFinite(value) &&
    (!Number.isInteger(value) || Number.isSafeInteger(value)));
const operators = ["equals", "exists", "near", "lessThan", "greaterThan"];
const activeTests = new WeakSet();

function runtimeStatus(error) {
  if (error.name === "AbortError") return "cancelled";
  if (error.name === "StaleRevisionError") return "stale";
  if (error.name === "TimeoutError") return "timed_out";
  return "failed";
}

function flatTool(action) {
  return {
    type: "function",
    function: {
      name: action.bindings.web,
      description: action.description,
      parameters: action.schema,
    },
  };
}

export const scriptTestsTool = flatTool(testContract.families[0].actions[0]);
export const scenarioTool = flatTool(testContract.families[1].actions[0]);

export async function testingCapabilities(studio) {
  if (!studio.preview?.ready) return {};
  try {
    return await studio.preview.message("agent-tool", { name: "capabilities" });
  } catch {
    return {};
  }
}

export function parseScenario({
  clock = "time",
  width = 960,
  height = 540,
  steps,
  assertions = [],
  watch: { entities = [], components = [] } = {},
} = {}) {
  if (
    !["time", "ticks"].includes(clock) ||
    ![width, height].every(
      (item) => Number.isInteger(item) && item >= 160 && item <= 1280,
    )
  )
    throw new Error("Invalid Play scenario clock or viewport dimensions.");
  if (!Array.isArray(steps) || steps.length === 0 || steps.length > 100)
    throw new Error("A Play scenario needs 1–100 steps.");
  if (!Array.isArray(assertions) || assertions.length > 24)
    throw new Error("A Play scenario supports up to 24 assertions.");
  const checkpoints = new Set();
  let captures = 0;
  const ordered = steps
    .map((step, index) => {
      const fixed = clock === "ticks";
      const time = fixed ? step?.tick : step?.t;
      if (
        fixed
          ? !Number.isInteger(time) || time < 0 || time > 1200 || step.t != null
          : !Number.isFinite(time) || time < 0 || time > 60 || step.tick != null
      )
        throw new Error(
          `Step ${index + 1} needs a time between 0 and 60 seconds.`,
        );
      const kinds = ["snapshot", "capture", "key", "pointer"].filter((kind) =>
        Object.hasOwn(step, kind),
      );
      if (kinds.length !== 1)
        throw new Error(`Step ${index + 1} needs one action.`);
      if (short(step.snapshot) && !checkpoints.has(step.snapshot)) {
        checkpoints.add(step.snapshot);
        return { t: time, snapshot: step.snapshot };
      }
      if (short(step.capture) && ++captures <= 2)
        return { t: time, capture: step.capture };
      if (fixed && time === 0)
        throw new Error("Fixed-step input starts at tick 1.");
      if (
        typeof step.key === "string" &&
        keyPattern.test(step.key) &&
        ["down", "up"].includes(step.phase)
      )
        return { t: time, key: step.key, phase: step.phase };
      const pointer = step.pointer;
      if (
        pointer &&
        ["mouse", "touch"].includes(pointer.kind) &&
        ["down", "move", "up"].includes(pointer.phase) &&
        [pointer.x, pointer.y].every(
          (axis) => Number.isFinite(axis) && axis >= 0 && axis <= 1,
        ) &&
        (pointer.button === undefined || [0, 1, 2].includes(pointer.button))
      )
        return {
          t: time,
          pointer: {
            kind: pointer.kind,
            phase: pointer.phase,
            x: pointer.x,
            y: pointer.y,
            button: pointer.button ?? 0,
          },
        };
      throw new Error(`Step ${index + 1} has an invalid or duplicate action.`);
    })
    .sort(
      (left, right) =>
        left.t - right.t ||
        (clock === "ticks"
          ? Number(isInput(right)) - Number(isInput(left))
          : 0),
    );
  for (const [index, rule] of assertions.entries()) {
    const operation = operators.filter(
      (key) => rule && Object.hasOwn(rule, key),
    );
    const comparison = operation[0];
    if (
      operation.length !== 1 ||
      !checkpoints.has(rule.checkpoint) ||
      !short(rule.entity) ||
      (rule.component != null && !short(rule.component)) ||
      (rule.field != null && (!short(rule.component) || !short(rule.field))) ||
      (comparison !== "exists" && !short(rule.field))
    )
      throw new Error(
        `Assertion ${index + 1} needs a checkpoint, valid target and one comparison.`,
      );
    if (
      (comparison === "exists" && typeof rule.exists !== "boolean") ||
      (comparison === "equals" && !scalar(rule.equals)) ||
      (["near", "lessThan", "greaterThan"].includes(comparison) &&
        !Number.isFinite(rule[comparison])) ||
      (comparison === "near" &&
        (!Number.isFinite(rule.tolerance) || rule.tolerance < 0))
    )
      throw new Error(
        `Assertion ${index + 1} has an invalid comparison value.`,
      );
  }
  if (
    [entities, components].some(
      (items) =>
        !Array.isArray(items) || items.length > 24 || !items.every(short),
    )
  )
    throw new Error(
      "Watch lists support up to 24 named entities and components.",
    );
  for (const checkpoint of checkpoints) {
    const selected = assertions.filter(
      (rule) => rule.checkpoint === checkpoint,
    );
    if (
      [
        watchNames(entities, selected, "entity"),
        watchNames(components, selected, "component"),
      ].some((items) => items.length > 24)
    )
      throw new Error(`Checkpoint ${checkpoint} exceeds the watch limit.`);
  }
  return {
    steps: ordered,
    assertions,
    clock,
    width,
    height,
    entities,
    components,
  };
}

const isInput = (step) => Boolean(step.key || step.pointer);
const watchNames = (explicit, assertions, selector) => [
  ...new Set([
    ...(explicit ?? []),
    ...assertions.map((rule) => rule[selector]).filter(Boolean),
  ]),
];

function observe(snapshot, { entity, component, field }) {
  const matches = snapshot.entities.filter(
    (item) => item.name === entity || String(item.id) === entity,
  );
  if (matches.length > 1 || snapshot.ambiguous?.includes(entity))
    return { error: "Entity name is ambiguous. Use its ID." };
  if (!matches.length)
    return component
      ? { error: "Entity was not found." }
      : { missing: "Entity was not found." };
  if (!component) return { actual: true };
  const fields = matches[0].componentFields;
  const names = Object.keys(fields).filter(
    (name) =>
      name === component ||
      name.endsWith(`.${component}`) ||
      matches[0].aliases?.[name]?.includes(component),
  );
  if (!names.length)
    return field
      ? { error: "Component was not found." }
      : { missing: "Component was not found." };
  if (names.length > 1)
    return { error: "Component name is ambiguous. Use its qualified name." };
  if (!field) return { actual: true };
  let value = fields[names[0]];
  const segments = field.split(".");
  for (const [index, segment] of segments.entries()) {
    if (typeof value?.$adaTestUnavailable === "string")
      return { error: value.$adaTestUnavailable };
    if (
      value === null ||
      typeof value !== "object" ||
      !Object.hasOwn(value, segment)
    )
      return index === segments.length - 1
        ? { missing: "Field was not found." }
        : { error: "A parent field on the requested path was not found." };
    value = value[segment];
  }
  if (typeof value?.$adaTestUnavailable === "string")
    return { error: value.$adaTestUnavailable };
  return { actual: value };
}

function evaluate(rule, snapshot) {
  const op = operators.find((name) => Object.hasOwn(rule, name));
  const expected = rule[op];
  const { actual, error, missing } = observe(snapshot, rule);
  const result = {
    ...rule,
    comparison: op,
    expected,
    ...(op === "exists" ? { actual: !missing } : { actual }),
  };
  if (error || (missing && op !== "exists"))
    return { ...result, status: "failed", error: error ?? missing };
  const numeric = typeof actual === "number";
  const passed = {
    equals: actual === expected,
    exists: !missing === expected,
    near: numeric && Math.abs(actual - expected) <= rule.tolerance,
    lessThan: numeric && actual < expected,
    greaterThan: numeric && actual > expected,
  }[op];
  return { ...result, status: passed ? "passed" : "failed" };
}

export async function executeScenario(preview, scenario, current) {
  const snapshots = [];
  const frames = [];
  const images = [];
  const assertions = scenario.assertions.map((rule) => ({
    ...rule,
    status: "incomplete",
  }));
  const started = performance.now();
  let status = "completed";
  let error;
  let logs = [];
  let diagnostics = [];
  let tick = 0;
  let stateBytes = 0;
  async function advanceTo(target) {
    while (tick < target) {
      const count = Math.min(60, target - tick);
      const result = await preview.message("agent-tool", {
        name: "test-step",
        count,
      });
      if (result.tick !== tick + count)
        throw new Error(
          "The Player did not acknowledge the requested game tick.",
        );
      tick = result.tick;
      current();
    }
  }
  try {
    for (const step of scenario.steps) {
      current();
      if (scenario.clock === "ticks") {
        await advanceTo(isInput(step) ? step.t - 1 : step.t);
      } else {
        let delay = step.t * 1000 - (performance.now() - started);
        while (delay > 0) {
          await new Promise((resolve) =>
            setTimeout(resolve, Math.min(50, delay)),
          );
          current();
          delay = step.t * 1000 - (performance.now() - started);
        }
      }
      if (step.key) {
        await preview.message("input", { key: step.key, phase: step.phase });
      } else if (step.pointer) {
        await preview.message("test-pointer", step.pointer);
      } else if (step.snapshot) {
        const selected = assertions.filter(
          (rule) => rule.checkpoint === step.snapshot,
        );
        const snapshot = await preview.message("agent-tool", {
          name: "test-snapshot",
          entities: watchNames(scenario.entities, selected, "entity"),
          components: watchNames(scenario.components, selected, "component"),
        });
        current();
        if (scenario.clock === "ticks" && snapshot.tick !== tick)
          throw new Error(
            "The checkpoint state belongs to a different game tick.",
          );
        stateBytes += new TextEncoder().encode(JSON.stringify(snapshot)).length;
        snapshots.push({
          checkpoint: step.snapshot,
          ...(stateBytes <= 36_000
            ? snapshot
            : { tick: snapshot.tick, truncated: true }),
        });
        for (const [index, rule] of assertions.entries())
          if (rule.checkpoint === step.snapshot)
            assertions[index] = evaluate(rule, snapshot);
      } else {
        try {
          images.push(
            await preview.message(
              "capture",
              scenario.clock === "ticks" ? { tick } : undefined,
            ),
          );
          frames.push({
            checkpoint: step.capture,
            image: images.length,
            ...(scenario.clock === "ticks" && { tick }),
          });
        } catch (failure) {
          frames.push({ checkpoint: step.capture, error: failure.message });
        }
      }
    }
    if (scenario.clock === "ticks") await advanceTo(scenario.steps.at(-1).t);
    logs = boundedRuntimeLines(await preview.message("logs"));
    diagnostics = boundedRuntimeLines(
      (await preview.message("agent-tool", { name: "runtime-diagnostics" }))
        .diagnostics,
    );
    current();
    if (diagnostics.length) status = "failed";
  } catch (failure) {
    status = runtimeStatus(failure);
    error = failure.message;
  }
  const verdict = !assertions.length
    ? null
    : assertions.some((rule) => rule.status === "failed")
      ? "failed"
      : status !== "completed" ||
          assertions.some((rule) => rule.status === "incomplete")
        ? "incomplete"
        : "passed";
  return {
    status,
    verdict,
    assertions,
    snapshots,
    frames,
    images,
    logs,
    diagnostics,
    viewport: { width: scenario.width, height: scenario.height },
    ...(error && { error }),
  };
}

export async function inTestPreview(
  studio,
  signal,
  run,
  { width = 960, height = 540, clock, suite = false } = {},
) {
  signal?.throwIfAborted();
  const document = studio.document;
  const session = studio.session?.id;
  const owner = identity(studio);
  const account = studio.account?.id;
  const workspace = studio.workspace?.id;
  const generation = document.contentGeneration;
  const snapshot = runnable(studio.snapshot);
  const scene = scenePath(snapshot);
  const revision = await sceneRevision(snapshot);
  const runID = crypto.randomUUID();
  const context = { runID, generation, sceneRevision: revision, scene };
  const deadline = performance.now() + 150_000;
  const stale = () =>
    studio.document !== document ||
    document.contentGeneration !== generation ||
    studio.session?.id !== session ||
    identity(studio) !== owner ||
    studio.account?.id !== account ||
    studio.workspace?.id !== workspace ||
    scenePath(studio.snapshot) !== scene;
  const validateOwner = () => {
    if (stale())
      throw new DOMException(
        "The project, scene or conversation changed during testing.",
        "StaleRevisionError",
      );
  };
  const current = () => {
    validateOwner();
    signal?.throwIfAborted();
    if (performance.now() >= deadline)
      throw new DOMException(
        "The test run reached its time limit.",
        "TimeoutError",
      );
  };
  try {
    current();
  } catch (error) {
    return { ...context, status: runtimeStatus(error), error: error.message };
  }
  if (activeTests.has(studio))
    return {
      ...context,
      status: "busy",
      error: "A Playground test is already running.",
    };
  const container = window.document.createElement("div");
  container.setAttribute("aria-hidden", "true");
  Object.assign(container.style, {
    position: "fixed",
    inset: "0 auto auto 0",
    width: `${width}px`,
    height: `${height}px`,
    pointerEvents: "none",
    opacity: "0",
  });
  window.document.body.append(container);
  const preview = new Preview(() => {}, false, {
    fixedTicks: clock === "ticks",
    suite,
  });
  preview.host = container;
  activeTests.add(studio);
  let interrupted;
  const check = () => {
    try {
      current();
    } catch (error) {
      interrupted = error;
      preview.stop();
    }
  };
  const timer = setInterval(check, 75);
  signal?.addEventListener("abort", check, { once: true });
  try {
    await preview.load(
      snapshot,
      previewConfig(studio.config, studio.repository?.current),
    );
    current();
    const capabilities = await testingCapabilities({ preview });
    current();
    if (!capabilities[suite ? "adaScriptTests" : "playScenarios"])
      return {
        ...context,
        status: "unavailable",
        error: "Update AdaPlayer to enable this testing action.",
      };
    const result = await run(preview, current);
    validateOwner();
    if (interrupted)
      return {
        ...context,
        ...result,
        status: runtimeStatus(interrupted),
        verdict: result.verdict === "passed" ? "incomplete" : result.verdict,
        error: interrupted.message,
      };
    return { ...context, ...result };
  } catch (failure) {
    const error = interrupted ?? failure;
    return { ...context, status: runtimeStatus(error), error: error.message };
  } finally {
    clearInterval(timer);
    signal?.removeEventListener("abort", check);
    preview.dispose();
    container.remove();
    activeTests.delete(studio);
  }
}

export async function runPlayScenario(studio, args, signal) {
  const scenario = parseScenario(args);
  if (scenario.steps.some((step) => step.capture) && !studio.model?.vision)
    throw new Error(
      "This model does not support images. Remove capture steps to run state assertions.",
    );
  const result = await inTestPreview(
    studio,
    signal,
    (preview, current) => executeScenario(preview, scenario, current),
    scenario,
  );
  if (!result.assertions && scenario.assertions.length) {
    result.assertions = scenario.assertions.map((rule) => ({
      ...rule,
      status: "incomplete",
    }));
    result.verdict = "incomplete";
  }
  return result;
}

export async function executeScriptTests(preview, { filter } = {}, current) {
  current();
  if (
    filter !== undefined &&
    (typeof filter !== "string" ||
      new TextEncoder().encode(filter).length > 120)
  )
    throw new Error(
      "An AdaScript test filter must be a string of at most 120 bytes.",
    );
  const result = await preview.message("agent-tool", {
    name: "script-tests",
    ...(filter !== undefined && { filter }),
  });
  current();
  return result;
}
