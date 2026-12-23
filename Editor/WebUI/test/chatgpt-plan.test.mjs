import test from "node:test";
import assert from "node:assert/strict";
import { ChatGPTPlan } from "../src/chatgpt-plan.js";
import { runAgent } from "../src/agent.js";
import { identity } from "../src/chat.js";
import { editSurface } from "../src/chat-ui-controller.js";

const endpoint = "/v1/ai/chatgpt-plan";
const origin = "https://playground.adaengine.org";

function makePlan(request) {
  const studio = {
    config: { chatGPTPlan: true },
    account: { id: "ada-owner" },
    providers: [],
    emit() {},
  };
  const page = {
    opened: null,
    closed: false,
    opener: true,
    location: {
      replace: (target) => {
        page.opened = target;
      },
    },
    close: () => {
      page.closed = true;
    },
  };
  const win = { location: { origin }, open: () => page, setTimeout };
  return { studio, page, win, plan: new ChatGPTPlan(studio, request) };
}

test("connects from the current workspace and admits only granted plan usage", async () => {
  const calls = [];
  let connected = false;
  const { plan, page, studio, win } = makePlan(async (path, body, method) => {
    calls.push([path, method, body]);
    if (path === "/v1/ai/providers")
      return [
        {
          id: "late-plan",
          transport: "chatgpt-plan",
          hosted: true,
          models: [],
        },
      ];
    if (method === "POST")
      return {
        id: "one",
        accountID: "ada-owner",
        authorizationURL: origin + endpoint + "/authorize?launch=example",
      };
    if (path === endpoint + "/attempts/one") {
      connected = true;
      return { status: "complete", accountID: "ada-owner" };
    }
    if (method === "DELETE") connected = false;
    return {
      status: connected ? "connected" : "disconnected",
      accountID: "ada-owner",
      connectionID: "connection-one",
      account: "example@example.com",
    };
  });
  const document = { id: "open-project" };
  studio.document = document;
  await plan.connect(win);
  assert.equal(page.opened, origin + endpoint + "/authorize?launch=example");
  assert.equal(page.opener, null);
  assert.equal(page.closed, true);
  assert.equal(studio.document, document);
  assert.deepEqual(
    studio.providers.map((provider) => provider.id),
    ["late-plan"],
  );
  assert.equal(plan.connection.status, "connected");
  assert.deepEqual(await plan.requireConnection(), {
    accountID: "ada-owner",
    connectionID: "connection-one",
  });
  await plan.disconnect();
  assert.equal(plan.connection.status, "disconnected");
  await assert.rejects(
    () => plan.requireConnection(),
    /Connect your ChatGPT plan/,
  );
  assert(
    calls.every(
      ([path]) => path.startsWith(endpoint) || path === "/v1/ai/providers",
    ),
  );
});

test("rejects a foreign authorization URL and cleans up the pending attempt", async () => {
  const calls = [];
  const { plan, page, win } = makePlan(async (path, _, method) => {
    calls.push([path, method]);
    if (method === "POST")
      return {
        id: "one",
        accountID: "ada-owner",
        authorizationURL: "https://example.com" + endpoint + "/authorize",
      };
  });
  await plan.connect(win);
  assert.equal(page.opened, null);
  assert.equal(page.closed, true);
  assert.match(plan.error.message, /unavailable/);
  assert.deepEqual(calls, [
    [endpoint + "/attempts", "POST"],
    [endpoint + "/attempts/one", "DELETE"],
  ]);
});

test("a reply from an old Ada Cloud account is discarded", async () => {
  let reply;
  const { plan, studio } = makePlan(
    () =>
      new Promise((resolve) => {
        reply = resolve;
      }),
  );
  const pending = plan.refresh();
  studio.account = { id: "another-account" };
  reply({
    status: "connected",
    accountID: "ada-owner",
    connectionID: "connection-old",
    account: "old@example.com",
  });
  await pending;
  assert.equal(plan.connection, null);
});

test("rejects status after a browser cookie changes to a different Ada account", async () => {
  const { plan } = makePlan(async () => ({
    accountID: "different-browser-session",
    status: "connected",
    connectionID: "different-connection",
  }));
  await assert.rejects(plan.requireConnection(), /unavailable/);
  assert.equal(plan.connection, null);
});

