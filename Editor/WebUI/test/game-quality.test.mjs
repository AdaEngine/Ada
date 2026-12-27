import assert from "node:assert/strict";
import { test } from "node:test";
import {
  worksheet,
  compare,
  control,
  cases,
} from "../scripts/game-quality.mjs";

function archive(host) {
  const values = [0, 1, 1, 2, 3, 3, 0, 1];
  return {
    status: "completed",
    diagnostics: [],
    errors: [],
    scriptErrorCount: 0,
    inputEventsSent: 6,
    assertions: [{ status: "passed", actual: 0 }],
    ...(host === "studio"
      ? { verification: { stateRead: true } }
      : { verdict: "passed", sceneRevision: "A" }),
    snapshots: values.map((score, i) => ({
      ...(host === "studio" ? { t: i } : { tick: i }),
      entities: [
        {
          componentFields: {
            "quest.display": {
              fill: (score * 200) / 3,
              finished: score === 3,
              progress: score === 3 ? "Retry" : score + " / 3",
              goal: score === 3 ? "Victory" : "Collect",
            },
          },
        },
      ],
    })),
  };
}

for (const host of ["playground", "studio"]) {
  test(
    host + " straight collection is valid, mutations break the control",
    () => {
      const report = archive(host);
      const assess = () => control(host, report, 3, "A", "A");
      const shots = report.snapshots;
      const field = (i) =>
        shots[i].entities[0].componentFields["quest.display"];
      for (const [index, patch] of [
        [1, { progress: "2 / 3", fill: 400 / 3 }],
        [3, { finished: true }],
        [6, { fill: 200 }],
        [7, { progress: "0 / 3", fill: 0 }],
        [4, { won: false }],
      ]) {
        const original = { ...field(index) };
        Object.assign(field(index), patch);
        assert.equal(assess().passed, false);
        shots[index].entities[0].componentFields["quest.display"] = original;
        assert.equal(assess().passed, true);
      }
      // A second restart was included in the firefly playthrough.
      shots.push({ ...structuredClone(shots[0]), t: 9, tick: 9 });
      assert.equal(assess().passed, true, "second reset");
      shots.splice(3, 1);
      assert.equal(assess().passed, false);
      report.snapshots = [];
      assert.equal(assess().passed, false);
    },
  );
}

test("interrupted games cannot inflate preference or hide bypasses", () => {
  const sheet = experiment();
  const [base, candidate] = sheet.trials;
  base.bypass = true;
  candidate.status = "interrupted";
  sheet.trials.find(
    (t) =>
      t.host === "playground" &&
      t.id === "collect-ice" &&
      t.version === "baseline",
  ).checks.restart = false;
  for (const s of sheet.playtests)
    Object.assign(s, {
      participant: "B",
      blind: true,
      preference: "candidate",
      reason: "better steering",
      factor: "controls",
      help: "none",
      retries: 0,
      decisiveAction: "turned",
    });
  const result = compare(sheet).playground;
  assert.notEqual(result.improved, true);
  assert.equal(result.playtests.status, "inconclusive");
  assert.equal(result.cases[base.id].change[1], null);
});

for (const host of ["playground", "studio"]) {
  test(host + " rejects stale and missing control evidence", () => {
    const report = archive(host);
    assert.equal(control(host, report, 3, "A", "B").passed, false);
    report.assertions = [];
    report.inputEventsSent = 0;
    assert.equal(control(host, report, 3, "A", "A").passed, false);
  });
  test(
    host + " detects walking past a required jump and verifies recovery",
    () => {
      const report = archive(host);
      const samples = [
        ["walk", 0, 1],
        ["reset", 0, 0],
        ["jump", 1, 2],
        ["land", 0, 4],
      ];
      if (host === "studio") samples.push(["final", 0, 4]);
      report.snapshots = samples.map(([label, y, z], i) => ({
        ...(host === "studio"
          ? { t: i, label }
          : { tick: i, checkpoint: label }),
        entities: [
          {
            name: "Player",
            componentFields: {
              "AdaTransform.Transform": { position: [0, y, z] },
            },
          },
        ],
      }));
      if (host === "studio") report.snapshots.at(-1).t = 3;
      const check = () => control(host, report, "jump", "A", "A");
      const walk =
        report.snapshots[0].entities[0].componentFields[
          "AdaTransform.Transform"
        ].position;
      assert.equal(check().passed, true);
      walk[2] = 4;
      assert.equal(check().passed, false);
      assert.equal(check().shortcut, true);
      walk[2] = 1;
      assert.equal(check().passed, true);
    },
  );
}

test("unobserved shortcuts prevent a positive comparison", () => {
  const sheet = experiment();
  for (const row of sheet.trials) {
    if (row.id === "collect-forest") {
      row.checks.restart = false;
      if (row.version === "candidate") row.bypass = null;
    }
    if (row.id === "collect-ice" && row.version === "baseline")
      row.checks.restart = false;
  }
  assert.notEqual(compare(sheet).studio.improved, true);
});

