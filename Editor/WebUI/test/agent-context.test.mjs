import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { agentResources } from "../scripts/agent-resources.mjs";
import { runAgent, runTool } from "../src/agent.js";
import { agentMessages } from "../src/agent-context.js";
import { conversationRows, failedCheck } from "../src/agent-work.js";
import { Document, file, metadata, template } from "../src/documents.js";
import { encode } from "../src/platform.js";
import { Studio } from "../src/studio.js";

let resources;
test.before(async () => {
  const dir = await mkdtemp(join(tmpdir(), "ada-context-"));
  try {
    await agentResources(dir);
    resources = await readFile(join(dir, "agent-resources.json"));
  } finally {
    await rm(dir, { recursive: true });
  }
});

const call = (id, name, action, args = {}) => ({
  type: "tool",
  call: {
    id,
    type: "function",
    function: { name, arguments: JSON.stringify({ action, arguments: args }) },
  },
});

function hosted(t, rounds = []) {
  t.mock.method(globalThis, "fetch", async (url, options) => {
    if (url === "./agent-resources.json") return new Response(resources);
    assert.equal(url, "/v1/ai/generate");
    const events = rounds[requests.length] ?? [{ type: "text", text: "OK" }];
    requests.push(JSON.parse(options.body));
    return new Response(
      [...events, { type: "complete" }]
        .map((event) => "data: " + JSON.stringify(event) + "\n\n")
        .join(""),
    );
  });
  globalThis.window = { addEventListener() {} };
  const studio = new Studio();
  const requests = [];
  Object.assign(studio, {
    document: new Document(template(2)),
    workspace: { id: "project", revision: 1 },
    account: { id: "owner" },
    billingMode: "ada",
    providerID: "openrouter",
    modelID: "coder",
    providers: [
      {
        id: "openrouter",
        hosted: true,
        toolContract: 2,
        models: [{ id: "coder", tools: true, vision: false }],
      },
    ],
    async refreshAI() {
      this.aiCatalog = { enabled: true, capabilities: ["llm"] };
      this.aiBalance = { allowance: 500, available: 500 };
    },
    changed() {},
    async save() {},
    fail(error) {
      throw error;
    },
  });
  return { studio, requests };
}

const size = (value) =>
  Buffer.byteLength(JSON.stringify(value).replaceAll("/", "\\/"));

test("hosted input discovery returns current actions in the format configure accepts", async (t) => {
  const keys = (name, ...bindings) => ({
    name,
    deadZone: 0.2,
    bindings: bindings.map((name) => ({ kind: "key", name })),
  });
  const first = [
    keys("Left", "a", "arrowLeft"),
    keys("Right", "d", "arrowRight"),
  ];
  const restart = keys("Restart", "r");
  const { studio, requests } = hosted(t, [
    [
      call("before", "editor_project", "describe_input", {
        query: "arrowLeft",
      }),
    ],
    [
      call("edit", "editor_project", "configure", {
        inputActions: [...first, restart],
      }),
    ],
    [call("after", "editor_project", "describe_input")],
  ]);
  await runTool(studio, "editor_project_configure", { inputActions: first });
  const initial = metadata(studio.snapshot).inputActions;
  await runAgent(
    studio,
    "Add R for restart without changing any movement controls.",
  );
  const result = (index) => JSON.parse(requests[index].messages.at(-1).content);
  assert.deepEqual(
    result(1).inputActions,
    first,
    "Grouped input lookup lacks editable existing actions",
  );
  assert.match(result(1).note, /editor_project\/configure/);
  assert.doesNotMatch(result(2).validation, /editor_build/);
  assert.equal(result(2).runtimePending, true);
  assert.deepEqual(result(3).inputActions, [...first, restart]);
  assert.deepEqual(metadata(studio.snapshot).inputActions.slice(0, 2), initial);
  assert.equal(studio.document.undoStack.length, 2);
});

test("unknown stored bindings never produce a partial replacement or a write suggestion in Plan", async (t) => {
  const { studio, requests } = hosted(t, [
    [call("before", "editor_project", "describe_input")],
  ]);
  studio.document.edit((snapshot) => {
    const project = metadata(snapshot);
    project.inputActions = [
      { name: "Custom", bindings: [{ unsupported: {} }] },
    ];
    file(snapshot, ".ada/project.json").data = encode(JSON.stringify(project));
  });
  studio.updateChat((chat) => {
    chat.sessions[0].mode = "plan";
  });
  await runAgent(studio, "Explain my controls.");
  const result = JSON.parse(requests[1].messages.at(-1).content);
  assert.equal(result.inputActions, undefined);
  assert.match(
    result.note,
    /unsupported|unknown/i,
    "Unsupported input was not reported",
  );
  assert.doesNotMatch(result.note, /configure/);
});