test("cancels the attempt without dropping an existing connection", async () => {
  let checking;
  const started = new Promise((resolve) => {
    checking = resolve;
  });
  let removed = false;
  const { plan, page, win } = makePlan(async (path, _, method, signal) => {
    if (method === "POST")
      return {
        id: "one",
        accountID: "ada-owner",
        authorizationURL: origin + endpoint + "/authorize",
      };
    if (method === "DELETE") {
      removed = true;
      return null;
    }
    if (path === endpoint)
      return {
        status: "connected",
        accountID: "ada-owner",
        connectionID: "connection-one",
      };
    if (path === "/v1/ai/providers") return [];
    return new Promise((resolve, reject) => {
      signal.addEventListener("abort", () => reject(signal.reason), {
        once: true,
      });
      checking();
    });
  });
  await plan.refresh();
  const signingIn = plan.connect(win);
  await started;
  plan.cancel();
  await signingIn;
  assert.equal(removed, true);
  assert.equal(page.closed, true);
  assert.equal(plan.connection.status, "connected");
});

test("plan admission failure stops before preparing tools, Ada AI admission or BYOK", async () => {
  const { plan, studio } = makePlan(async () => ({
    status: "declined",
    accountID: "ada-owner",
  }));
  Object.assign(studio, {
    document: { id: "open-project" },
    billingMode: "chatgpt-plan",
    chatGPTPlan: plan,
    refreshAI: () => assert.fail("Ada AI credits must not be checked"),
    apiKey: { trim: () => assert.fail("BYOK credentials must not be used") },
  });
  await assert.rejects(
    runAgent(studio, "Check the scene"),
    /Connect your ChatGPT plan/,
  );
  assert.equal(studio.settings, true);
  assert.equal(studio.admitting, false);
});

test("plan streams on its own HTTP route without using an Ada wallet or API key", async () => {
  const originalFetch = globalThis.fetch;
  const { createServer } = await import("node:http");
  const { stream } = await import("../src/platform.js");
  const requests = [];
  const server = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    requests.push({
      path: req.url,
      body: JSON.parse(Buffer.concat(chunks).toString()),
    });
    res.writeHead(200, { "Content-Type": "text/event-stream" });
    res.end(
      'data: {"type":"text","text":"fixture"}\n\ndata: {"type":"complete"}\n\n',
    );
  });
  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", resolve);
  });
  try {
    globalThis.fetch = (path, options) =>
      originalFetch(
        "http://127.0.0.1:" + server.address().port + path,
        options,
      );
    const events = [];
    await stream(
      { billingMode: "chatgpt-plan", providerID: "plan", model: "fixture" },
      new AbortController().signal,
      (event) => events.push(event),
    );
    assert.deepEqual(events, [
      { type: "text", text: "fixture" },
      { type: "complete" },
    ]);
    assert.deepEqual(requests, [
      {
        path: endpoint + "/generate",
        body: {
          billingMode: "chatgpt-plan",
          providerID: "plan",
          model: "fixture",
        },
      },
    ]);
  } finally {
    globalThis.fetch = originalFetch;
    await new Promise((resolve) => server.close(resolve));
  }
});

test("Plan cards belong to the verified account and connection", () => {
  const studio = {
    billingMode: "chatgpt-plan",
    account: { id: "ada-owner" },
    providerID: "plan",
    modelID: "model",
    chatGPTPlan: { connection: { status: "connected", connectionID: "first" } },
    session: { id: "main" },
    chat: { surfaces: [] },
  };
  const owner = identity(studio);
  assert.ok(owner);
  studio.chat.surfaces.push({
    id: "form",
    generation: "one",
    sessionID: "main",
    owner,
    status: "ready",
  });
  studio.account.id = "different-owner";
  assert.throws(
    () => editSurface(studio, "form", "one", "/value", "x"),
    /Card unavailable/,
  );
  studio.account.id = "ada-owner";
  studio.chatGPTPlan.connection.connectionID = "replacement";
  assert.throws(
    () => editSurface(studio, "form", "one", "/value", "x"),
    /Card unavailable/,
  );
  studio.chatGPTPlan.connection = null;
  assert.equal(identity(studio), null);
  studio.billingMode = "byok";
  assert.equal(identity(studio), "plan:model");
});

