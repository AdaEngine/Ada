import assert from "node:assert/strict";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";
import { Window } from "happy-dom";

test("the scene objects panel resizes with pointer and keyboard", async () => {
  const webRoot = fileURLToPath(new URL("../", import.meta.url));
  const local = path.join(webRoot, ".local");
  await mkdir(local, { recursive: true });
  const scratch = await mkdtemp(path.join(local, "scene-panel-test-"));
  const window = new Window({ url: "http://localhost:8080/" });
  window.document.documentElement.style.fontSize = "16px";
  const observers = new Set();
  class ResizeObserver {
    constructor(update) {
      this.update = update;
    }
    observe() {
      observers.add(this.update);
    }
    disconnect() {
      observers.delete(this.update);
    }
  }
  for (const [key, value] of Object.entries({
    window,
    document: window.document,
    navigator: window.navigator,
    localStorage: window.localStorage,
    ResizeObserver,
    IS_REACT_ACT_ENVIRONMENT: true,
  })) {
    Object.defineProperty(globalThis, key, { value, configurable: true });
  }
  let availableHeight = 500;
  Object.defineProperties(window.HTMLElement.prototype, {
    clientHeight: {
      get() {
        return this.matches(".scene-sidebar")
          ? availableHeight
          : this.offsetHeight;
      },
    },
    offsetHeight: {
      get() {
        if (this.matches(".objects-panel"))
          return (
            parseFloat(this.style.getPropertyValue("--objects-height")) || 240
          );
        return this.matches(".entity-list")
          ? this.parentElement.offsetHeight - 140
          : 0;
      },
    },
  });
  const captured = new Set();
  window.HTMLElement.prototype.setPointerCapture = (id) => captured.add(id);

  const React = (await import("react")).default;
  const { createRoot } = await import("react-dom/client");
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  try {
    const output = path.join(scratch, "workspace.mjs");
    await build({
      stdin: {
        contents: `
          export { Workspace } from "./src/ui/workspace.jsx";
          export { studio } from "./src/ui/state.js";
        `,
        resolveDir: webRoot,
      },
      bundle: true,
      packages: "external",
      platform: "node",
      format: "esm",
      outfile: output,
      plugins: [
        {
          name: "omit-unrelated-code-editor",
          setup(build) {
            build.onResolve({ filter: /source-editor\.jsx$/ }, () => ({
              path: "source-editor",
              namespace: "fixture",
            }));
            build.onLoad({ filter: /.*/, namespace: "fixture" }, () => ({
              contents: "export function SourceEditor() { return null; }",
            }));
          },
        },
      ],
    });
    const { Workspace, studio } = await import(pathToFileURL(output));
    studio.workspace = { id: "scene-layout-fixture" };
    studio.document = { snapshot: { files: [] }, undoStack: [], redoStack: [] };
    studio.view = "preview";
    studio.playing = true;
    await React.act(async () =>
      root.render(React.createElement(Workspace, { hidden: true })),
    );
    const panel = host.querySelector(".objects-panel");
    const grip = () => panel.querySelector('[role="separator"]');
    assert.ok(grip(), "Expanded scene objects expose a resize grip");

    const updateLayout = () => {
      for (const update of observers) update();
    };
    const resetSize = (y, event) =>
      grip().dispatchEvent(
        new window.PointerEvent(event, {
          pointerId: 7,
          button: 0,
          clientY: y,
          bubbles: true,
        }),
      );
    const key = (key) =>
      grip().dispatchEvent(
        new window.KeyboardEvent("keydown", { key, bubbles: true }),
      );
    const height = () =>
      parseFloat(panel.style.getPropertyValue("--objects-height"));

    await React.act(async () => {
      resetSize(240, "pointerdown");
      resetSize(320, "pointermove");
      updateLayout();
    });
    assert.ok(captured.has(7));
    assert.equal(height(), 320);
    assert.equal(grip().getAttribute("aria-valuenow"), "320");
    assert.equal(grip().getAttribute("aria-controls"), panel.id);

    await React.act(async () => {
      resetSize(320, "pointercancel");
      resetSize(380, "pointermove");
    });
    assert.equal(height(), 320);

    grip().focus();
    await React.act(async () => key("ArrowUp"));
    assert.ok(height() < 320);
    assert.equal(document.activeElement, grip());
    await React.act(async () => key("End"));
    assert.equal(height(), 500);

    await React.act(async () => {
      availableHeight = 340;
      updateLayout();
    });
    assert.equal(height(), 340);
    assert.equal(grip().getAttribute("aria-valuemax"), "340");
    await React.act(async () => {
      availableHeight = 500;
      updateLayout();
    });
    assert.equal(height(), 500);

    await React.act(async () =>
      panel.querySelector('[aria-label="Collapse objects"]').click(),
    );
    assert.equal(grip(), null);
    await React.act(async () =>
      panel.querySelector('[aria-label="Expand objects"]').click(),
    );
    assert.equal(height(), 500);
    assert.ok(grip());
  } finally {
    await React.act(async () => root.unmount());
    await window.happyDOM.close();
    await rm(scratch, { recursive: true, force: true });
  }
});