const movement = () =>
  call("move", "editor_catalog", "read_example", { id: "keyboard-movement" });

test("a fresh 2D request can find real input code and use the exact advertised import action", async (t) => {
  const { studio, requests } = hosted(t, [[movement()]]);
  studio.createSnapshot = async (snapshot) => {
    studio.document = new Document(snapshot);
  };
  await runAgent(studio, "Сделай 2D игру со стрелками", {
    newProject: true,
    creation: { dimension: 2 },
  });
  const guide = requests[0].messages[0].content;
  assert.ok(
    guide.includes('"id":"keyboard-movement"'),
    "Missing real 2D example ID",
  );
  assert.match(guide, /Russian/);
  assert.match(guide, /read_example/);
  assert.ok(
    !guide.includes("```a2ui"),
    "The 2D build prompt embeds an unrelated interview",
  );
  assert.ok(size(guide) < 4200);
  assert.match(guide, /do not .*confirmation/i);
  assert.match(guide, /editor_task\/build/);
  assert.match(guide, /editor_project\/apply/);
  assert.ok(
    guide.includes("Assets/Scenes/Main.ascn"),
    "No active scene in the fresh game brief",
  );
  assert.ok(
    !requests[1].messages[0].content.includes('"id":"keyboard-movement"'),
    "Initial step is repeated after the reference was read",
  );
  const result = JSON.parse(requests[1].messages.at(-1).content);
  assert.match(
    result.files["Sources/Game.ada"],
    /getActionStrength\("MoveRight"\)/,
  );
  assert.equal(result.importTool, "editor_project/apply_example");
  assert.deepEqual(result.next, {
    name: "editor_project",
    action: "apply_example",
    arguments: {
      id: result.id,
      expectedGeneration: studio.document.contentGeneration,
    },
  });
  assert.equal(studio.document.contentGeneration, 0);
});

for (const mode of ["build", "plan"]) {
  test(
    "a reference read cannot recommend replacing the open project in " + mode,
    async (t) => {
      const { studio, requests } = hosted(t, [[movement()]]);
      studio.updateChat((chat) => {
        chat.sessions[0].mode = mode;
      });
      await runAgent(studio, "Explain how movement works");
      assert.equal(requests[0].mode, mode);
      const guide = requests[0].messages[0].content;
      assert.ok(!guide.includes('"id":"keyboard-movement"'));
      const result = JSON.parse(requests[1].messages.at(-1).content);
      assert.ok(!result.next);
      assert.ok(
        !JSON.stringify(result).includes("editor_examples_apply"),
        "Flat apply tool advertised on the grouped host",
      );
      if (mode === "plan") assert.ok(!result.importTool);
      assert.equal(studio.document.contentGeneration, 0);
    },
  );
}

test("a missing scene points to the exact read action and a recent example retains its playable source", async (t) => {
  const { studio, requests } = hosted(t, [
    [movement()],
    [call("missing", "editor_scene", "read", { path: "scene.json" })],
    [call("scene", "editor_scene", "read")],
    [call("paths", "editor_files", "list")],
  ]);
  await runAgent(studio, "Find how to move this player.");
  const receipt = (id) =>
    JSON.parse(
      requests.at(-1).messages.find((m) => m.toolCallID === id).content,
    );
  const missing = receipt("missing");
  assert.ok(missing.error);
  assert.match(
    missing.repairHint || "",
    /editor_scene.*"action":"read","arguments":\{\}/,
    "Missing scene read has no recovery step",
  );
  assert.equal(receipt("scene").path, "Assets/Scenes/Main.ascn");
  const example = receipt("move");
  assert.match(
    example.files?.["Sources/Game.ada"] || "",
    /getActionStrength\("MoveRight"\)/,
    "Earlier input example lost the complete gameplay source",
  );
  assert.ok(size(example) < 1600);
  assert.equal(studio.document.contentGeneration, 0);
});

