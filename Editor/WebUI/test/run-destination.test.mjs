import assert from "node:assert/strict";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import path from "node:path";
import test from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";
import { Window } from "happy-dom";

test("the browser destination is selectable before running the preview", async () => {
  const webRoot = fileURLToPath(new URL("../", import.meta.url));
  const local = path.join(webRoot, ".local");
  await mkdir(local, { recursive: true });
  const scratch = await mkdtemp(path.join(local, "run-destination-test-"));
  const window = new Window({ url: "http://localhost:8080/" });
  for (const [key, value] of Object.entries({
    window,
    document: window.document,
    navigator: window.navigator,
    localStorage: window.localStorage,
    innerWidth: 1024,
    innerHeight: 768,
    MutationObserver: window.MutationObserver,
    IS_REACT_ACT_ENVIRONMENT: true,
  })) {
    Object.defineProperty(globalThis, key, { value, configurable: true });
  }
  const React = (await import("react")).default;
  const { createRoot } = await import("react-dom/client");
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  try {
    const output = path.join(scratch, "toolbar.mjs");
    await build({
      entryPoints: [path.join(webRoot, "src/ui/run-destination.jsx")],
      bundle: true,
      packages: "external",
      platform: "node",
      format: "esm",
      outfile: output,
    });
    const { ProjectRunControls } = await import(pathToFileURL(output));
    const events = [];
    const render = (playing) =>
      React.act(() =>
        root.render(
          React.createElement(ProjectRunControls, {
            playing,
            onRun: () => events.push("run"),
            onStop: () => events.push("stop"),
          }),
        ),
      );
    await render(false);
    const trigger = host.querySelector('button[aria-label="Run Destination"]');
    assert.ok(trigger, "the toolbar needs a Run Destination picker");
    assert.match(trigger.textContent, /This browser/);
    await React.act(() => trigger.click());
    const choice = document.querySelector(
      '[role="menuitem"][aria-current="true"]',
    );
    assert.ok(choice);
    assert.equal(document.activeElement, choice);
    await React.act(() => choice.click());
    assert.equal(trigger.getAttribute("aria-expanded"), "false");
    assert.equal(document.activeElement, trigger);
    assert.deepEqual(events, []);
    await React.act(() => host.querySelector(".primary").click());
    assert.deepEqual(events, ["run"]);
    await render(true);
    assert.ok(trigger.disabled);
    await React.act(() => host.querySelector(".primary").click());
    assert.deepEqual(events, ["run", "stop"]);
  } finally {
    await React.act(() => root.unmount());
    await window.happyDOM.close();
    await rm(scratch, { recursive: true, force: true });
  }
});
