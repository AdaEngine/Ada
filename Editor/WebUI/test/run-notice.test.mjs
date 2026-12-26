import assert from "node:assert/strict";
import test from "node:test";
import { readFile } from "node:fs/promises";
import { runAgent } from "../src/agent.js";
import { Document, template } from "../src/documents.js";
import { Studio } from "../src/studio.js";

test("a previous Plan failure stops appearing when a new turn starts", async () => {
  const contract = JSON.parse(
    await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
  );
  const previousWindow = globalThis.window;
  const previousFetch = globalThis.fetch;
  globalThis.window = { addEventListener() {} };
  try {
    const studio = new Studio();
    studio.document = new Document(template(3));
    studio.workspace = { id: "level" };
    studio.account = { id: "owner" };
    studio.config = {
      chatGPTPlan: true,
      localChatGPTPlan: true,
      localAgentLoop: true,
    };
    studio.changed = () => {};
    studio.save = async () => {};
    const endpoint = "/v1/ai/chatgpt-plan";
    let turns = 0;
    let switchConversation = false;
    const admissionNotices = [];
    globalThis.fetch = async (path) => {
      if (path === "./agent-resources.json")
        return Response.json({ contract, skills: [] });
      if (path === endpoint) {
        if (turns && studio.admitting) {
          admissionNotices.push(studio.runNotice);
        }
        if (switchConversation && studio.admitting) studio.newSession();
        return Response.json({
          status: "connected",
          connectionID: "one",
          accountID: "owner",
        });
      }
      if (path === endpoint + "/models")
        return Response.json({
          id: "local-chatgpt-plan",
          hosted: true,
          transport: "chatgpt-plan",
          connectionID: "one",
          models: [{ id: "fixture", tools: true }],
        });
      assert.equal(path, endpoint + "/generate");
      const current = turns++;
      if (current > 0) {
        assert.ok(studio.running);
        assert.ok(
          studio.chat.events.find((event) => event.type === "run-error")
            ?.dismissed,
          "Prior Plan error remains visible during the next turn",
        );
        assert.equal(studio.runNotice, undefined);
      }
      const events = current
        ? [{ type: "text", text: "Finished" }, { type: "complete" }]
        : [{ type: "error", planError: "interrupted" }];
      return new Response(
        events.map((event) => `data: ${JSON.stringify(event)}\n\n`).join(""),
      );
    };
    await studio.chatGPTPlan.refresh();
    studio.billingMode = "chatgpt-plan";
    studio.providerID = "local-chatgpt-plan";
    studio.modelID = "fixture";
    // Let fixture assertions thrown during streaming fail this test immediately.
    studio.fail = (error) => {
      if (error instanceof assert.AssertionError) throw error;
    };
    assert.equal(await runAgent(studio, "Try this"), false);
    const error = studio.chat.events.find(
      (event) => event.type === "run-error",
    );
    assert.ok(error);
    assert.equal(studio.runNotice?.id, error.id, "Show new run failures");
    const reopened = new Studio();
    reopened.install(studio.workspace, studio.snapshot, null, { shared: true });
    assert.equal(
      reopened.runNotice,
      undefined,
      "Reopening an editor must not display a restored run error",
    );
    assert.deepEqual(
      reopened.chat.events.find((event) => event.id === error.id),
      error,
      "Retain the original diagnostic event in the chat",
    );
    assert.equal(await runAgent(studio, "Continue"), true);
    assert.ok(admissionNotices.length > 0);
    assert.ok(
      admissionNotices.every((notice) => notice === undefined),
      "Prior Plan error remains visible while checking the connection",
    );
    assert.match(error.message, /Response interrupted/);
    assert.equal(studio.runNotice, undefined);
    switchConversation = true;
    const switched = await runAgent(studio, "Stay in this conversation");
    assert.equal(
      turns,
      2,
      "Do not send a prompt from the previous conversation",
    );
    assert.equal(switched, false);
  } finally {
    globalThis.window = previousWindow;
    globalThis.fetch = previousFetch;
  }
});

test("reopening preserves A2UI feedback and ignores legacy errors with no ID", () => {
  const previousWindow = globalThis.window;
  globalThis.window = { addEventListener() {} };
  try {
    const formError = {
      id: "form",
      sessionID: "main",
      type: "a2ui-error",
      message: "Invalid form",
    };
    const document = new Document(template(3));
    document.chat((chat) => {
      chat.events.push(formError, {
        sessionID: "main",
        type: "run-error",
        message: "ChatGPT plan is unavailable. Try again.",
      });
    });
    const studio = new Studio();
    studio.install({ id: "level" }, document.snapshot, null, { shared: true });
    assert.deepEqual(
      studio.runNotice,
      formError,
      "A legacy run error must not replace feedback from a saved form",
    );
  } finally {
    globalThis.window = previousWindow;
  }
});