function experiment() {
  const sheet = worksheet();
  for (const [i, row] of sheet.trials.entries()) {
    const settings = sheet.conditions[row.host][row.version];
    for (const field of Object.keys(settings))
      settings[field] = field === "build" ? row.version : field;
    Object.assign(row, {
      status: "completed",
      revision: "r1",
      observedRevision: "r1",
      project: "game" + i,
      evidence: "trace" + i,
      corrected: false,
      bypass: false,
      cold: false,
      actions: "steer",
      observed: "player turned",
      repairs: [],
    });
    for (const check of Object.keys(row.checks)) row.checks[check] = true;
  }
  return sheet;
}
test("English only, eight pilot rows, missing games are never passes", () => {
  const sheet = worksheet();
  assert.equal(sheet.trials.length, 32);
  assert.deepEqual(
    new Set(sheet.trials.slice(0, 8).map((t) => t.id)),
    new Set(["collect-forest", "crossing-2d"]),
  );
  assert.equal(cases.length, 8);
  assert.ok(cases.every((c) => c.prompt && !/[а-яё]/i.test(c.prompt) && !c.ru));
  const result = compare(sheet);
  for (const host of ["playground", "studio"]) {
    assert.equal(result[host].missing, 16);
    assert.equal(result[host].improved, null);
    assert.equal(result[host].playtests.status, "unassessed");
  }
  sheet.trials.push(sheet.trials[0]);
  assert.throws(() => compare(sheet), /duplicate/);
});
test("a required jump bypass fails the rule, holding W alone is no penalty", () => {
  const sheet = experiment();
  const base = sheet.trials.find(
    (t) =>
      t.id === "parkour-lava" &&
      t.version === "baseline" &&
      t.host === "playground",
  );
  const clean = compare(sheet);
  assert.equal(clean.playground.baseline.core, 6);
  assert.equal(clean.playground.baseline.unfamiliar, 2);
  assert.equal(clean.playground.improved, false);
  base.bypass = true;
  const report = compare(sheet);
  assert.equal(report.playground.improved, true);
  assert.equal(report.playground.baseline.shortcuts, 1);
  assert.equal(report.playground.baseline.core, 5);
  assert.equal(report.studio.improved, false);
  base.observedRevision = "stale";
  assert.equal(compare(sheet).playground.baseline.shortcuts, 0);
  assert.equal(compare(sheet).playground.improved, null);
});
test("retain first attempts, separate repeats and reveal regressions", () => {
  const sheet = experiment();
  const group = sheet.trials.filter(
    (t) => t.host === "studio" && t.id === "collect-forest",
  );
  group.find((t) => t.version === "baseline").checks.restart = false;
  for (const repeat of [2, 3])
    for (const t of group)
      sheet.trials.push({
        ...structuredClone(t),
        repeat,
        project: t.project + "-" + repeat,
      });
  const result = compare(sheet).studio;
  assert.equal(result.baseline.core, 5);
  assert.equal(result.cases["collect-forest"].repeatable, true);
  const challenge = sheet.trials.find(
    (t) =>
      t.host === "studio" &&
      t.version === "candidate" &&
      t.id === "crossing-2d",
  );
  challenge.status = "interrupted";
  assert.equal(compare(sheet).studio.candidate.unfamiliar, 1);
  assert.equal(compare(sheet).studio.improved, false);
  assert.ok(compare(sheet).studio.regressions.includes(challenge.id));
  sheet.conditions.studio.candidate.model = "mismatch";
  assert.equal(compare(sheet).studio.improved, null);
  assert.equal(compare(sheet).studio.cases["collect-forest"].repeatable, null);
});
test("control records, changed cases, duplicate projects and self reports cannot pass", () => {
  const sheet = experiment();
  const [first, second] = sheet.trials;
  first.status = "control";
  assert.throws(() => compare(sheet));
  first.status = "completed";
  first.project = second.project;
  assert.throws(() => compare(sheet));
  first.project = "fresh";
  first.checks = {};
  assert.equal(compare(sheet)[first.host].improved, null);
  sheet.cases[0].prompt += " changed";
  assert.throws(() => compare(sheet));
});
test("interrupted attempts cannot be credited as a shortcut fix", () => {
  const sheet = experiment();
  const [baseline, candidate] = sheet.trials;
  baseline.bypass = true;
  candidate.status = "interrupted";
  assert.notEqual(compare(sheet).playground.improved, true);
});

test("human preferences require observations for all three blinded pairs", () => {
  const sheet = experiment();
  const sessions = sheet.playtests.filter((t) => t.host === "studio");
  for (const s of sessions)
    Object.assign(s, {
      participant: "A",
      blind: true,
      preference: "candidate",
      reason: "better steering",
      factor: "controls",
      help: "none",
      retries: 0,
      decisiveAction: "turned",
    });
  sessions[2].preference = "neither";
  assert.equal(compare(sheet).studio.playtests.status, "positive");
  assert.equal(compare(sheet).studio.playtests.participants, 1);
  sessions[0].blind = false;
  assert.equal(compare(sheet).studio.playtests.status, "inconclusive");
});
