import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { template } from "../src/documents.js";
import { starterAssets } from "../scripts/starter-assets.mjs";

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const player = resolve(
  process.env.ADAENGINE_WASM_TEST_PLAYER ??
    "Editor/WebUI/.local/studio-web/player",
);
const origin = "http://localhost:38120";
const playerOrigin = "http://127.0.0.1:38121";
const fixtureServer = spawn(
  process.platform === "win32" ? "python" : "python3",
  [
    "Editor/WebUI/scripts/check-agent-player.py",
    "--port",
    "38120",
    "--player-port",
    "38121",
    "--player",
    player,
  ],
  { stdio: ["ignore", "pipe", "ignore"] },
);

const baseline = template(3);
function snapshot(shadowDistance, castShadows = true, project = baseline) {
  const value = structuredClone(project);
  const file = value.files.find((file) => file.path.endsWith(".ascn"));
  assert(file);
  const scene = JSON.parse(Buffer.from(file.data, "base64").toString());
  const sun = scene.entities.find((entity) => entity.name === "Sun");
  const light = sun.components["AdaScene.DirectionalLightComponent"];
  light.castShadows = castShadows;
  if (shadowDistance !== undefined) light.shadowDistance = shadowDistance;
  file.data = Buffer.from(JSON.stringify(scene)).toString("base64");
  return { ...value, editMode: true, revision: crypto.randomUUID() };
}

let browser;
try {
  await Promise.race([
    once(fixtureServer.stdout, "data"),
    once(fixtureServer, "exit").then(([code]) => {
      throw new Error(`QA server exited with ${code}`);
    }),
  ]);
  browser = await chromium.launch({
    executablePath: process.env.SAGA_CHROMIUM,
    args: [
      "--enable-unsafe-webgpu",
      ...(process.platform === "darwin" ? ["--use-angle=metal"] : []),
    ],
  });
  const page = await browser.newPage({
    viewport: { width: 1280, height: 720 },
  });
  // This fixture supplies its own scene, so it only needs the Player URL.
  await page.route(`${origin}/fixtures.json`, (route) =>
    route.fulfill({
      json: { examples: [], previewURL: `${playerOrigin}/studio-preview.html` },
    }),
  );
  await page.goto(origin);
  await page
    .frameLocator("iframe")
    .locator("#ada-canvas-root")
    .waitFor({ state: "attached" });
  const frame = page
    .frames()
    .find((frame) => frame.url().startsWith(playerOrigin));
  assert(frame);
  await frame.waitForFunction(() => globalThis.__adaStudioPreview === true);

  async function capture(value, contact = false) {
    const loaded = await page.evaluate(
      ({ payload, playerOrigin }) =>
        new Promise((resolve, reject) => {
          const target = document.querySelector("iframe").contentWindow;
          const protocol = "ada-studio-preview-v1";
          const id = crypto.randomUUID();
          const deadline = setTimeout(
            () => reject(new Error("Player load timed out")),
            100_000,
          );
          function receive(event) {
            if (
              event.source !== target ||
              event.origin !== playerOrigin ||
              event.data?.protocol !== protocol ||
              event.data.id !== id
            )
              return;
            clearTimeout(deadline);
            removeEventListener("message", receive);
            if (event.data.error) reject(new Error(event.data.error));
            else resolve(event.data.value);
          }
          addEventListener("message", receive);
          target.postMessage(
            { protocol, id, type: "load", payload },
            playerOrigin,
          );
        }),
      { payload: value, playerOrigin },
    );
    assert(loaded.ready && loaded.editMode);

    return frame.evaluate(async (contact) => {
      const command = contact
        ? {
            type: "camera",
            position: [1.12, 1.36, -2.08],
            rotation: [0.107, -0.246, 0.027, 0.963],
          }
        : {
            type: "camera",
            position: [0, 5, -34],
            rotation: [0.17, 0, 0, 0.985444],
          };
      const camera = JSON.parse(
        globalThis.__adaStudioEditor(JSON.stringify(command)),
      );
      if (
        camera.error ||
        Math.abs(camera.camera[14] - command.position[2]) > 0.001
      )
        throw new Error(camera.error ?? "Camera did not move");
      const host = globalThis.__adaSAGAHost;
      const readyAt = host.metrics().presentedFrames + 8;
      await new Promise((resolve) => {
        function settle() {
          if (host.metrics().presentedFrames >= readyAt) resolve();
          else requestAnimationFrame(settle);
        }
        requestAnimationFrame(settle);
      });
      const { pixels, width, height } = await host.captureNextFrame({
        signal: AbortSignal.timeout(5000),
      });
      if (contact) {
        if (width !== 1420 || height !== 800)
          throw new Error(`Unexpected contact viewport ${width} × ${height}`);
        // Two small floor patches immediately beside the planted boots.
        return [
          [658, 582],
          [784, 561],
        ].map(([x, y]) =>
          Array.from(
            { length: 225 },
            (_, i) =>
              pixels[4 * ((y + Math.floor(i / 15)) * width + x + (i % 15))],
          ),
        );
      }
      const digest = new Uint8Array(
        await crypto.subtle.digest("SHA-256", pixels),
      );
      return Array.from(digest, (byte) =>
        byte.toString(16).padStart(2, "0"),
      ).join("");
    }, contact);
  }

  const omitted = await capture(snapshot());
  assert.equal(
    await capture(snapshot(30)),
    omitted,
    "omitting shadowDistance must preserve its default of 30",
  );
  assert.equal(
    await capture(snapshot(100, false)),
    omitted,
    "the distant reference image must have no directional shadow",
  );
  assert.notEqual(
    await capture(snapshot(100)),
    omitted,
    "an authored shadowDistance of 100 must extend the directional shadow",
  );
  const starter = template(3, "3D Starter", {
    starterAssets: await starterAssets(),
  });
  await page.setViewportSize({ width: 1480, height: 1000 });
  await page.locator("iframe").evaluate((element) => {
    element.style.cssText =
      "width:1420px;height:800px;border:0;box-sizing:content-box";
  });
  const lit = await capture(snapshot(undefined, false, starter), true);
  const shadowed = await capture(snapshot(undefined, true, starter), true);
  for (const [foot, patch] of lit.entries()) {
    const darkened = patch.filter(
      (red, i) => red > 120 && red - shadowed[foot][i] > 28,
    );
    console.log("Shadowed floor pixels beside boot", foot, darkened.length);
    assert.ok(darkened.length > 80, "Shadow must reach each planted boot");
  }
  console.log(
    "PASS: WASM player honors the authored directional shadow distance and preserves the default.",
  );
} finally {
  await browser?.close();
  fixtureServer.kill();
}