test("duplicate components point to the exact operation without partially applying other edits", async (t) => {
  const rounds = [];
  const { studio, requests } = hosted(t, rounds);
  const entity = studio.scene.entities[0];
  const typeName = "AdaTransform.Transform";
  rounds.push([
    call("duplicate", "editor_project", "apply", {
      expectedGeneration: 0,
      files: [],
      operations: [
        { op: "renameEntity", entityID: entity.id, name: "Staged only" },
        {
          op: "addComponent",
          entityID: entity.id,
          typeName,
          payload: entity.components[typeName],
        },
      ],
    }),
  ]);
  assert.equal(await runAgent(studio, "Adjust the existing camera."), true);
  const failure = JSON.parse(requests[1].messages.at(-1).content);
  assert.ok(failure.error);
  assert.match(
    failure.repairHint || "",
    /operations\[1\].*setComponent/,
    "Duplicate has no targeted component repair",
  );
  assert.equal(studio.document.contentGeneration, 0);
  assert.equal(studio.document.undoStack.length, 0);
  assert.equal(studio.scene.entities[0].name, entity.name);
});

test("a rejected key cannot pass verification on a valid frame", () => {
  const frame = { currentFrame: true, diagnostics: [] };
  assert.equal(
    failedCheck("editor_play_input", { ...frame, ok: false }),
    true,
    "Rejected input marked as successful",
  );
  assert.equal(failedCheck("editor_play_input", { ...frame, ok: true }), false);
});

test("a newly installed project cannot inherit a frame or runtime errors from an unrelated game", async (t) => {
  const { studio, requests } = hosted(t);
  studio.renderedGeneration = 0;
  studio.runtimeValidation = {
    generation: 0,
    valid: false,
    diagnostics: ["OldGame.ada failed"],
  };
  studio.previewDiagnosticOwner = { document: studio.document };
  studio.install({ id: "another" }, template(2), { id: "project-repo" });
  assert.equal(
    studio.renderedGeneration,
    -1,
    "Previous viewport still matches generation zero",
  );
  assert.ok(!studio.previewDiagnosticOwner);
  assert.equal(await runAgent(studio, "Check the new game"), true);
  assert.ok(!JSON.stringify(requests).includes("OldGame.ada"));
});

test("a failed build reports this revision's error even when the previous generation has diagnostics", async (t) => {
  const { studio } = hosted(t);
  studio.runtimeValidation = {
    generation: 0,
    valid: false,
    diagnostics: [{ message: "Earlier error" }],
  };
  studio.document.write("Docs/change.txt", "Revision 1");
  studio.play = async () => {
    throw new Error("Cannot load this revision");
  };
  const result = await runTool(studio, "editor_build", {});
  assert.equal(result.generation, 1);
  assert.equal(result.valid, false);
  assert.equal(
    result.diagnostics[0].message,
    "Cannot load this revision",
    "Build replayed stale diagnostics",
  );
});

test("internal runtime feedback is never presented as a creator message", () => {
  const messages = [
    { role: "user", content: "Try the jump." },
    { role: "user", kind: "runtime-feedback", content: "runtime data" },
    { role: "assistant", content: "The jump failed." },
  ];
  assert.deepEqual(conversationRows(messages, []), [messages[0], messages[2]]);
});

async function runApproved(studio, steps) {
  await runTool(studio, "editor_plan_update", {
    goal: steps[0].title,
    steps: steps.map(({ title }) => ({ title, status: "pending" })),
  });
  studio.updateChat((chat) => {
    chat.sessions[0].planProposal.status = "running";
  });
  const plan = studio.session.planProposal;
  assert.equal(await runAgent(studio, plan.goal, { approvedPlan: plan }), true);
}

