import assert from "node:assert/strict";
import test from "node:test";
import { priorWork, localTurn } from "../src/local-loop.js";
import { identity } from "../src/chat.js";

test("Store proposals survive the saved conversation, not another owner or success", () => {
  const id = "store3d/station/control_console,animated_gate";
  const history = [
    {
      role: "user",
      content: "Find a terminal and a gate",
      agentIdentity: "owner",
    },
    {
      role: "assistant",
      agentIdentity: "owner",
      toolCalls: [
        {
          id: "find",
          function: {
            name: "editor_examples_read",
            arguments: JSON.stringify({ id }),
          },
        },
      ],
    },
    {
      role: "tool",
      toolCallID: "find",
      content: JSON.stringify({ id, store: { assets: [] } }),
    },
    {
      role: "assistant",
      agentIdentity: "owner",
      toolCalls: [
        {
          id: "write",
          function: { name: "editor_project_apply", arguments: "{}" },
        },
      ],
    },
    {
      role: "tool",
      toolCallID: "write",
      content: '{"error":"missing reference"}',
    },
    { role: "user", content: "Continue" },
  ];
  assert.equal(
    priorWork(
      [{ role: "user", content: "other account" }, history.at(-1)],
      "owner",
    ).previousGoal,
    "",
  );
  const restored = JSON.parse(JSON.stringify(history));
  const prior = priorWork(restored, "owner");
  assert.deepEqual(prior.candidates, [id]);
  assert.equal(prior.evidence[0][1], "failed");
  assert.deepEqual(priorWork(restored, "another").candidates, []);
  restored[4].content = '{"generation":7,"store":{"used":["control_console"]}}';
  const applied = priorWork(restored, "owner");
  assert.deepEqual(applied.candidates, []);
  assert.equal(applied.evidence[0][2], 7);
});

test("stale project, tab cancellation and owner changes prevent browser invocation", async () => {
  for (const change of [
    "revision",
    "during read",
    "conversation",
    "project",
    "owner",
    "abort",
    "mode",
  ]) {
    const controller = new AbortController();
    const document = { snapshot: { messages: [] }, contentGeneration: 2 };
    const connection = {
      connectionID: "abc",
      accountID: "owner",
      status: "connected",
    };
    const studio = {
      document,
      account: { id: "owner" },
      workspace: { id: "world" },
      session: { id: "chat", mode: "build" },
      billingMode: "chatgpt-plan",
      chatGPTPlan: { connection },
      providerID: "local",
      modelID: "model",
    };
    const turn = localTurn(
      studio,
      document,
      structuredClone(studio.session),
      identity(studio),
      connection,
      controller.signal,
      [],
    );
    if (change === "revision") document.contentGeneration++;
    if (change === "conversation") studio.session.id = "other";
    if (change === "project") studio.workspace.id = "elsewhere";
    if (change === "owner") studio.account.id = "second";
    if (change === "abort") controller.abort();
    if (change === "mode") studio.session.mode = "plan";
    let invoked = false;
    await assert.rejects(
      turn.invoke({ ticket: "example", call: { id: "1" } }, () => {
        invoked = true;
        document.contentGeneration++;
        return 2;
      }),
      /Project changed|aborted/i,
    );
    assert.equal(invoked, change === "during read", change);
  }
});
