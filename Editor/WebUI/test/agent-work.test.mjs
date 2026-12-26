import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { Document, file, scene, template } from "../src/documents.js";
import { mergeTeam } from "../src/team-proposals.js";
import { runAgent, runTool } from "../src/agent.js";
import { Studio } from "../src/studio.js";

const endpoint = "/v1/ai/chatgpt-plan";
const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);

function fixture() {
  globalThis.window = { addEventListener() {} };
  const s = new Studio();
  s.document = new Document(template(3));
  s.workspace = { id: "level" };
  s.account = { id: "owner" };
  s.config = {
    chatGPTPlan: true,
    localChatGPTPlan: true,
    localAgentLoop: true,
  };
  s.changed = () => {};
  s.save = async () => {};
  s.fail = (error) => {
    throw error;
  };
  return s;
}

test("a completed local turn retains one run and its actual tool event", async () => {
  const s = fixture();
  const invoke = {
    type: "invoke",
    ticket: "ticket",
    call: {
      id: "inspect",
      type: "function",
      function: { name: "editor_project_context", arguments: "{}" },
    },
  };
  globalThis.fetch = async (path) => {
    if (path === "./agent-resources.json")
      return Response.json({ contract, skills: [] });
    if (path === endpoint)
      return Response.json({
        status: "connected",
        connectionID: "one",
        accountID: "owner",
      });
    if (path.endsWith("/models"))
      return Response.json({
        id: "local-chatgpt-plan",
        connectionID: "one",
        hosted: true,
        transport: "chatgpt-plan",
        models: [{ id: "fixture", tools: true }],
      });
    if (path.endsWith("/tool-check") || path.endsWith("/tool-result"))
      return Response.json({ accepted: true });
    assert.equal(path, endpoint + "/generate");
    return new Response(
      [invoke, { type: "text", text: "Ready" }, { type: "complete" }]
        .map((event) => `data: ${JSON.stringify(event)}\n\n`)
        .join(""),
    );
  };
  await s.chatGPTPlan.refresh();
  s.billingMode = "chatgpt-plan";
  s.providerID = "local-chatgpt-plan";
  s.modelID = "fixture";
  assert.equal(await runAgent(s, "Inspect this project"), true);
  const run = s.chat.events.find((event) => event.type === "run");
  assert.ok(run, "Completed run is missing from history");
  assert.equal(run.status, "done");
  assert.ok(run.elapsed >= 0);
  const tool = s.chat.events.find((event) => event.type === "tool");
  assert.equal(tool.runID, run.id);
  assert.equal(tool.name, "editor_project_context");
});

test("a plan update can propose an explicit approval without editing files", async () => {
  const s = fixture();
  const revision = s.document.contentGeneration;
  await runTool(s, "editor_plan_update", {
    goal: "Prototype a laboratory",
    assumptions: ["The camera is third-person"],
    steps: [{ title: "Connect a terminal", status: "pending" }],
  });
  assert.equal(s.document.contentGeneration, revision);
  assert.ok(s.session.planProposal, "Plan has no reviewable proposal");
  assert.equal(s.session.planProposal.status, "ready");
});

test("team proposals apply through one local coordinator transaction and Undo", async () => {
  const s = fixture();
  s.config.localAgentTeam = true;
  const entity = s.scene.entities[0];
  const proposals = [
    {
      role: "code",
      files: [
        { path: "Sources/Terminal.ada", content: "// Terminal implementation" },
      ],
      operations: [],
    },
    {
      role: "scene",
      files: [],
      operations: [
        { op: "renameEntity", entityID: entity.id, name: "Team result" },
      ],
    },
  ];
  let receipt;
  globalThis.fetch = async (path, request) => {
    if (path === "./agent-resources.json")
      return Response.json({ contract, skills: [] });
    if (path === endpoint)
      return Response.json({
        status: "connected",
        connectionID: "one",
        accountID: "owner",
      });
    if (path.endsWith("/models"))
      return Response.json({
        id: "local-chatgpt-plan",
        connectionID: "one",
        hosted: true,
        transport: "chatgpt-plan",
        models: [{ id: "fixture", tools: true }],
      });
    if (path.endsWith("/tool-check")) return Response.json({ accepted: true });
    if (path.endsWith("/tool-result")) {
      receipt = JSON.parse(request.body);
      return Response.json({ accepted: true });
    }
    assert.equal(path, endpoint + "/generate");
    const body = JSON.parse(request.body);
    assert.deepEqual(
      body.loop.team.map(({ role }) => role),
      ["code", "scene"],
    );
    assert.equal(body.loop.team[1].context[0].id, entity.id);
    const events = [
      { type: "team-worker", role: "code", status: "running" },
      { type: "team-worker", role: "scene", status: "running" },
      { type: "team-worker", role: "code", status: "done", elapsed: 200 },
      { type: "team-worker", role: "scene", status: "done", elapsed: 200 },
      { type: "team-proposals", proposals },
      {
        type: "invoke",
        ticket: "apply",
        call: {
          type: "function",
          id: "commit",
          function: {
            name: "editor_project_apply",
            arguments: JSON.stringify({
              expectedGeneration: 0,
              files: [],
              operations: [],
            }),
          },
        },
      },
      { type: "text", text: "Merged" },
      { type: "complete" },
    ];
    return new Response(
      events.map((event) => `data: ${JSON.stringify(event)}\n\n`).join(""),
    );
  };
  await s.chatGPTPlan.refresh();
  s.billingMode = "chatgpt-plan";
  s.providerID = "local-chatgpt-plan";
  s.modelID = "fixture";
  await runTool(s, "editor_plan_update", {
    goal: "Prototype a laboratory",
    steps: [{ title: "Connect a terminal", status: "pending" }],
    team: [
      {
        role: "code",
        task: "Write terminal logic",
        targets: ["Sources/Terminal.ada"],
      },
      { role: "scene", task: "Label the scene object", targets: [entity.id] },
    ],
  });
  const plan = s.session.planProposal;
  const outOfScope = structuredClone(proposals);
  outOfScope[0].files[0].path = "Sources/Other.ada";
  assert.throws(
    () => mergeTeam(s, plan, outOfScope),
    /Invalid project transaction/,
  );
  const overlap = [proposals[0], proposals[0]];
  assert.throws(
    () => mergeTeam(s, plan, overlap),
    /Invalid project transaction/,
  );
  s.updateChat((chat) => {
    chat.sessions[0].planProposal.status = "running";
  });
  assert.equal(await runAgent(s, plan.goal, { approvedPlan: plan }), true);
  assert.equal(receipt.failed, false, receipt?.output);
  assert.ok(file(s.snapshot, "Sources/Terminal.ada"));
  assert.equal(scene(s.snapshot).entities[0].name, "Team result");
  assert.equal(s.document.undoStack.length, 1);
  assert.throws(() => mergeTeam(s, plan, proposals), /Project changed/);
  s.document.undo();
  assert.equal(file(s.snapshot, "Sources/Terminal.ada"), undefined);
  assert.equal(scene(s.snapshot).entities[0].name, entity.name);
});