for (const outcome of [
  "failed",
  "repaired",
  "unmatched",
  "unavailable",
  "invalid filter",
  "unsupported suite",
  "corrected filter",
  "invalid play input",
  "different filter",
]) {
  test(
    "grouped verification reports actual checks for an approved plan: " +
      outcome,
    async (t) => {
      const steps = [{ title: "Test a jump", status: "done" }];
      const badFilter = ["invalid filter", "corrected filter"].includes(
        outcome,
      );
      const badInput = outcome === "invalid play input";
      const rejected = badFilter || badInput || outcome === "unsupported suite";
      const { studio } = hosted(t, [
        [
          call("write", "editor_files", "create", {
            path: "Docs/jump.txt",
            content: "Space",
          }),
        ],
        [call("build", "editor_task", "build")],
        [
          ...(outcome === "repaired"
            ? [call("retry", "editor_task", "build")]
            : []),
          badInput
            ? call("suite", "editor_play", "input", { key: 42 })
            : call("suite", "editor_task", "test", {
                filter: badFilter ? 123 : "jump",
              }),
          ...(rejected ? [call("other", "editor_task", "build")] : []),
          ...(outcome === "corrected filter" || outcome === "different filter"
            ? [
                call("correction", "editor_task", "test", {
                  filter: outcome === "different filter" ? "hud" : "jump",
                }),
              ]
            : []),
          call("plan", "editor_progress", "update", { steps }),
        ],
      ]);
      studio.providers[0].toolContracts =
        outcome === "unsupported suite" ? [2] : [2, 7, 8];
      studio.preview = {
        ready: true,
        frame: {},
        message: async () => ({
          adaScriptDrafts: true,
          playScenarios: true,
          adaScriptTests: true,
        }),
      };
      let builds = 0;
      const filters = [];
      studio.play = async () => {
        studio.renderedGeneration = studio.document.contentGeneration;
        const valid = ++builds > 1 || !["failed", "repaired"].includes(outcome);
        studio.runtimeValidation = {
          generation: studio.renderedGeneration,
          valid,
          diagnostics: valid ? [] : ["Invalid jump"],
        };
      };
      studio.runTool = async (name, args, options) => {
        if (name === "editor_script_tests") {
          filters.push(args.filter);
          if (outcome === "unavailable") throw new Error("Runtime unavailable");
          if (outcome === "different filter" && args.filter === "jump")
            return { status: "failed" };
          return { status: outcome === "unmatched" ? "no_matches" : "passed" };
        }
        return runTool(studio, name, args, options);
      };
      await runApproved(studio, steps);
      const status = (id) =>
        studio.chat.events.find((event) => event.id === id)?.status;
      assert.equal(status("write"), "done");
      assert.equal(status("plan"), "done");
      assert.equal(
        status("build"),
        ["failed", "repaired"].includes(outcome) ? "error" : "done",
        "Build status must reflect the returned result",
      );
      if (outcome === "repaired") assert.equal(status("retry"), "done");
      assert.equal(
        status("suite"),
        rejected ||
          ["unmatched", "unavailable", "different filter"].includes(outcome)
          ? "error"
          : "done",
      );
      if (rejected) {
        assert.deepEqual(
          filters,
          outcome === "corrected filter" ? ["jump"] : [],
        );
        assert.equal(status("other"), "done");
      }
      if (outcome === "corrected filter" || outcome === "different filter")
        assert.equal(status("correction"), "done");
      assert.equal(
        studio.session.planProposal.status,
        ["repaired", "corrected filter"].includes(outcome) ? "done" : "blocked",
        "Plan ignored outstanding checks",
      );
    },
  );
}

for (const key of ["Space", "Enter"]) {
  test(
    "an approved plan resolves only an equivalent re-ordered Play input retry: " +
      key,
    async (t) => {
      const steps = [{ title: "Verify jump", status: "done" }];
      const { studio } = hosted(t, [
        [
          call("write", "editor_files", "create", {
            path: "Docs/jump.txt",
            content: "Space",
          }),
        ],
        [
          call("first", "editor_play", "input", {
            key: "Space",
            phase: "press",
          }),
        ],
        [call("retry", "editor_play", "input", { phase: "press", key })],
        [call("finish", "editor_progress", "update", { steps })],
      ]);
      const attempted = [];
      studio.runTool = async (name, args, options) => {
        if (name === "editor_play_input") {
          attempted.push(args.key);
          return {
            ok: attempted.length > 1,
            currentFrame: true,
            diagnostics: [],
          };
        }
        return runTool(studio, name, args, options);
      };
      await runApproved(studio, steps);
      assert.deepEqual(attempted, ["Space", key]);
      assert.equal(
        studio.chat.events.find((e) => e.id === "first").status,
        "error",
      );
      assert.equal(
        studio.chat.events.find((e) => e.id === "retry").status,
        "done",
      );
      assert.equal(
        studio.session.planProposal.status,
        key === "Space" ? "done" : "blocked",
        "Play retry classification depended on JSON field order",
      );
    },
  );
}

