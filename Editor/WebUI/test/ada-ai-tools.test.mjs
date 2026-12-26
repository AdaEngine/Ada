import assert from "node:assert/strict";
import test from "node:test";

test("the web test catalog adds scenario and regression execution only in Build", async () => {
  const { groupedTools, resolveGroupedCall } = await import(
    "../src/ada-ai-tools.js"
  );
  const build = groupedTools({ planning: false, vision: false, testing: true });
  const plan = groupedTools({ planning: true, vision: false, testing: true });
  const old = groupedTools({ planning: false, vision: false, drafts: true });
  const scenario = {
    action: "run_scenario",
    arguments: { steps: [{ t: 0, snapshot: "state" }] },
  };
  const suite = { action: "test", arguments: { filter: "score" } };
  assert.equal(
    resolveGroupedCall(build.families, "editor_play", scenario).name,
    "editor_play_run_scenario",
  );
  assert.equal(
    resolveGroupedCall(build.families, "editor_task", suite).name,
    "editor_script_tests",
  );
  for (const catalog of [plan, old]) {
    assert.throws(() =>
      resolveGroupedCall(catalog.families, "editor_play", scenario),
    );
    assert.throws(() =>
      resolveGroupedCall(catalog.families, "editor_task", suite),
    );
  }
});
import { runAgent } from "../src/agent.js";
import { Document, file, template } from "../src/documents.js";
import { Studio } from "../src/studio.js";

function harness() {
  globalThis.window = { addEventListener() {} };
  const studio = new Studio();
  studio.document = new Document(template(3));
  studio.workspace = { id: "project", revision: 1 };
  studio.account = { id: "owner" };
  studio.changed = () => {};
  studio.emit = () => {};
  studio.save = async () => {};
  studio.providerID = "openrouter";
  studio.modelID = "coder";
  studio.providers = [
    { id: "openrouter", models: [{ id: "coder", tools: true }] },
  ];
  studio.updateChat(() => {});
  return studio;
}

