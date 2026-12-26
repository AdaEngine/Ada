import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { runAgent } from "../src/agent.js";
import { Document, template } from "../src/documents.js";
import { Studio } from "../src/studio.js";

const contract = JSON.parse(
  await readFile(new URL("../assets/agent-contract.json", import.meta.url)),
);
const endpoint = "/v1/ai/chatgpt-plan";

for (const allow of [true, false]) {
  test(
    "local ChatGPT scene edit respects Ask and Undo, approval " + allow,
    async () => {
      globalThis.window = { addEventListener() {} };
      const studio = new Studio();
      studio.document = new Document(template(3));
      studio.workspace = { id: "level" };
      studio.account = { id: "owner" };
      studio.config = { chatGPTPlan: true, localChatGPTPlan: true };
      studio.changed = () => {};
      studio.save = async () => {};
      studio.fail = (error) => {
        throw error;
      };
      studio.updateChat((chat) => {
        chat.sessions[0].permission = "ask";
      });
      let requests = 0,
        approvals = 0;
      studio.subscribe(() => {
        if (studio.permissionRequest) {
          approvals++;
          studio.permissionRequest.decide(allow);
        }
      });
      const components = structuredClone(
        studio.scene.entities.find(
          (e) => e.components["AdaScene.Mesh3DComponent"],
        ).components,
      );
      components["AdaTransform.Transform"].scale = [1, 1, 1];
      const args = { name: "Test Cube", components };
      globalThis.fetch = async (path, options) => {
        if (path === "./agent-resources.json")
          return Response.json({ contract, skills: [] });
        if (path === endpoint)
          return Response.json({
            status: "connected",
            connectionID: "one",
            accountID: "owner",
          });
        const body = JSON.parse(options.body);
        assert.equal(body.connectionID, "one");
        if (path === endpoint + "/models")
          return Response.json({
            id: "local-chatgpt-plan",
            connectionID: "one",
            hosted: true,
            transport: "chatgpt-plan",
            models: [{ id: "fixture", tools: true }],
          });
        assert.equal(path, endpoint + "/generate");
        assert.equal(body.billingMode, "chatgpt-plan");
        assert.ok(!body.apiKey);
        const events = [];
        if (requests++ === 0)
          events.push({
            type: "tool",
            call: {
              id: "cube",
              type: "function",
              function: {
                name: "editor_scene_add",
                arguments: JSON.stringify(args),
              },
            },
          });
        else {
          const tool = body.messages.find((m) => m.toolCallID === "cube");
          assert.ok(tool);
          assert.equal(!!JSON.parse(tool.content).error, !allow, tool.content);
          events.push({ type: "text", text: "Finished" });
        }
        events.push({ type: "complete" });
        return new Response(
          events.map((e) => "data: " + JSON.stringify(e) + "\n\n").join(""),
        );
      };
      await studio.chatGPTPlan.refresh();
      studio.billingMode = "chatgpt-plan";
      studio.providerID = "local-chatgpt-plan";
      studio.modelID = "fixture";
      studio.updateChat((chat) => {
        chat.sessions[0].attachments = ["reference.png"];
      });
      await assert.rejects(
        runAgent(studio, "Use this image"),
        /Image attachments/,
      );
      assert.equal(requests, 0);
      studio.updateChat((chat) => {
        chat.sessions[0].attachments = [];
      });
      await runAgent(studio, "Add a cube");
      await runAgent(studio, "What happened?");
      assert.equal(requests, 3);
      assert.equal(approvals, 1);
      const count = () =>
        studio.scene.entities.filter((e) => e.name === args.name).length;
      assert.equal(count(), allow ? 1 : 0);
      if (allow) studio.document.undo();
      assert.equal(count(), 0);
    },
  );
}

for (const stop of [false, true]) {
  test(`local Plan fallback ${stop ? "stops" : "completes"} after 40 requests`, async () => {
    globalThis.window = { addEventListener() {} };
    const studio = new Studio();
    studio.document = new Document(template(3));
    studio.workspace = { id: "level" };
    studio.account = { id: "owner" };
    studio.config = { chatGPTPlan: true, localChatGPTPlan: true };
    studio.changed = () => {};
    const name = "Long run cube";
    const components = structuredClone(
      studio.scene.entities.find(
        (entity) => entity.components["AdaScene.Mesh3DComponent"],
      ).components,
    );
    components["AdaTransform.Transform"].scale = [1, 1, 1];
    const errors = [];
    studio.fail = (error) => errors.push(error.message);
    let saved = false;
    studio.save = async () => {
      saved = studio.scene.entities.some((entity) => entity.name === name);
    };
    let requests = 0;
    globalThis.fetch = async (path, options) => {
      if (path === "./agent-resources.json")
        return Response.json({ contract, skills: [] });
      if (path === endpoint)
        return Response.json({
          status: "connected",
          connectionID: "one",
          accountID: "owner",
        });
      if (path === endpoint + "/models")
        return Response.json({
          id: "local-chatgpt-plan",
          connectionID: "one",
          hosted: true,
          transport: "chatgpt-plan",
          models: [{ id: "fixture", tools: true }],
        });
      assert.equal(path, endpoint + "/generate");
      const body = JSON.parse(options.body);
      assert.equal(body.loop, undefined);
      requests++;
      if (requests > 1) {
        const receipt = body.messages.find(
          (message) => message.toolCallID === `action-${requests - 1}`,
        );
        assert.ok(receipt);
        assert.equal(JSON.parse(receipt.content).error, undefined);
      }
      if (stop && requests === 42) studio.agent.abort();
      assert.ok(requests <= 46, "Fixture must terminate at request 46");
      const events = [
        requests === 46
          ? { type: "text", text: "Finished the long run" }
          : {
              type: "tool",
              call: {
                id: `action-${requests}`,
                type: "function",
                function:
                  requests === 1
                    ? {
                        name: "editor_scene_add",
                        arguments: JSON.stringify({ name, components }),
                      }
                    : { name: "editor_project_files", arguments: "{}" },
              },
            },
        { type: "usage", inputTokens: 8, outputTokens: 3 },
        { type: "complete" },
      ];
      return new Response(
        events.map((event) => `data: ${JSON.stringify(event)}\n\n`).join(""),
      );
    };
    await studio.chatGPTPlan.refresh();
    studio.billingMode = "chatgpt-plan";
    studio.providerID = "local-chatgpt-plan";
    studio.modelID = "fixture";

    const completed = await runAgent(studio, "Make and inspect a cube");
    assert.equal(requests, stop ? 42 : 46, "Run must pass the old ceiling");
    assert.equal(completed, !stop);
    assert.deepEqual(errors, []);
    assert.ok(saved);
    assert.equal(studio.running, false);
    if (!stop) {
      assert.equal(
        studio.snapshot.messages.at(-1).content,
        "Finished the long run",
      );
      assert.deepEqual(studio.session.usage, {
        inputTokens: 46 * 8,
        outputTokens: 46 * 3,
      });
    }
  });
}