test("an approved plan cannot commit a patch twice by reordering its fields", async (t) => {
  const steps = [{ title: "Explain jumping", status: "done" }];
  const path = "Docs/jump.txt";
  const { studio } = hosted(t, [
    [
      call("patch", "editor_files", "patch", {
        path,
        oldText: "jump",
        newText: "jump!",
      }),
    ],
    [
      call("replay", "editor_files", "patch", {
        newText: "jump!",
        oldText: "jump",
        path,
      }),
    ],
    [call("finish", "editor_progress", "update", { steps })],
  ]);
  studio.document.write(path, "Press Space to jump");
  const generation = studio.document.contentGeneration;
  const undoCount = studio.document.undoStack.length;
  await runApproved(studio, steps);
  assert.equal(studio.document.undoStack.length, undoCount + 1);
  assert.equal(
    await runTool(studio, "editor_file_read", { path }),
    "Press Space to jump!",
    "Equivalent patch was applied twice",
  );
  assert.equal(studio.document.contentGeneration, generation + 1);
  const replay = studio.snapshot.messages.find(
    (m) => m.toolCallID === "replay",
  );
  assert.ok(JSON.parse(replay.content).alreadyApplied);
  assert.equal(studio.session.planProposal.status, "done");
});

for (const path of ["Docs/jump.txt", "Docs/different.txt"]) {
  test(
    "a repair to the expected revision resolves only its original edit: " +
      path,
    async (t) => {
      const steps = [{ title: "Explain jumping", status: "done" }];
      const change = (expectedGeneration, path) => ({
        expectedGeneration,
        files: [{ path, content: "Space jumps" }],
        operations: [],
      });
      const { studio } = hosted(t, [
        [
          call(
            "invalid",
            "editor_project",
            "apply",
            change(1, "Docs/jump.txt"),
          ),
        ],
        [call("correct", "editor_project", "apply", change(0, path))],
        [call("finish", "editor_progress", "update", { steps })],
      ]);
      await runApproved(studio, steps);
      assert.equal(
        studio.chat.events.find((e) => e.id === "invalid").status,
        "error",
      );
      assert.equal(
        studio.chat.events.find((e) => e.id === "correct").status,
        "done",
      );
      assert.equal(studio.document.undoStack.length, 1);
      assert.equal(studio.document.contentGeneration, 1);
      assert.equal(
        studio.session.planProposal.status,
        path === "Docs/jump.txt" ? "done" : "blocked",
        "Corrected revision left the same committed edit unresolved",
      );
    },
  );
}

test("Ada AI keeps the full brief and one copy of a repeated read within the Cloud budget", async (t) => {
  const path = "Sources/Large.ada";
  const { studio, requests } = hosted(t, [
    [call("all", "editor_catalog", "describe_api")],
    ["a", "b"].map((id) => call(id, "editor_files", "read", { path })),
  ]);
  const source = "// " + "x".repeat(67997);
  studio.document.write(path, source);
  studio.updateChat((c) => (c.sessions[0].skills = ["ada-game-ui-recipes"]));
  const brief =
    "Build a runner. " + "удержание ".repeat(440) + "R resets the score.";
  assert.equal(await runAgent(studio, brief), true);
  assert.equal(requests.length, 3);
  const last = requests.at(-1);
  assert.ok(
    size(last) < 190000,
    "Hosted payload exceeds the Studio turn limit",
  );
  assert.ok(last.messages[0].content.includes("[ada-game-ui-recipes]"));
  assert.equal(last.messages.filter((m) => m.content === brief).length, 1);
  assert.equal(JSON.stringify(last.messages).split(source).length, 2);
  assert.deepEqual(
    last.messages.slice(-2).map((m) => m.toolCallID),
    ["a", "b"],
  );
  assert.equal(
    studio.snapshot.messages.filter((m) => m.content.includes(source)).length,
    2,
  );
});

test("an oversized batch keeps all call IDs, partial read notices and the actual failure", async (t) => {
  const paths = ["Sources/Alpha.ada", "Sources/Beta.ada"];
  const { studio, requests } = hosted(t, [
    [
      ...paths.map((path) => call(path, "editor_files", "read", { path })),
      call("stale", "editor_project", "apply", {
        expectedGeneration: 0,
        files: [],
        operations: [],
      }),
    ],
  ]);
  for (const path of paths)
    studio.document.write(path, "// " + "м/".repeat(31000));
  await runAgent(studio, "Check the rules and fix the score");
  const request = requests.at(-1);
  assert.ok(size(request) < 190000);
  const results = request.messages.filter((m) => m.role === "tool");
  assert.deepEqual(
    results.map((m) => m.toolCallID),
    [...paths, "stale"],
  );
  assert.ok(results.some((m) => /truncated|abbreviated/i.test(m.content)));
  assert.match(JSON.parse(results.at(-1).content).error, /Project changed/);
  assert.equal(studio.document.contentGeneration, 2);
});

