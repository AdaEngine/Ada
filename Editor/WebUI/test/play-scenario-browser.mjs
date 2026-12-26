import assert from "node:assert/strict";
import { createReadStream } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { resolve, relative, extname } from "node:path";
import { build } from "esbuild";
import { browserExamples } from "../scripts/browser-examples.mjs";
import { questHud } from "../src/quest-hud.js";

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const output = resolve(
  process.env.ADAENGINE_WASM_TEST_DIST ?? ".build-tools/068-web",
);
const mime = {
  ".js": "text/javascript",
  ".mjs": "text/javascript",
  ".json": "application/json",
  ".html": "text/html",
  ".wasm": "application/wasm",
  ".png": "image/png",
};
const { outputFiles } = await build({
  stdin: {
    resolveDir: resolve("Editor/WebUI"),
    contents: `
    export { runAgent } from './src/agent.js';
    export { Studio } from './src/studio.js';
    export { Document, runnable, scene, scenePath } from './src/documents.js';
  `,
  },
  bundle: true,
  format: "esm",
  write: false,
});

function server(responder) {
  const instance = createServer((request, response) => {
    responder(
      new URL(request.url, "http://127.0.0.1").pathname,
      response,
    ).catch((error) => {
      response.writeHead(500).end(error.message);
    });
  });
  return new Promise((resolve, reject) => {
    instance.once("error", reject);
    instance.listen(0, "127.0.0.1", () => resolve(instance));
  });
}

async function serveFile(root, path, response) {
  const file = resolve(root, "." + path);
  if (
    relative(root, file).startsWith("..") ||
    !(await stat(file).catch(() => null))?.isFile()
  ) {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, {
    "Content-Type": mime[extname(file)] ?? "application/octet-stream",
  });
  createReadStream(file).pipe(response);
}

const sources = resolve(
  "Editor/Sources/AdaEditor/Assets/Examples/side-scroller-3d",
);
const nativeContract = JSON.parse(
  await readFile(
    new URL("../assets/agent-contract.json", import.meta.url),
    "utf8",
  ),
);
const example = browserExamples(nativeContract).find(
  (item) => item.id === "side-scroller-3d",
);
assert(example, "Bundled side-scroller-3d example is missing");
const scorePath = "Sources/Systems/ScoreSystem.ada";
const scoreSource = await readFile(resolve(sources, scorePath), "utf8");
const config = await readFile(resolve(sources, "Sources/Config.ada"), "utf8");
const feedback = await readFile(
  new URL("../assets/quest/Feedback.ada", import.meta.url),
  "utf8",
);
const hud = questHud(
  "Escape",
  "#31fae2",
  "station",
  {
    goal: "Escape",
    progress: "Run",
    fill: 0,
    finished: false,
    unlocked: false,
    won: false,
    pulse: false,
  },
  {},
);
const correct = "game.gameState.score += passed;";
const broken = "game.gameState.score += passed * 2;";
assert(scoreSource.includes(correct));

