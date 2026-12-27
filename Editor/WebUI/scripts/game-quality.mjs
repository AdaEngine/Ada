// Offline contributor tool. Keep private expectations out of the agent bundle.
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { isDeepStrictEqual } from "node:util";

const read = (file) =>
  JSON.parse(readFileSync(file, "utf8").replace(/^\uFEFF/, ""));
const hosts = ["playground", "studio"];
const versions = ["baseline", "candidate"];
const briefs = read(
  new URL(
    "../../../specs/046-playground-one-shot-3d/briefs.json",
    import.meta.url,
  ),
);
export const cases = [
  ...briefs.map(({ id, family, en, check }) => ({
    id,
    family,
    prompt: en,
    check,
  })),
  {
    id: "crossing-2d",
    family: "unfamiliar",
    prompt:
      "Build a 2D game where I steer a mail cart across a busy yard. A moving crate knocks me back to the last safe island. Deliver the parcel at the far fence, then let me try again.",
    check:
      "Move, release and reverse. Hit a crate after an island, recover there, then time a safe crossing. Reach the fence with the parcel and replay.",
  },
  {
    id: "return-3d",
    family: "unfamiliar",
    prompt:
      "Make a 3D game where I take a lantern from a camp to a hill shrine. I can choose a winding bridge or a short trail with a swinging barrier. Bring the lit lantern back to camp to win. Let me play again.",
    check:
      "Try both routes. Returning unlit and staying at the shrine cannot win. The barrier must affect travel. Light the lantern, return and replay.",
  },
];
const checks = [
  "controls",
  "rule",
  "nearMiss",
  "feedback",
  "outcome",
  "restart",
  "replay",
];
const fields = [
  "provider",
  "model",
  "startingProjects",
  "permissions",
  "hardware",
  "runtime",
  "budget",
];
const nonempty = (s) => typeof s === "string" && s.trim().length > 0;
const order = (n) => (n % 2 ? [...versions].reverse() : [...versions]);
const humanCases = [...new Set(briefs.map((b) => b.family))].map(
  (f) => briefs.find((b) => b.family === f).id,
);

export function worksheet() {
  const trials = [],
    playtests = [],
    conditions = {};
  for (const [h, host] of hosts.entries()) {
    const settings = Object.fromEntries(
      ["build", ...fields].map((k) => [k, ""]),
    );
    conditions[host] = {
      baseline: { ...settings },
      candidate: { ...settings },
    };
    for (const [i, id] of humanCases.entries()) {
      playtests.push({
        host,
        id,
        order: order(i + h),
        participant: "",
        blind: null,
        help: "",
        retries: null,
        decisiveAction: "",
        preference: "",
        factor: "",
        reason: "",
      });
    }
  }
  const sequence = [cases[0], cases[6], ...cases.slice(1, 6), cases[7]];
  for (const [i, { id }] of sequence.entries()) {
    for (const [h, host] of hosts.entries()) {
      for (const version of order(i + h)) {
        trials.push({
          host,
          id,
          version,
          repeat: 1,
          status: "missing",
          project: "",
          revision: "",
          observedRevision: "",
          cold: null,
          corrected: null,
          repairs: [],
          actions: "",
          observed: "",
          evidence: "",
          checks: Object.fromEntries(checks.map((k) => [k, null])),
          bypass: null,
          presentation: "",
          firstPlayableMs: null,
          replyMs: null,
          rounds: null,
          credits: null,
        });
      }
    }
  }
  return { cases: structuredClone(cases), conditions, trials, playtests };
}