test("a current annotated reference follows every vision tool round without replaying previous frames", async (t) => {
  const tool = (id, name) => [
    {
      type: "tool",
      call: { id, type: "function", function: { name, arguments: "{}" } },
    },
  ];
  const { studio, requests } = hosted(t, [
    tool("list", "editor_project_files"),
    tool("shot", "editor_play_capture"),
    tool("inspect", "editor_project_context"),
  ]);
  studio.billingMode = "codex";
  studio.providers[0].transport = "codex";
  studio.providers[0].models[0].vision = true;
  const image = "data:image/jpeg;base64," + "A".repeat(90000);
  const capture = "data:image/png;base64," + "B".repeat(110000);
  studio.annotateEntity(studio.scene.entities[0].id, { x: 20, y: 10 });
  studio.annotationDraft.note = "Move this item.";
  assert.ok(studio.addAnnotation());
  studio.updateChat((c) => {
    c.sessions[0].annotations[0].image = image;
  });
  studio.runTool = (name, args, options) =>
    name === "editor_play_capture"
      ? capture
      : runTool(studio, name, args, options);
  assert.equal(await runAgent(studio, studio.prompt), true);
  assert.equal(requests.length, 4);
  for (const [i, { messages }] of requests.entries()) {
    const reference = messages.find((m) =>
      m.content.includes('"imageIndex":1'),
    );
    assert.equal(
      reference?.images?.[0] === image,
      true,
      "Missing current annotated reference at round " + i,
    );
    const frames = messages.find((m) => m.content === "Current game frames");
    assert.equal(frames?.images?.[0] === capture, i === 2);
  }
  assert.equal(await runAgent(studio, "Now inspect the score."), true);
  assert.ok(requests.at(-1).messages.every((m) => !m.images));
});

test("a vision turn budgets complete screenshot sets together with active references", () => {
  const request = {
    role: "user",
    content: "Compare the result with these images.",
    images: Array(4).fill("data:image/jpeg;base64," + "A".repeat(120000)),
  };
  const shots = {
    role: "user",
    kind: "tool-images",
    content: "Current game frames",
    images: Array(2).fill("data:image/png;base64," + "B".repeat(160000)),
  };
  const activity = [
    {
      role: "assistant",
      content: "",
      toolCalls: [
        {
          id: "shot",
          function: { name: "editor_play_capture", arguments: "{}" },
        },
      ],
    },
    { role: "tool", toolCallID: "shot", content: "Image captured." },
  ];
  const options = { header: "Build.", vision: true, hosted: false };
  const history = [request, ...activity, shots];
  const messages = agentMessages(history, options);
  assert.deepEqual(messages.at(-1), {
    role: "user",
    content: shots.content,
    images: shots.images,
  });
  assert.ok(messages.some((m) => m.content === request.content));
  assert.ok(messages.flatMap((m) => m.images || []).join("").length <= 750000);
  const later = agentMessages([...history, ...activity], options);
  assert.ok(
    later.some((m) => m.images?.length === 4),
    "Active reference set disappeared after capture",
  );
  assert.ok(!later.some((m) => m.content === shots.content));
  assert.equal(request.images.length, 4);
});

test("text-only follow-ups discard stale frames and diagnostics without changing the saved chat", async (t) => {
  const { studio, requests } = hosted(t);
  const images = ["data:image/jpeg;base64,AQID"];
  studio.append({ role: "user", content: "Use WASD", images });
  studio.append({
    role: "user",
    kind: "tool-images",
    content: "Current game frames",
    images,
  });
  studio.append({
    role: "user",
    kind: "runtime-feedback",
    content: "stale-build",
  });
  studio.append({ role: "assistant", content: "I added movement." });
  studio.runtimeValidation = {
    generation: 0,
    valid: true,
    diagnostics: ["current-build"],
  };
  await runAgent(studio, "Now add jumping.");
  const { messages } = requests[0];
  assert.ok(
    messages.every((m) => !m.images),
    "Text-only Ada AI cannot receive images",
  );
  assert.ok(messages.some((m) => m.content === "Use WASD"));
  assert.ok(!JSON.stringify(messages).includes("stale-build"));
  assert.equal(JSON.stringify(messages).split("current-build").length, 2);
  assert.deepEqual(studio.snapshot.messages[0].images, images);
});

