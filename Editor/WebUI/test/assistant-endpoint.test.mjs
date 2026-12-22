import test from "node:test";
import assert from "node:assert/strict";
import {
  discoverModels,
  endpointBase,
  withDeadline,
} from "../src/assistant-endpoint.js";
import { streamEndpoint } from "../src/endpoint-stream.js";
import { Studio } from "../src/studio.js";
import { template } from "../src/documents.js";

const endpoint = {
  format: "openai",
  base: "https://gateway.example.org/acme/v1",
  key: crypto.randomUUID(),
};
const signal = new AbortController().signal;
const request = { model: "team", messages: [], tools: [] };

test("a fresh BYOK session has no default Cloud model and an expired session clears its key", async (t) => {
  globalThis.window = { addEventListener() {} };
  const fetch = t.mock.method(globalThis, "fetch", async (url) => {
    if (url === "/v1/me") return Response.json({ id: "owner" });
    if (url === "/v1/ai/studio-config") return Response.json({ enabled: true });
    if (url === "/v1/ai/providers")
      return Response.json([
        { id: "cloud", hosted: false, models: [{ id: "qwen", tools: true }] },
      ]);
    if (url === "/v1/workspaces") return Response.json([]);
    return new Response(null, { status: 404 });
  });
  const s = new Studio();
  await s.start();
  assert.equal(s.billingMode, "byok");
  assert.equal(s.model, undefined);
  assert.equal(s.providerID, "");
  s.endpoint = {
    ...endpoint,
    id: "endpoint:account",
    accountID: s.account.id,
    models: [{ id: "team", tools: true }],
  };
  s.providerID = s.endpoint.id;
  s.modelID = "team";
  assert.equal(s.model.id, "team");
  s.account = { id: "another" };
  assert.equal(s.model, undefined);
  s.account = { id: "owner" };
  s.agent = new AbortController();
  fetch.mock.mockImplementation(
    async () => new Response(null, { status: 401 }),
  );
  await s.action(() => s.createSnapshot(template(3)));
  assert.equal(s.status, "signedout");
  assert.ok(s.agent.signal.aborted);
  assert.equal(s.endpoint, null);
  assert.equal(s.modelID, "");
});

test("a gateway cannot echo an API key into the model selection, streaming history or tool results", async (t) => {
  const key = endpoint.key;
  const fetch = t.mock.method(globalThis, "fetch", async () =>
    Response.json({ data: [{ id: key }] }),
  );
  await assert.rejects(discoverModels(endpoint, signal), /Invalid model list/);
  const chunk = (delta) =>
    "data: " + JSON.stringify({ choices: [{ delta }] }) + "\n\n";
  for (const [delta, reason] of [
    [
      [{ content: "echo " + key.slice(0, 7) }, { content: key.slice(7) }],
      "stop",
    ],
    [
      [
        {
          tool_calls: [
            {
              index: 0,
              id: "id",
              function: {
                name: "editor_file_write",
                arguments: JSON.stringify({ content: key }),
              },
            },
          ],
        },
      ],
      "tool_calls",
    ],
  ]) {
    const data =
      delta.map(chunk).join("") +
      "data: " +
      JSON.stringify({ choices: [{ delta: {}, finish_reason: reason }] }) +
      "\n\ndata: [DONE]\n\n";
    fetch.mock.mockImplementation(async () => new Response(data));
    const events = [];
    await assert.rejects(
      streamEndpoint(endpoint, request, signal, (event) => events.push(event)),
    );
    assert.ok(!events.some((e) => e.type === "tool" || e.type === "complete"));
    assert.ok(
      !events
        .map((e) => e.text)
        .join("")
        .includes(key),
    );
  }
});

test("a gateway URL preserves its version and path, without credentials or hidden destinations", () => {
  assert.equal(endpointBase(" " + endpoint.base + "/// "), endpoint.base);
  const withCredentials = new URL(endpoint.base);
  withCredentials.username = "user";
  withCredentials.password = crypto.randomUUID();
  for (const path of [
    "https://host",
    "http://host/v1",
    "//host/v1",
    "https://host/v1/messages",
    withCredentials.href,
    "https://host/v1?key",
    "https://host/v1#",
    "https://host/v1\\test",
    "https://host/\nv1",
  ]) {
    assert.equal(endpointBase(path), "");
  }
});