// A controlled flat course has a far ledge at Z=3. The trace walks without
// jumping, resets to spawn, jumps over the gap, then lands on the ledge.
function gapControl(host, shots) {
  const positions = shots.map((shot) => {
    const players = shot.entities?.filter((e) => e.name === "Player");
    if (players?.length !== 1) return;
    const fields = players[0].componentFields;
    return (fields?.["AdaTransform.Transform"] ?? fields?.Transform)?.position;
  });
  const labels = shots.map((s) => (host === "studio" ? s.label : s.checkpoint));
  const result = { host, kind: "control", passed: false };
  if (
    !isDeepStrictEqual(labels, ["walk", "reset", "jump", "land"]) ||
    !positions.every(
      (p) => Array.isArray(p) && p.length === 3 && p.every(Number.isFinite),
    )
  )
    return { ...result, reason: "Expected four Player observations" };
  const [walk, reset, jump, land] = positions;
  const shortcut = walk[2] >= 3;
  const passed =
    !shortcut &&
    walk[2] > 0 &&
    reset.every((n) => Math.abs(n) < 0.05) &&
    jump[1] > 0.5 &&
    jump[2] > 0 &&
    jump[2] < 3 &&
    land[2] >= 3 &&
    Math.abs(land[1]) < 0.05;
  return { ...result, passed, shortcut, positions };
}

// The saved collection controls expose a 200-unit progress bar, including at victory.
// Desktop samples by time and may see the same value for several consecutive frames.
export function control(host, report, count, revision, observedRevision) {
  const failed = (reason) => ({ host, kind: "control", passed: false, reason });
  if (
    !hosts.includes(host) ||
    (count !== "jump" && (!Number.isInteger(count) || count < 2 || count > 10))
  )
    throw Error("Expected host and collection size 2–10 or jump");
  if (!nonempty(revision) || revision !== observedRevision)
    return failed("Missing or stale project revision");
  const valid =
    host === "studio"
      ? report.verification?.stateRead === true &&
        Number.isInteger(report.inputEventsSent) &&
        report.inputEventsSent > 0 &&
        report.scriptErrorCount === 0 &&
        report.errors?.length === 0
      : report.verdict === "passed" &&
        report.sceneRevision === revision &&
        report.assertions?.length > 0 &&
        report.assertions.every(
          (a) => a.status === "passed" && a.actual !== undefined,
        );
  if (
    !valid ||
    report.status !== "completed" ||
    report.diagnostics?.length !== 0 ||
    !report.snapshots?.length
  )
    return failed("Missing or interrupted Play evidence");
  // Studio appends a final snapshot even when the last timed step was a snapshot.
  const shots =
    host === "studio" && report.snapshots.at(-1)?.label === "final"
      ? report.snapshots.slice(0, -1)
      : report.snapshots;
  let previous = -1;
  for (const shot of shots) {
    const time = host === "studio" ? shot.t : shot.tick;
    if (!Number.isFinite(time) || time <= previous)
      return failed("Unordered snapshots");
    previous = time;
  }
  if (count === "jump") return gapControl(host, shots);
  const scores = [];
  let initialGoal;
  for (const shot of shots) {
    const time = host === "studio" ? shot.t : shot.tick;
    const matches = shot.entities
      ?.map((e) => e.componentFields?.["quest.display"])
      .filter(Boolean);
    if (matches?.length !== 1) return failed("Missing or ambiguous display");
    const { fill, finished, goal, progress, won } = matches[0];
    initialGoal ??= goal;
    const score = Math.round((count * fill) / 200);
    if (
      !Number.isFinite(fill) ||
      score < 0 ||
      score > count ||
      Math.abs(fill - (200 * score) / count) > 0.01 ||
      (["retry", "again"].includes(shot.checkpoint ?? shot.label) &&
        score !== 0) ||
      finished !== (score === count) ||
      (won !== undefined && won !== finished) ||
      !nonempty(goal) ||
      (finished
        ? goal === initialGoal
        : goal !== initialGoal || progress !== score + " / " + count)
    )
      return failed("Wrong progress or outcome at " + time);
    if (scores.at(-1) !== score) scores.push(score);
  }
  const expected = [...Array.from({ length: count + 1 }, (_, i) => i), 0, 1];
  if (!isDeepStrictEqual(scores.slice(0, expected.length), expected))
    return failed("Expected " + expected + " but observed " + scores);
  // Elapsed-time input can reach more than one item before the next restart.
  for (let i = expected.length; i < scores.length; i++) {
    if (scores[i] === 0 && i === scores.length - 1) break;
    if (scores[i] !== scores[i - 1] + 1) return failed("Broken second round");
  }
  return { kind: "control", host, passed: true, scores };
}

