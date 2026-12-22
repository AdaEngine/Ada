import assert from "node:assert/strict";
import test from "node:test";

test("device sign-in waits for confirmation and selects the verified catalog", async () => {
  const { startLocalCodexLogin } = await import("../src/local-codex-login.js");
  const provider = {
    id: "local-codex",
    transport: "codex",
    models: [{ id: "codex", tools: true }],
  };
  const calls = [];
  const states = [];
  const connected = [];
  const attempt = startLocalCodexLogin({
    id: "session-attempt",
    delay: async () => {},
    request: async (path, body, method) => {
      calls.push([path, method]);
      if (method === "POST")
        return { status: "pending", userCode: "TEST-CODE" };
      if (path === "/v1/ai/providers") return [provider];
      return { status: "connected" };
    },
    update: (state) => states.push(state),
    connect: (value) => connected.push(value),
  });
  await attempt.done;
  assert.deepEqual(
    states.map(({ status }) => status),
    ["starting", "pending", "verifying", "connected"],
  );
  assert.deepEqual(connected, [[provider]]);
  assert.deepEqual(calls, [
    ["/v1/ai/local-codex/login/session-attempt", "POST"],
    ["/v1/ai/local-codex/login/session-attempt", "GET"],
    ["/v1/ai/providers", "GET"],
  ]);
});

test("closing settings during POST cancels again after the attempt reaches the server", async () => {
  const { startLocalCodexLogin } = await import("../src/local-codex-login.js");
  let accept;
  const started = new Promise((resolve) => {
    accept = resolve;
  });
  const states = [];
  const calls = [];
  const attempt = startLocalCodexLogin({
    id: "session-attempt",
    request: async (_path, _body, method) => {
      calls.push(method);
      if (method === "POST") return started;
      return { status: "cancelled" };
    },
    update: (state) => states.push(state),
    connect: () => assert.fail("Cancelled sign-in must not change providers"),
  });
  const cancelled = attempt.cancel();
  accept({ status: "pending", userCode: "TEST-CODE" });
  await cancelled;
  await attempt.done;
  assert.deepEqual(states, [{ status: "starting" }]);
  assert.deepEqual(calls, ["POST", "DELETE", "DELETE"]);
});

test("closing settings retries cleanup after a POST loses its response", async () => {
  const { startLocalCodexLogin } = await import("../src/local-codex-login.js");
  let loseResponse;
  const started = new Promise((_, reject) => {
    loseResponse = reject;
  });
  const calls = [];
  const attempt = startLocalCodexLogin({
    id: "session-attempt",
    request: async (_path, _body, method) => {
      calls.push(method);
      if (method === "POST") return started;
      return { status: "cancelled" };
    },
    update: ({ status }) => assert.equal(status, "starting"),
    connect: () => assert.fail("Cancelled sign-in must not change providers"),
  });
  await attempt.cancel();
  loseResponse(new TypeError("Network error"));
  await attempt.done;
  assert.deepEqual(calls, ["POST", "DELETE", "DELETE"]);
});

test("retry recovers an already connected catalog after a transient fetch error", async () => {
  const { startLocalCodexLogin } = await import("../src/local-codex-login.js");
  const provider = {
    id: "local-codex",
    transport: "codex",
    models: [{ id: "codex", tools: true }],
  };
  const states = [];
  const connected = [];
  const attempt = startLocalCodexLogin({
    id: "session-attempt",
    request: async (path, _body, method) => {
      if (method === "POST")
        throw Object.assign(new Error("Already connected"), { status: 409 });
      assert.equal(path, "/v1/ai/providers");
      return [provider];
    },
    update: ({ status }) => states.push(status),
    connect: (value) => connected.push(value),
  });
  await attempt.done;
  assert.deepEqual(states, ["starting", "connected"]);
  assert.deepEqual(connected, [[provider]]);
});