test("invalid grouped calls return narrow corrections and allow recovery without writing", async (t) => {
  const s = harness();
  s.billingMode = "ada";
  s.providers[0].hosted = true;
  s.providers[0].toolContract = 2;
  s.refreshAI = async () => {
    s.aiCatalog = { enabled: true, capabilities: ["llm"] };
    s.aiBalance = { allowance: 500, available: 500 };
  };
  const rounds = [
    [
      [
        "phase",
        "editor_play",
        { action: "input", arguments: { key: "Space", phase: "jump" } },
      ],
      ["empty", "editor_project", { action: "context" }],
      ["missing", "editor_docs", { action: "search", arguments: {} }],
      [
        "unknown",
        "editor_catalog",
        { action: "does_not_exist", arguments: {} },
      ],
      [
        "world",
        "editor_catalog",
        {
          action: "read_example",
          arguments: { id: "store3d/WORLD/ice/player" },
        },
      ],
    ],
    [["retry", "editor_project", { action: "context", arguments: {} }]],
  ];
  const requests = [];
  t.mock.method(globalThis, "fetch", async (url, options) => {
    if (url === "./agent-resources.json") return Response.json({ skills: [] });
    const calls = rounds[requests.length];
    requests.push(JSON.parse(options.body));
    const events = calls?.map(([id, name, args]) => ({
      type: "tool",
      call: { id, function: { name, arguments: JSON.stringify(args) } },
    })) ?? [{ type: "text", text: "Inspected" }];
    return new Response(
      [...events, { type: "complete" }]
        .map((e) => "data: " + JSON.stringify(e) + "\n\n")
        .join(""),
    );
  });
  assert.equal(await runAgent(s, "Inspect this game"), true);
  const receipt = (id) =>
    JSON.parse(s.snapshot.messages.find((m) => m.toolCallID === id).content);
  const hint = (id) => receipt(id).repairHint || "";
  assert.match(
    hint("empty"),
    /"arguments":\{\}/,
    "Missing action envelope correction",
  );
  assert.match(hint("missing"), /query/);
  assert.match(hint("unknown"), /read_example/);
  assert.match(hint("world"), /store3d\/(forest|station|ice)\//);
  assert.match(
    hint("phase"),
    /down.*up.*press/,
    "Rejected input lacks valid phase values",
  );
  assert.equal(receipt("retry").generation, 0);
  assert.equal(s.document.contentGeneration, 0);
  assert.equal(s.document.undoStack.length, 0);
  assert.match(requests[0].messages[0].content, /restart/i);
  assert.match(requests[0].messages[0].content, /controls/i);
});

test("nested repair guidance locates malformed bindings and files without echoing their contents", async () => {
  const { groupedTools, resolveGroupedCall } = await import(
    "../src/ada-ai-tools.js"
  );
  const { families } = groupedTools({
    planning: false,
    vision: false,
    testing: true,
  });
  const configure = (inputActions) => ({
    action: "configure",
    arguments: { inputActions },
  });
  const hint = (input) => {
    let message;
    assert.throws(
      () => resolveGroupedCall(families, "editor_project", input),
      (error) => {
        message = error.repairHint;
        return true;
      },
    );
    assert.ok(message.length < 850);
    assert.doesNotMatch(message, /secret/);
    return message;
  };
  assert.match(
    hint(configure({ inputActions: [] })),
    /arguments\.inputActions.*array/,
    "Input error lacks the path and expected type",
  );
  const action = { name: "Jump", bindings: [{ key: { _0: "secret" } }] };
  assert.match(
    hint(configure([action])),
    /inputActions\[0\]\.bindings\[0\].*kind/,
  );
  assert.match(hint(configure([action])), /describe_input/);
  assert.match(
    hint({
      action: "apply",
      arguments: {
        expectedGeneration: 0,
        files: [
          { path: "Sources/Move.ada", content: "secret", operations: [] },
        ],
        operations: [],
      },
    }),
    /arguments\.files\[0\].*(path.*content|operations)/,
  );
  assert.equal(
    resolveGroupedCall(
      families,
      "editor_project",
      configure([{ name: "Jump", bindings: [{ kind: "key", name: "space" }] }]),
    ).name,
    "editor_project_configure",
  );
});

test("a misplaced file path gets the exact nested patch shape without echoing source", async () => {
  const { groupedTools, resolveGroupedCall } = await import(
    "../src/ada-ai-tools.js"
  );
  const { families } = groupedTools({ planning: false, vision: false });
  const action = "patch";
  const path = "Sources/secret.ada";
  const edit = { oldText: "secret old source", newText: "secret change" };
  assert.throws(
    () =>
      resolveGroupedCall(families, "editor_files", {
        action,
        path,
        arguments: { ...edit, operation: "secret operation", secretField: 2 },
      }),
    ({ repairHint }) => {
      assert.match(
        repairHint,
        /move path (into|inside) arguments/i,
        "Misplaced path went undiagnosed",
      );
      assert.match(
        repairHint,
        /"arguments":\{"path":".*?","oldText":".*?","newText":".*?"\}/,
      );
      assert.match(repairHint, /replace.*content/);
      assert.doesNotMatch(repairHint, /secret/);
      return true;
    },
  );
  const accepted = resolveGroupedCall(families, "editor_files", {
    action,
    arguments: { path, ...edit },
  });
  assert.deepEqual(accepted.args, { path, ...edit });
});

test("hosted tool contract groups actions and enforces Plan before dispatch", async () => {
  const s = harness();
  s.billingMode = "ada";
  s.providers[0].hosted = true;
  s.providers[0].toolContract = 2;
  s.providers[0].models[0].vision = false;
  s.refreshAI = async () => {
    s.aiCatalog = { enabled: true, capabilities: ["llm"] };
    s.aiBalance = { allowance: 500, available: 500 };
  };
  s.updateChat((c) => {
    c.sessions[0].mode = "plan";
  });
  const requests = [];
  const path = "Sources/Unauthorized.ada";
  globalThis.fetch = async (url, options) => {
    if (url === "./agent-resources.json") return Response.json({ skills: [] });
    const request = JSON.parse(options.body);
    requests.push(request);
    if (requests.length > 1)
      return new Response(
        'data: {"type":"text","text":"Done"}\ndata: {"type":"complete"}\n',
      );
    const call = {
      id: "denied-write",
      function: {
        name: "editor_files",
        arguments: JSON.stringify({
          action: "create",
          arguments: { path, content: "// denied" },
        }),
      },
    };
    return new Response(
      `data: ${JSON.stringify({ type: "tool", call })}\ndata: {"type":"complete"}\n`,
    );
  };
  assert.equal(await runAgent(s, "Plan a game"), true);
  assert.equal(requests[0].toolContract, 2, "hosted v2 contract");
  assert.equal(requests[0].toolHost, "web");
  assert.doesNotMatch(
    requests[0].messages[0].content,
    /editor_files\/create|editor_project\/apply|editor_play\/input/,
    "Read-only plan advertises unavailable edits",
  );
  assert.ok(requests[0].tools.length <= 17);
  const files = requests[0].tools.find(
    (tool) => tool.function.name === "editor_files",
  );
  assert.deepEqual(files.function.parameters.properties.action.enum, [
    "list",
    "search",
    "read",
  ]);
  assert.match(
    requests[1].messages.find(
      (message) => message.toolCallID === "denied-write",
    ).content,
    /Unavailable tool/,
  );
  assert.equal(file(s.snapshot, path), undefined);
});