function verdict(row) {
  if (!row || row.status === "missing") return { status: "missing" };
  const {
    status,
    revision,
    observedRevision,
    evidence,
    actions,
    observed,
    corrected,
    bypass,
  } = row;
  const details = { ...row, shortcut: null };
  if (!nonempty(evidence) || !nonempty(observed))
    return { ...details, status: "unverified", reason: "missing evidence" };
  if (status !== "completed") return details;
  details.playable =
    nonempty(revision) && revision === observedRevision && nonempty(actions);
  if (!details.playable)
    return {
      ...details,
      status: "unverified",
      reason: "missing actions or stale revision",
    };
  const failures = checks.filter((k) => row.checks?.[k] === false);
  if (bypass === true && !failures.includes("rule")) failures.push("rule");
  if (corrected === true) failures.push("creator correction");
  if (failures.length)
    return {
      ...details,
      status: "failed",
      shortcut: typeof bypass === "boolean" ? bypass : null,
      failures,
    };
  if (
    !checks.every((k) => row.checks?.[k] === true) ||
    corrected !== false ||
    bypass !== false
  )
    return { ...details, status: "unverified", reason: "missing checks" };
  return { ...details, status: "passed", shortcut: false };
}

function playReport(sheet, host, pairs) {
  const sessions = sheet.playtests.filter(
    (s) => s.host === host && s.participant,
  );
  const valid = sessions.filter((s) => {
    const i = humanCases.indexOf(s.id);
    return (
      i >= 0 &&
      pairs[s.id].matched &&
      versions.every((v) => pairs[s.id][v].playable) &&
      s.blind === true &&
      isDeepStrictEqual(s.order, order(i + hosts.indexOf(host))) &&
      [s.help, s.decisiveAction, s.reason, s.participant].every(nonempty) &&
      Number.isInteger(s.retries) &&
      s.retries >= 0 &&
      [...versions, "tie", "neither"].includes(s.preference)
    );
  });
  const chosen = (version) =>
    valid.filter(
      (s) =>
        s.preference === version &&
        ["controls", "decision", "retry"].includes(s.factor),
    ).length;
  let status = sessions.length ? "inconclusive" : "unassessed";
  if (
    valid.length === 3 &&
    new Set(valid.map((s) => s.id)).size === 3 &&
    sessions.length === 3
  ) {
    if (chosen("candidate") >= 2) status = "positive";
    if (chosen("baseline") >= 2) status = "negative";
  }
  return {
    status,
    participants: new Set(valid.map((s) => s.participant)).size,
    sessions,
  };
}
function summarize(host, sheet, rows) {
  const conditions = sheet.conditions[host];
  const { baseline: a, candidate: b } = conditions;
  const same =
    nonempty(a.build) &&
    nonempty(b.build) &&
    a.build !== b.build &&
    fields.every((k) => nonempty(a[k]) && a[k] === b[k]);
  const counts = () => ({ core: 0, unfamiliar: 0, shortcuts: 0 });
  const result = {
    conditions,
    conditionsMatch: same,
    baseline: counts(),
    candidate: counts(),
    cases: {},
    missing: 0,
    regressions: [],
  };
  function pair(id, repeat) {
    const [baseline, candidate] = versions.map((v) =>
      verdict(rows.get([host, id, v, repeat].join("/"))),
    );
    const matched =
      same &&
      [baseline, candidate].every((r) =>
        ["failed", "interrupted", "passed"].includes(r.status),
      );
    const comparableTime =
      matched &&
      typeof baseline.cold === "boolean" &&
      baseline.cold === candidate.cold;
    const passDelta =
      Number(candidate.status === "passed") -
      Number(baseline.status === "passed");
    const shortcutDelta = [baseline, candidate].every(
      (r) => typeof r.shortcut === "boolean",
    )
      ? Number(candidate.shortcut) - Number(baseline.shortcut)
      : null;
    return {
      baseline,
      candidate,
      matched,
      comparableTime,
      change: matched ? [passDelta, shortcutDelta] : null,
    };
  }
  for (const { id, family } of cases) {
    const primary = pair(id, 1);
    const repeats = [pair(id, 2), pair(id, 3)];
    for (const version of versions) {
      const entry = primary[version];
      if (entry.status === "missing") result.missing++;
      if (entry.status === "passed")
        result[version][family === "unfamiliar" ? "unfamiliar" : "core"]++;
      if (entry.shortcut) result[version].shortcuts++;
    }
    const change = primary.change;
    if (change && (change[0] < 0 || change[1] > 0)) result.regressions.push(id);
    const repeatable =
      change?.some(Boolean) &&
      change[1] !== null &&
      repeats.every((p) => p.matched && p.change[1] !== null)
        ? repeats.some((p) => isDeepStrictEqual(p.change, change))
        : null;
    result.cases[id] = {
      family,
      ...primary,
      repeatable,
      repeats: repeats.filter((p) =>
        versions.some((v) => p[v].status !== "missing"),
      ),
    };
  }
  const { baseline, candidate } = result;
  result.complete = Object.values(result.cases).every((p) => p.matched);
  result.targetMet = result.complete
    ? candidate.core >= 5 && candidate.unfamiliar === 2
    : null;
  result.improved = result.complete
    ? candidate.core >= baseline.core &&
      candidate.unfamiliar >= baseline.unfamiliar &&
      candidate.shortcuts <= baseline.shortcuts &&
      (candidate.core > baseline.core ||
        candidate.unfamiliar > baseline.unfamiliar ||
        candidate.shortcuts < baseline.shortcuts) &&
      Object.values(result.cases).every((p) => p.change[1] !== null)
    : null;
  result.playtests = playReport(sheet, host, result.cases);
  return result;
}