for (const format of ["openai", "anthropic"]) {
  test(
    format + " discovery reads authenticated catalogs only and ignores links",
    async (t) => {
      const chat = format === "openai";
      const fetch = t.mock.method(globalThis, "fetch", async (url, options) => {
        const next = url.includes("?");
        assert.equal(
          url,
          endpoint.base + "/models" + (next ? "?after_id=a%2Fb" : ""),
        );
        assert.equal(options.method, "GET");
        assert.equal(options.body, undefined);
        assert.equal(options.redirect, "error");
        assert.equal(options.credentials, "omit");
        assert.equal(options.cache, "no-store");
        assert.equal(options.referrerPolicy, "no-referrer");
        const headers = new Headers(options.headers);
        assert.equal(
          headers.get(chat ? "authorization" : "x-api-key"),
          (chat ? "Bearer " : "") + endpoint.key,
        );
        if (!chat) assert.equal(headers.get("anthropic-version"), "2023-06-01");
        return Response.json({
          data: [
            null,
            { id: 5 },
            { id: " " },
            { id: "bad\nid" },
            { id: "team", display_name: "Company model" },
            { id: "team" },
            { id: "plain", tools: false },
            ...(next ? [{ id: "extra" }] : []),
          ],
          next: "https://unrelated.example/v1/models",
          has_more: !chat && !next,
          last_id: "a/b",
        });
      });
      const models = await discoverModels({ ...endpoint, format }, signal);
      assert.deepEqual(
        models.map((m) => m.id),
        chat ? ["team", "plain"] : ["team", "plain", "extra"],
      );
      assert.equal(models[0].title, "Company model");
      assert.equal(models[1].tools, false);
      assert.equal(fetch.mock.callCount(), chat ? 1 : 2);
    },
  );
}

test("errors never show provider content, URLs or keys and never return a partial list", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch");
  for (const response of [
    () => new Response(endpoint.key, { status: 401 }),
    () => new Response(endpoint.key, { status: 429 }),
    () => Response.json({ data: [] }),
    () => Response.json({ data: [{ id: "plain", tools: false }] }),
    () => Response.json({ data: [{ id: "x" }], has_more: true, last_id: "x" }),
    () => new Response(" ".repeat(2_000_001)),
    () => new Response(endpoint.key),
    () => {
      throw new TypeError(endpoint.key);
    },
  ]) {
    fetch.mock.mockImplementation(response);
    await assert.rejects(
      discoverModels({ ...endpoint, format: "anthropic" }, signal),
      (error) =>
        !error.message.includes(endpoint.key) &&
        !error.message.includes(endpoint.base),
    );
  }
});

test("cancel and timeout stop pending catalog reads", async (t) => {
  const controller = new AbortController();
  const stream = new ReadableStream({ start() {}, cancel() {} });
  t.mock.method(globalThis, "fetch", async () => new Response(stream));
  const result = discoverModels(endpoint, controller.signal);
  await Promise.resolve();
  controller.abort();
  await assert.rejects(result, { name: "AbortError" });
  await assert.rejects(
    withDeadline(
      signal,
      1,
      () => new Promise((resolve) => setTimeout(resolve, 12)),
    ),
    /timed out/,
  );
});

test("multibyte text arrives before completion and unfinished tool calls never execute", async (t) => {
  const chunk = (message) =>
    "data: " + JSON.stringify({ choices: [message] }) + "\r\n\r\n";
  const data =
    chunk({ delta: { content: "Привет" } }) +
    chunk({ delta: {}, finish_reason: "stop" }) +
    "data: [DONE]\r\n\r\n";
  const fetch = t.mock.method(
    globalThis,
    "fetch",
    async () =>
      new Response(
        new ReadableStream({
          start(controller) {
            for (const value of new TextEncoder().encode(data))
              controller.enqueue(Uint8Array.of(value));
            controller.close();
          },
        }),
      ),
  );
  const events = [];
  await streamEndpoint(endpoint, request, signal, (event) =>
    events.push(event),
  );
  assert.equal(events[0].text, "Привет");
  assert.equal(events.at(-1).type, "complete");
  const tool = chunk({
    delta: {
      tool_calls: [
        {
          index: 0,
          id: "one",
          function: { name: "editor_project_context", arguments: "{}" },
        },
      ],
    },
  });
  for (const tail of [
    "",
    chunk({ delta: {}, finish_reason: "tool_calls" }),
    chunk({ delta: {}, finish_reason: "length" }) + "data: [DONE]\n\n",
    "data: invalid\n\n",
  ]) {
    fetch.mock.mockImplementation(async () => new Response(tool + tail));
    const incomplete = [];
    await assert.rejects(
      streamEndpoint(endpoint, request, signal, (e) => incomplete.push(e)),
      /chat model/,
    );
    assert.deepEqual(incomplete, []);
  }
});