test("Plan actions recheck the card owner after refreshing the connection", async () => {
  let connectionID = "original";
  const provider = {
    id: "plan",
    transport: "chatgpt-plan",
    hosted: true,
    models: [{ id: "fixture", tools: true }],
  };
  const { plan, studio } = makePlan(async (path) =>
    path === endpoint
      ? { status: "connected", accountID: "ada-owner", connectionID }
      : [provider],
  );
  Object.assign(studio, {
    document: { id: "open-project" },
    billingMode: "chatgpt-plan",
    chatGPTPlan: plan,
    providerID: provider.id,
    modelID: provider.models[0].id,
    model: provider.models[0],
  });
  await plan.refresh();
  const expectedOwner = identity(studio);
  assert.ok(expectedOwner);

  connectionID = "replacement";
  await assert.rejects(
    runAgent(studio, "Submit old form", { expectedOwner }),
    /Card unavailable/,
  );
  assert.notEqual(identity(studio), expectedOwner);
  assert.ok(!studio.running);
});

test("closing the local popup cancels before an authorized callback can commit", async () => {
  const calls = [];
  const { plan, page, studio, win } = makePlan(async (path, body, method) => {
    calls.push(method);
    if (path === endpoint + "/attempts")
      return {
        id: "local",
        accountID: "ada-owner",
        authorizationURL: origin + endpoint + "/authorize?launch=local",
      };
    if (method === "GET") {
      page.closed = true;
      return { status: "authorized", accountID: "ada-owner" };
    }
    return {};
  });
  studio.config.localChatGPTPlan = true;
  await plan.connect(win);
  assert.deepEqual(calls, ["POST", "GET", "DELETE"]);
  assert.equal(plan.connection, null);
  assert.match(plan.error.message, /cancelled/);
});

test("local sign-in confirms in the initiating session and retries the catalog independently", async () => {
  let commits = 0,
    loads = 0;
  const { plan, studio, win } = makePlan(async (path, body, method) => {
    const accountID = "ada-owner";
    if (path === endpoint + "/attempts")
      return {
        id: "local",
        accountID,
        authorizationURL: origin + endpoint + "/authorize?launch=local",
      };
    if (path === endpoint + "/attempts/local" && method === "GET")
      return { status: "authorized", accountID };
    if (path === endpoint + "/attempts/local" && method === "POST") {
      commits++;
      return { status: "complete", firstConnection: true, accountID };
    }
    if (path === endpoint)
      return { status: "connected", connectionID: "active", accountID };
    if (path === endpoint + "/models") {
      assert.equal(body.connectionID, "active");
      if (++loads === 1) throw new Error("offline");
      return {
        id: "local-chatgpt-plan",
        connectionID: "active",
        transport: "chatgpt-plan",
        hosted: true,
        models: [{ id: "model", tools: true }],
      };
    }
    throw new Error("Unexpected route");
  });
  studio.config.localChatGPTPlan = true;
  await plan.connect(win);
  assert.equal(commits, 1);
  assert.ok(plan.error);
  await plan.refresh();
  assert.equal(plan.error, null);
  assert.equal(commits, 1);
  assert.equal(studio.providers[0].models[0].id, "model");
  assert.deepEqual(await plan.requireConnection(), {
    accountID: "ada-owner",
    connectionID: "active",
  });
  assert.equal(loads, 2);
});

test("lost Ada session hides local plan without deleting project recovery", async () => {
  const { studio, plan } = makePlan(async () => {
    throw Object.assign(new Error("Expired"), { status: 401 });
  });
  studio.config.localChatGPTPlan = true;
  await plan.refresh();
  assert.equal(studio.status, "signedout");
  assert.equal(plan.enabled, false);
  assert.equal(studio.account.id, "ada-owner");
});

test("revoked local grant clears models and offers sign-in without another reload", async () => {
  const { studio, plan } = makePlan(async (path) => {
    if (path === endpoint)
      return {
        accountID: "ada-owner",
        status: "connected",
        connectionID: "revoked",
      };
    throw Object.assign(new Error("Revoked"), { planError: "reauthorize" });
  });
  studio.config.localChatGPTPlan = true;
  await plan.refresh();
  assert.equal(plan.connection?.status, "disconnected");
  assert.deepEqual(studio.providers, []);
  assert.ok(plan.error);
});