export function compare(sheet) {
  if (!isDeepStrictEqual(cases, sheet.cases))
    throw Error("Changed prompts or expectations");
  const rows = new Map(),
    projects = new Set();
  for (const row of sheet.trials) {
    const { host, id, version, repeat, status, project } = row;
    if (
      !hosts.includes(host) ||
      !cases.some((c) => c.id === id) ||
      !versions.includes(version) ||
      ![1, 2, 3].includes(repeat) ||
      !["missing", "completed", "interrupted", "failed", "unverified"].includes(
        status,
      )
    )
      throw Error("Invalid trial");
    const key = [host, id, version, repeat].join("/");
    if (rows.has(key)) throw Error("duplicate trial " + key);
    if (status !== "missing") {
      if (!nonempty(project) || projects.has(project))
        throw Error("Use a unique disposable project for " + key);
      projects.add(project);
    }
    rows.set(key, row);
  }
  return Object.fromEntries(
    hosts.map((host) => [host, summarize(host, sheet, rows)]),
  );
}

if (import.meta.main) {
  const [command, file, host, count, revision, observedRevision] =
    process.argv.slice(2);
  if (command === "init" && file) {
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, JSON.stringify(worksheet(), null, 2) + "\n", {
      flag: "wx",
    });
    console.log("Created " + file);
  } else if (command === "report" && file) {
    console.log(JSON.stringify(compare(read(file)), null, 2));
  } else if (command === "control" && file) {
    const result = control(
      host,
      read(file),
      count === "jump" ? count : Number(count),
      revision,
      observedRevision,
    );
    console.log(JSON.stringify(result));
    if (!result.passed) process.exitCode = 1;
  } else
    throw Error(
      "Use init FILE, report FILE, or control FILE playground|studio COUNT|jump START_REV END_REV",
    );
}