test("the grouped host names real actions and discovers workflows without repeating their descriptions", async (t) => {
  const { studio, requests } = hosted(t, [
    [call("search", "editor_catalog", "list_skills", { query: "game" })],
  ]);
  await runAgent(studio, "Make a game");
  const header = requests[0].messages[0].content;
  assert.ok(size(header) < 10000, "Do not resend the whole workflow directory");
  assert.match(header, /list_skills/);
  assert.match(header, /ada-game-builder/);
  assert.doesNotMatch(
    header,
    /use editor_plan_update with goal|editor_playtest_offer/,
  );
  const found = requests[1].messages.find((m) => m.toolCallID === "search");
  assert.ok(
    JSON.parse(found.content).skills.some((s) => s.id === "ada-game-builder"),
  );
});

test("repeated rejected edits keep the latest complete call and shape correction without spending context on copies", async (t) => {
  const reject = (id, content) => [
    call(id, "editor_project", "apply", {
      expectedGeneration: 0,
      files: [{ path: "Sources/Game.ada", content, operations: [] }],
    }),
  ];
  const source = "// repeated invalid source";
  const { studio, requests } = hosted(t, [
    reject("different", "// distinct"),
    reject("first", source),
    reject("second", source),
    reject("third", source),
    [call("resume", "editor_project", "context")],
  ]);
  assert.equal(await runAgent(studio, "Implement my gameplay"), true);
  for (const { messages } of requests.slice(4)) {
    const calls = messages.flatMap((m) => m.toolCalls ?? []);
    const ids = calls.map((c) => c.id);
    assert.ok(
      !ids.includes("first") && !ids.includes("second"),
      "Repeated malformed edits replayed to the model",
    );
    assert.ok(ids.includes("third") && ids.includes("different"));
    assert.deepEqual(
      messages.filter((m) => m.role === "tool").map((m) => m.toolCallID),
      ids,
    );
    const failure = JSON.parse(
      messages.find((m) => m.toolCallID === "third").content,
    );
    assert.equal(failure.attempts, 3);
    assert.match(failure.repairHint, /"files":\[\],"operations":\[\]/);
    assert.match(failure.repairHint, /same|unchanged/i);
    assert.ok(!failure.repairHint.includes(source));
  }
  assert.equal(
    studio.snapshot.messages.filter((m) => m.role === "tool").length,
    5,
  );
  assert.equal(studio.document.contentGeneration, 0);
});

test("broad catalog requests give the model indexes and targeted reads keep exact signatures and schemas", async (t) => {
  const ask = (id, action, query) =>
    call(id, "editor_catalog", action, { query });
  const { studio, requests } = hosted(t, [
    [
      ask("api", "describe_api"),
      ask("components", "describe_components"),
      ask("skills", "list_skills"),
    ],
    [
      ask("input", "describe_api", "Input"),
      ask("sprite", "describe_components", "AdaSprite.Sprite"),
      ask("workflow", "list_skills", "builder"),
    ],
  ]);
  await runAgent(
    studio,
    "Check the available input bindings and sprite fields.",
  );
  const read = (messages, id) =>
    messages.find((m) => m.toolCallID === id).content;
  for (const [id, name] of [
    ["api", "getActionStrength"],
    ["components", "AdaSprite.Sprite"],
    ["skills", "ada-game-builder"],
  ]) {
    const raw = read(studio.snapshot.messages, id);
    const index = read(requests[1].messages, id);
    assert.ok(
      size(index) < 12000,
      "Unfiltered catalog consumed a full model round: " + id,
    );
    assert.match(index, /query/i);
    assert.ok(index.includes(name));
    assert.ok(size(raw) > size(index));
  }
  for (const id of ["input", "sprite", "workflow"])
    assert.equal(
      read(requests[2].messages, id),
      read(studio.snapshot.messages, id),
    );
  const index = JSON.parse(read(requests[1].messages, "api"));
  const input = index.types.find((type) => type.name === "Input");
  assert.ok(
    input.members.includes("getActionStrength(String) -> Float"),
    "Catalog omits signature",
  );
  const transform = index.types.find((type) => type.name === "Transform");
  assert.ok(transform.members.includes("position: List<Float>"));
  assert.match(read(requests[2].messages, "input"), /getActionStrength/);
  assert.match(read(requests[2].messages, "sprite"), /defaultPayloadJSON/);
});

