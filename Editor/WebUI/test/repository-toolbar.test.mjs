import assert from "node:assert/strict";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";
import { Window } from "happy-dom";

test("the repository toolbar groups branch selection and Changes in one disclosure", async () => {
  const webRoot = fileURLToPath(new URL("../", import.meta.url));
  const local = path.join(webRoot, ".local");
  await mkdir(local, { recursive: true });
  const scratch = await mkdtemp(path.join(local, "repository-toolbar-test-"));
  const window = new Window({ url: "http://localhost:8080/" });
  for (const [key, value] of Object.entries({
    window,
    document: window.document,
    navigator: window.navigator,
    localStorage: window.localStorage,
    IS_REACT_ACT_ENVIRONMENT: true,
  }))
    Object.defineProperty(globalThis, key, { value, configurable: true });

  const React = (await import("react")).default;
  const { createRoot } = await import("react-dom/client");
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  try {
    const output = path.join(scratch, "component.mjs");
    await build({
      stdin: {
        contents:
          'export { RepositoryControls } from "./src/ui/repository.jsx";',
        resolveDir: webRoot,
      },
      bundle: true,
      packages: "external",
      platform: "node",
      format: "esm",
      outfile: output,
    });
    const { RepositoryControls } = await import(pathToFileURL(output));
    const switched = [];
    const studio = {
      repository: {
        current: {
          repo: { defaultBranch: "main" },
          branch: "main",
          branches: ["main", "scene/lights"],
        },
        busy: false,
        writable: true,
        changes: [],
        switchBranch(branch) {
          switched.push(branch);
          return Promise.resolve(true);
        },
      },
    };
    await React.act(() =>
      root.render(React.createElement(RepositoryControls, { studio })),
    );
    const trigger = host.querySelector("button");
    assert.equal(
      trigger?.getAttribute("aria-label"),
      "Repository",
      "repository toolbar exposes one disclosure button",
    );
    assert.equal(trigger.getAttribute("aria-expanded"), "false");
    assert.equal(host.querySelector("select"), null);

    await React.act(() => trigger.click());
    const panel = document.getElementById(
      trigger.getAttribute("aria-controls"),
    );
    const branch = panel.querySelector("select");
    assert.equal(branch.value, "main");
    assert.equal(panel.querySelector("button").textContent.trim(), "Changes");

    branch.focus();
    await React.act(() =>
      branch.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Escape",
          bubbles: true,
        }),
      ),
    );
    assert.equal(trigger.getAttribute("aria-expanded"), "false");
    assert.equal(document.activeElement, trigger);

    await React.act(() => trigger.click());
    await React.act(() =>
      document.body.dispatchEvent(
        new window.PointerEvent("pointerdown", { bubbles: true }),
      ),
    );
    assert.equal(trigger.getAttribute("aria-expanded"), "false");

    await React.act(() => trigger.click());
    const currentPicker = host.querySelector("select");
    currentPicker.value = "scene/lights";
    await React.act(async () => {
      currentPicker.dispatchEvent(
        new window.Event("change", { bubbles: true }),
      );
    });
    assert.deepEqual(switched, ["scene/lights"]);
    assert.equal(trigger.getAttribute("aria-expanded"), "false");
    assert.equal(document.activeElement, trigger);
  } finally {
    await React.act(() => root.unmount());
    await window.happyDOM.close();
    await rm(scratch, { recursive: true, force: true });
  }
});