let editor, player, browser;
try {
  editor = await server(async (path, response) => {
    if (path === "/")
      response
        .writeHead(200, { "Content-Type": "text/html" })
        .end(
          '<!doctype html><meta charset="utf-8"><div id="viewport" style="width:480px;height:320px"></div>',
        );
    else if (path === "/fixture.js")
      response
        .writeHead(200, { "Content-Type": "text/javascript" })
        .end(outputFiles[0].contents);
    else await serveFile(resolve(output, "studio"), path, response);
  });
  const editorOrigin = `http://localhost:${editor.address().port}`;
  player = await server(async (path, response) => {
    if (path === "/studio-player-config.json")
      response
        .writeHead(200, { "Content-Type": "application/json" })
        .end(JSON.stringify({ allowedOrigins: [editorOrigin] }));
    else await serveFile(resolve(output, "player"), path, response);
  });
  const playerOrigin = `http://127.0.0.1:${player.address().port}`;
  browser = await chromium.launch({
    executablePath: process.env.SAGA_CHROMIUM,
    args: ["--enable-unsafe-webgpu"],
  });
  const page = await browser.newPage({
    viewport: { width: 1100, height: 680 },
    hasTouch: true,
  });
  page.on("pageerror", (error) => console.error(error.message));
  page.on("console", (message) => {
    if (message.text().startsWith("068 ")) console.log(message.text());
  });
  await page.goto(editorOrigin);
  const results = await page.evaluate(
    async ({
      example,
      playerOrigin,
      scorePath,
      scoreSource,
      config,
      feedback,
      hud,
      correct,
      broken,
    }) => {
      const { runAgent, Studio, Document, runnable, scene, scenePath } =
        await import("/fixture.js");
      const encode = (text) =>
        btoa(String.fromCharCode(...new TextEncoder().encode(text)));
      const decode = (value) =>
        new TextDecoder().decode(
          Uint8Array.from(atob(value), (c) => c.charCodeAt(0)),
        );
      const snapshot = {
        formatVersion: 1,
        title: "Side-scroller score regression",
        messages: [],
        files: Object.entries(example.files)
          .map(([path, text]) => ({ path, data: encode(text) }))
          .concat(
            Object.entries(example.assets ?? {}).map(([path, data]) => ({
              path,
              data,
            })),
          ),
      };
      const sourcePath = "Sources/Config.ada";
      // Bring the first obstacle close so the real, unmodified scoring and collision
      // systems can be exercised with one key press, independent of flight skill.
      snapshot.files.find((file) => file.path === sourcePath).data = encode(
        config
          .replace("obstacleStartX = 4.0", "obstacleStartX = -3.7")
          .replace("gapRange = 1.2", "gapRange = 0.0"),
      );
      snapshot.files.find((file) => file.path === scorePath).data =
        encode(scoreSource);
      const studio = new Studio();
      studio.document = new Document(snapshot);
      studio.account = { id: "fixture-owner" };
      studio.workspace = { id: "fixture-project", revision: 1 };
      studio.config = { previewURL: `${playerOrigin}/studio-preview.html` };
      studio.billingMode = "byok";
      studio.providerID = "fixture";
      studio.apiKey = studio.providerID;
      studio.modelID = "fixture";
      studio.providers = [
        { id: "fixture", models: [{ id: "fixture", tools: true }] },
      ];
      studio.changed = () => {};
      studio.emit = () => {};
      studio.save = async () => {};
      studio.preview.host = document.querySelector("#viewport");
      await studio.preview.load(runnable(studio.snapshot), studio.config, true);
      const activeFrame = studio.preview.frame;
      const scenario = {
        steps: [
          { t: 0, snapshot: "before" },
          { t: 0.1, key: "Space", phase: "down" },
          { t: 0.25, key: "Space", phase: "up" },
          { t: 0.6, snapshot: "scored" },
          { t: 1.35, snapshot: "stable" },
          { t: 1.5, key: "r", phase: "down" },
          { t: 1.65, key: "r", phase: "up" },
          { t: 1.8, snapshot: "reset" },
        ],
        assertions: [
          ["before", "score", 0],
          ["scored", "score", 1],
          ["stable", "score", 1],
          ["reset", "score", 0],
          ["reset", "best", 1],
        ].map(([checkpoint, field, equals]) => ({
          checkpoint,
          entity: "Game",
          component: "runner.state",
          field,
          equals,
        })),
      };
      const reports = [];
      const originalFetch = fetch.bind(window);
      let step = 0;
      const tool = (id, name, args) => ({
        type: "tool",
        call: { id, function: { name, arguments: JSON.stringify(args) } },
      });
      window.fetch = async (input, options) => {
        if (input !== "/v1/ai/generate") return originalFetch(input, options);
        const request = JSON.parse(options.body);
        if (
          !request.tools.some(
            (item) => item.function.name === "editor_play_run_scenario",
          )
        )
          throw new Error("Scenario tool is not advertised");
        const expected = [
          ["baseline", "passed"],
          ["fault", "failed"],
          ["repair", "passed"],
        ];
        const event = (() => {
          switch (step++) {
            case 0:
              return tool("baseline", "editor_play_run_scenario", scenario);
            case 1:
              return tool("insert", "editor_file_patch", {
                path: scorePath,
                oldText: correct,
                newText: broken,
              });
            case 2:
              return tool("fault", "editor_play_run_scenario", scenario);
            case 3:
              return tool("read-fault", "editor_file_read", {
                path: scorePath,
              });
            case 4: {
              const read = request.messages.find(
                (item) => item.toolCallID === "read-fault",
              );
              if (!read?.content.includes(broken))
                throw new Error(
                  "The scoring defect is missing from the source read",
                );
              return tool("fix", "editor_file_patch", {
                path: scorePath,
                oldText: broken,
                newText: correct,
              });
            }
            case 5:
              return tool("repair", "editor_play_run_scenario", scenario);
            default:
              return {
                type: "text",
                text: "Score regression reproduced and repair verified.",
              };
          }
        })();
        for (const [id, verdict] of expected) {
          const message = request.messages.find(
            (item) => item.toolCallID === id,
          );
          if (!message || reports.some((item) => item.id === id)) continue;
          const result = JSON.parse(message.content);
          reports.push({ id, ...result });
          if (result.verdict !== verdict || result.status !== "completed")
            throw new Error(JSON.stringify({ id, result }));
          if (
            id === "fault" &&
            !result.assertions.some(
              (item) => item.checkpoint === "scored" && item.actual === 2,
            )
          )
            throw new Error("Did not observe duplicate points in Play");
        }
        return new Response(
          [event, { type: "complete" }]
            .map((value) => `data: ${JSON.stringify(value)}\n`)
            .join(""),
        );
      };
      try {
        await runAgent(
          studio,
          "Verify scoring, reproduce a double score and repair it.",
        );
        if (reports.length !== 3)
          throw new Error(
            JSON.stringify({
              reports,
              recent: studio.snapshot.messages.slice(-5),
            }),
          );
        console.log(
          "068 scoring " +
            JSON.stringify(
              reports.map(({ id, verdict, assertions }) => [
                id,
                verdict,
                assertions.map((item) => item.actual),
              ]),
            ),
        );
        const restored =
          decode(
            studio.snapshot.files.find((item) => item.path === scorePath).data,
          ) === scoreSource;
        studio.billingMode = "ada";
        Object.assign(studio.providers[0], {
          hosted: true,
          toolContract: 2,
          toolContracts: [2, 7, 8],
        });
        studio.providers[0].models[0].vision = true;
        studio.refreshAI = async () => {
          studio.aiCatalog = { enabled: true, capabilities: ["llm"] };
          studio.aiBalance = { allowance: 1, available: 1 };
        };
        let visionReport;
        window.fetch = async (input, options) => {
          if (input !== "/v1/ai/generate") return originalFetch(input, options);
          const request = JSON.parse(options.body);
          if (request.toolContract !== 8)
            throw new Error("Expected Playground test contract 8");
          const previous = request.messages.find(
            (item) => item.toolCallID === "camera-check",
          );
          let event;
          if (!previous) {
            event = tool("camera-check", "editor_play", {
              action: "run_scenario",
              arguments: {
                steps: [
                  { t: 0.1, snapshot: "ready" },
                  { t: 0.2, capture: "ready-frame" },
                ],
                assertions: [
                  {
                    checkpoint: "ready",
                    entity: "Game",
                    component: "runner.state",
                    field: "score",
                    equals: 0,
                  },
                ],
              },
            });
          } else {
            visionReport = {
              result: JSON.parse(previous.content),
              image: request.messages.some((item) =>
                item.images?.some((image) => image.startsWith("data:image/")),
              ),
            };
            event = {
              type: "text",
              text: "The ready scene starts with score zero.",
            };
          }
          return new Response(
            [event, { type: "complete" }]
              .map((value) => `data: ${JSON.stringify(value)}\n`)
              .join(""),
          );
        };
        await runAgent(
          studio,
          "Verify the starting score and inspect the scene frame.",
        );
        if (visionReport?.result.verdict !== "passed" || !visionReport.image)
          throw new Error(
            JSON.stringify({
              visionReport,
              recent: studio.snapshot.messages.slice(-5),
            }),
          );
        console.log("068 grouped camera frame received");
        studio.document.write(sourcePath, config);
        const fixedRuns = [];
        for (let attempt = 0; attempt < 3; attempt++) {
          fixedRuns.push(
            await studio.runTool("editor_play_run_scenario", {
              clock: "ticks",
              width: 640,
              height: 360,
              steps: [
                { tick: 1, key: "Space", phase: "down" },
                { tick: 13, key: "Space", phase: "up" },
                { tick: 42, snapshot: "jump" },
                ...(attempt === 0 ? [{ tick: 42, capture: "jump-frame" }] : []),
              ],
              assertions: [
                {
                  checkpoint: "jump",
                  entity: "Game",
                  component: "runner.state",
                  field: "phase",
                  equals: 1,
                },
                {
                  checkpoint: "jump",
                  entity: "Player",
                  component: "Transform",
                  field: "position.1",
                  greaterThan: -2.5,
                },
              ],
            }),
          );
        }
        console.log(
          "068 fixed jumps " +
            JSON.stringify(
              fixedRuns.map((run) => ({
                verdict: run.verdict,
                tick: run.snapshots?.[0]?.tick,
                position: run.assertions?.[1]?.actual,
                frames: run.frames,
              })),
            ),
        );
        const sceneFile = scenePath(studio.snapshot);
        const gameScene = scene(studio.snapshot);
        studio.document.write(
          "Sources/UI/TestMenu.ada",
          `
          @scriptable(id: "fixture.menu")
          class TestMenu {
              @export var activated = false;
              @uiAction func start() {
                  activated = true;
                  print("Fixture menu started");
              }
              @uiAction func restart() {
                  if (activated) {
                      activated = false;
                      print("Fixture menu restarted");
                  }
              }
          }
        `,
        );
        const menuButton = (id, title) => ({
          id,
          type: "Button",
          arguments: { title: { value: title } },
          actions: { action: id },
          modifiers: [
            {
              id: `${id}-size`,
              type: "frame",
              arguments: { width: { value: 260 }, height: { value: 90 } },
            },
          ],
        });
        studio.document.write(
          "Assets/UI/TestMenu.ui",
          JSON.stringify({
            format: "ada.ui",
            schemaVersion: 1,
            actions: [
              { name: "start", parameters: [] },
              { name: "restart", parameters: [] },
            ],
            root: {
              id: "menu-test",
              type: "VStack",
              arguments: { spacing: { value: 30 } },
              children: [
                menuButton("start", "Start"),
                menuButton("restart", "Restart"),
              ],
            },
          }),
        );
        const game = gameScene.entities.find(
          (entity) => entity.name === "Game",
        );
        game.components["AdaUI.UIComponent"] = {
          kind: "ui",
          path: "@res://UI/TestMenu.ui",
          behaviour: "overlay",
          scriptActions: {
            start: { script: "fixture.menu", method: "start" },
            restart: { script: "fixture.menu", method: "restart" },
          },
        };
        game.components["AdaScene.ScriptableComponents"] = {
          scripts: [{ type: "fixture.menu", version: 1, payload: {} }],
        };
        studio.document.write(sceneFile, JSON.stringify(gameScene));
        const pointerRuns = [];
        for (const [kind, width, height] of [
          ["mouse", 640, 480],
          ["touch", 390, 700],
        ]) {
          const press = (t, y, phase) => ({
            t,
            pointer: { kind, phase, x: 0.5, y },
          });
          const result = await studio.runTool("editor_play_run_scenario", {
            width,
            height,
            steps: [
              press(0.3, 0.5 - 60 / height, "down"),
              press(0.5, 0.5 - 60 / height, "up"),
              press(0.8, 0.5 + 60 / height, "down"),
              press(1.0, 0.5 + 60 / height, "up"),
              { t: 1.3, snapshot: "after-restart" },
            ],
          });
          pointerRuns.push({ kind, ...result });
          console.log(
            "068 pointer " +
              JSON.stringify({
                kind,
                status: result.status,
                logs: result.logs,
                error: result.error,
              }),
          );
        }
        const suite = await studio.runTool("editor_script_tests", {});
        console.log("068 script suite " + JSON.stringify(suite));
        const absent = await studio.runTool("editor_script_tests", {
          filter: "does-not-match-a-test",
        });
        studio.document.write(
          "Tests/ScoreFailure.ada",
          '@test("Fixture score assertion")\nfunc fixtureFailure() { expectEqual(2, 1); }\n',
        );
        const failure = await studio.runTool("editor_script_tests", {
          filter: "fixtureFailure",
        });
        // Drive the real script binding one unit per tick and observe its
        // published width. Counting changes is independent of machine speed.
        studio.document.write(
          "Assets/UI/Quest.ui",
          JSON.stringify(hud.document),
        );
        Object.assign(game.components, hud.components);
        studio.document.write(sceneFile, JSON.stringify(gameScene));
        studio.document.write(
          "Sources/Feedback.ada",
          feedback.replace(
            "won = state.won;",
            'won = state.won; print("Gauge " + state.fill + " " + fill);',
          ) +
            `
            @system(id: "fixture.fill")
            class MoveGauge {
                @query(QuestDisplay) var displays;
                var tick = 0;
                func update(context) {
                    tick += 1;
                    for (var item in displays) {
                        if (tick <= 14) item.questDisplay.fill = tick * 1.0;
                        if (tick == 19) {
                            item.questDisplay.fill = 13.0;
                            item.questDisplay.finished = true;
                        }
                        if (tick == 21) {
                            item.questDisplay.fill = 0.0;
                            item.questDisplay.finished = false;
                        }
                    }
                }
            }
          `,
        );
        const gauge = await studio.runTool("editor_play_run_scenario", {
          clock: "ticks",
          steps: [{ tick: 25, snapshot: "restarted" }],
        });
        console.log("068 gauge " + JSON.stringify(gauge.logs ?? gauge.error));
        return {
          gauge,
          reports,
          suite,
          absent,
          failure,
          fixedRuns,
          pointerRuns,
          visionReport,
          unchangedEditFrame: studio.preview.frame === activeFrame,
          restored,
          testFrames: document.querySelectorAll(
            'div[aria-hidden="true"] iframe',
          ).length,
        };
      } finally {
        window.fetch = originalFetch;
        studio.preview.dispose();
      }
    },
    {
      example,
      playerOrigin,
      scorePath,
      scoreSource,
      config,
      feedback,
      hud,
      correct,
      broken,
    },
  );
  assert.equal(
    results.gauge.status,
    "completed",
    JSON.stringify(results.gauge),
  );
  const widths = results.gauge.logs
    .filter((line) => line.startsWith("Gauge "))
    .map((line) => line.slice(6).split(" ").map(Number));
  const moving = widths.filter(([target]) => target > 0 && target < 13);
  assert(moving.length >= 10, JSON.stringify(widths));
  assert(moving.every(([target, shown]) => Math.abs(target - shown) < 6));
  const updates = new Set(moving.map(([, shown]) => shown));
  assert(updates.size > 1, "The progress bar never moves");
  assert(updates.size <= 4, "Tiny steps rebuild the entire HUD every frame");
  const held = widths.filter(([target]) => target === 14);
  assert.equal(held.at(1)?.[1], 14, "The bar should settle when motion stops");
  const finish = widths.findLastIndex(([target]) => target === 14) + 1;
  assert.deepEqual(widths[finish], [13, 13]);
  assert.deepEqual(
    widths.slice(finish).find(([target]) => !target),
    [0, 0],
  );
  assert.deepEqual(
    results.reports.map(({ verdict }) => verdict),
    ["passed", "failed", "passed"],
  );
  assert(results.restored);
  assert(results.unchangedEditFrame);
  assert.equal(results.testFrames, 0);
  assert.equal(
    results.visionReport?.result.verdict,
    "passed",
    JSON.stringify(results.visionReport),
  );
  assert(results.visionReport.image, JSON.stringify(results.visionReport));
  for (const run of results.fixedRuns) {
    assert.equal(run.verdict, "passed", JSON.stringify(run));
    assert.equal(run.snapshots[0].tick, 42);
    assert(
      Math.abs(
        run.assertions[1].actual - results.fixedRuns[0].assertions[1].actual,
      ) < 0.0001,
    );
  }
  assert.deepEqual(results.fixedRuns[0].frames, [
    { checkpoint: "jump-frame", image: 1, tick: 42 },
  ]);
  assert(results.fixedRuns[0].images[0].startsWith("data:image/"));
  for (const run of results.pointerRuns) {
    assert.equal(run.status, "completed", JSON.stringify(run));
    assert.deepEqual(
      run.logs.filter((message) => message.startsWith("Fixture menu ")),
      ["Fixture menu started", "Fixture menu restarted"],
      JSON.stringify(run),
    );
  }
  assert.equal(results.suite.status, "passed", JSON.stringify(results.suite));
  assert(
    results.suite.tests.some(
      (item) => item.name.includes("scores once") && item.passed,
    ),
  );
  assert.equal(
    results.absent.status,
    "no_matches",
    JSON.stringify(results.absent),
  );
  assert.equal(
    results.failure.status,
    "failed",
    JSON.stringify(results.failure),
  );
  assert(
    results.failure.tests[0].diagnostics.some((message) =>
      message.includes("Tests/ScoreFailure.ada:"),
    ),
  );
  console.log(
    JSON.stringify(
      results.reports.map(({ id, verdict, generation, assertions }) => ({
        id,
        verdict,
        generation,
        scores: assertions.map(({ checkpoint, field, actual }) => ({
          checkpoint,
          field,
          actual,
        })),
      })),
      null,
      2,
    ),
  );
  console.log(
    `AdaScript tests: ${results.suite.passed} passed, filtered failure and unmatched filter verified.`,
  );
} finally {
  await browser?.close();
  editor?.close();
  player?.close();
}