for (const selection of ["none", "code", "legacy"]) {
  test(
    "a short continuation prioritizes creator rules over tool history and selections: " +
      selection,
    async (t) => {
      const { studio, requests } = hosted(t);
      const rules = "Только стрелки. Без музыки. Три жизни. Сохрани рекорд.";
      if (selection === "code") {
        studio.latestCodeSelection = "лок".repeat(3000);
        assert.equal(await runAgent(studio, rules), true);
        assert.ok(
          requests.at(-1).messages.at(-1).content.includes("[Selected code]"),
        );
        studio.latestCodeSelection = "";
      } else {
        studio.append({
          role: "user",
          content:
            rules +
            (selection === "legacy"
              ? "\n[Selected code]\n" + "x".repeat(8000)
              : ""),
        });
      }
      const original = studio.snapshot.messages.find(
        (m) => m.role === "user" && !m.kind,
      ).content;
      for (let i = 0; i < 57; i++) {
        const id = "ref-" + i;
        studio.append({
          role: "assistant",
          content: "",
          toolContract: 2,
          toolCalls: [
            call(id, "editor_files", "read", { path: "Docs/Notes.txt" }).call,
          ],
        });
        studio.append({
          role: "tool",
          toolCallID: id,
          content: "Reference " + i + "x".repeat(3000),
        });
      }
      await runAgent(studio, "Continue");
      const history = requests.at(-1).messages;
      assert.ok(
        history.some((m) => m.content.startsWith(rules)),
        "Previous selection displaced creator instructions",
      );
      if (selection === "code")
        assert.ok(history.some((m) => m.content === rules));
      assert.ok(studio.snapshot.messages.some((m) => m.content === original));
      assert.equal(history.at(-1).content, "Continue");
    },
  );
}

test("oversized project instructions produce a bounded, actionable tool receipt rather than interrupting the turn", async (t) => {
  const { studio, requests } = hosted(t, [
    [call("state", "editor_project", "context")],
  ]);
  const rules = "# Controls\n" + "abc ".repeat(140000);
  studio.document.write("AGENTS.md", rules);
  assert.equal(await runAgent(studio, "Check the existing game"), true);
  const receipt = studio.snapshot.messages.find(
    (m) => m.toolCallID === "state",
  );
  const result = JSON.parse(receipt.content);
  assert.equal(result.generation, studio.document.contentGeneration);
  assert.match(result.note, /abbreviated/i);
  assert.match(receipt.content, /AGENTS\.md/);
  assert.ok(size(requests.at(-1)) < 190000);
  assert.ok(requests.at(-1).messages.some((m) => m.toolCallID === "state"));
  assert.equal(studio.document.contentGeneration, 1);
});

test("a selected entity and runtime diagnostics cannot crowd out the actual user request", async (t) => {
  const { studio, requests } = hosted(t);
  studio.document.scene((v) => {
    studio.selected = v.entities[1].id;
    v.entities[1].components["Game.Data"] = { text: "п".repeat(82000) };
  });
  studio.runtimeValidation = {
    valid: false,
    generation: studio.document.contentGeneration,
    diagnostics: [{ message: "Undefined name " + "エ".repeat(54000) }],
  };
  const prompt = "Fix this character and keep the rest of the level.";
  assert.equal(await runAgent(studio, prompt), true);
  const { messages } = requests[0];
  assert.ok(size(requests[0]) < 190000);
  assert.ok(messages.some((m) => m.content.includes(prompt)));
  assert.ok(messages.some((m) => m.content.includes(studio.selected)));
  assert.ok(messages.some((m) => m.content.includes("Undefined name")));
  assert.ok(messages.some((m) => /abbreviated/i.test(m.content)));
});

test("a large scene result retains revision, a useful entity index and the last goal", async (t) => {
  const { studio, requests } = hosted(t, [
    [call("scene", "editor_scene", "read")],
  ]);
  studio.document.scene((v) => {
    for (let i = 0; i < 800; i++)
      v.entities.push({
        ...v.entities[1],
        id: crypto.randomUUID(),
        name: i === 799 ? "Victory beacon" : "Rock " + i,
      });
  });
  await runAgent(studio, "Find the victory beacon");
  const response = requests
    .at(-1)
    .messages.find((m) => m.toolCallID === "scene");
  const result = JSON.parse(response.content);
  assert.match(result.revision, /^[a-f0-9]{64}$/);
  assert.ok(size(requests.at(-1)) < 190000);
  assert.match(result.note, /abbreviated/i);
  assert.ok(
    response.content.includes("Victory beacon"),
    "The usable part of a large scene omitted the target",
  );
});
