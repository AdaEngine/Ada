import test from "node:test";
import assert from "node:assert/strict";
import { build } from "esbuild";
import { Window } from "happy-dom";
import { mkdtemp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import path from "node:path";

let folder, ui, window, React, root, act, host;
const webRoot = fileURLToPath(new URL("../", import.meta.url));
test.before(async () => {
  await mkdir(path.join(webRoot, ".local"), { recursive: true });
  folder = await mkdtemp(path.join(webRoot, ".local/numeric-field-test-"));
  const catalogs = {};
  for (const lang of ["en", "ru"])
    catalogs[lang] = JSON.parse(
      await readFile(
        path.join(
          webRoot,
          `../Sources/AdaEditor/Assets/Localization/${lang}.json`,
        ),
        "utf8",
      ),
    );
  const output = path.join(folder, "ui.mjs");
  await build({
    stdin: {
      contents: `
    export {Inspector} from './src/ui/inspector.jsx';








    export {studio} from './src/ui/state.js';
    export {Document,template,scene} from './src/documents.js';


    export * from './src/localization.js';




  `,
      resolveDir: webRoot,
      loader: "jsx",
    },
    bundle: true,
    packages: "external",
    loader: { ".css": "empty" },
    platform: "node",
    format: "esm",
    outfile: output,
    define: { __STUDIO_AGENT_LOCALES__: JSON.stringify(catalogs) },
  });
  window = new Window({ url: "http://localhost:8080/" });
  for (const key of [
    "window",
    "document",
    "navigator",
    "HTMLElement",
    "Element",
    "Node",
    "MutationObserver",
    "localStorage",
    "sessionStorage",
    "getComputedStyle",
    "requestAnimationFrame",
    "cancelAnimationFrame",
  ])
    Object.defineProperty(globalThis, key, {
      value:
        key === "window"
          ? window
          : typeof window[key] === "function" &&
              /AnimationFrame|ComputedStyle/.test(key)
            ? window[key].bind(window)
            : window[key],
      configurable: true,
    });
  globalThis.IS_REACT_ACT_ENVIRONMENT = true;
  React = (await import("react")).default;
  act = React.act;
  ui = await import(pathToFileURL(output));
  host = document.createElement("div");
  document.body.append(host);
  root = (await import("react-dom/client")).createRoot(host);
});
test.after(async () => {
  if (root) await act(() => root.unmount());
  await window?.happyDOM.close();
  if (folder) await rm(folder, { recursive: true, force: true });
});
async function render(Component) {
  await act(() => root.render(React.createElement(Component)));
}
function language(lang) {
  ui.setLanguage(lang);
}
function prepare() {
  language("en");
  const { studio, Document, template } = ui;
  studio.document = new Document(template(3));
  studio.workspace = { id: "locale-test", revision: 7 };
  studio.selected =
    ui
      .scene(studio.snapshot)
      .entities.find((e) => e.components["AdaEngine.Transform"])?.id ??
    ui.scene(studio.snapshot).entities[0].id;
  studio.homePrompt = "";
  studio.billingMode = "byok";
  studio.running = false;
  return studio;
}

test("inspector numeric drag previews the number and commits one undoable edit", async () => {
  const s = prepare();
  const previewMessages = [];
  const originalMessage = s.preview.message;
  const originalReady = s.preview.ready;
  const originalRevision = s.preview.editorRevision;
  const originalGeneration = s.renderedGeneration;
  s.preview.ready = true;
  s.preview.editorRevision = "inspector-preview";
  s.renderedGeneration = s.document.contentGeneration;
  s.preview.message = async (type, payload) => {
    previewMessages.push({ type, ...payload });
  };
  try {
    await render(ui.Inspector);
    const field = host.querySelector('[aria-label="Position, X axis"]');
    assert.ok(field, "mounted Transform X numeric field");
    const component = Object.keys(s.entity.components).find((key) =>
      key.endsWith(".Transform"),
    );
    const x = () => s.entity.components[component].position[0];
    const before = x();
    const generation = s.document.generation;
    const pointer = (kind, x) =>
      act(() =>
        field.dispatchEvent(
          new window.PointerEvent(kind, {
            bubbles: true,
            clientX: x,
            clientY: 10,
            button: 0,
            pointerId: 1,
            pointerType: "mouse",
            isPrimary: true,
          }),
        ),
      );

    await pointer("pointerdown", 10);
    await pointer("pointermove", 13);
    assert.equal(host.querySelector("[data-numeric-scale]"), null);
    await pointer("pointermove", 45);
    assert.ok(
      host.querySelector("[data-numeric-scale]"),
      "horizontal drag shows the scale",
    );
    assert.equal(Number(field.textContent.trim()), before + 0.1);
    assert.equal(s.document.generation, generation);
    assert.equal(x(), before);
    assert.equal(previewMessages.at(-1).transform.position[0], before + 0.1);
    assert.equal(previewMessages.at(-1).revision, "inspector-preview");
    await pointer("pointercancel", 45);
    assert.equal(previewMessages.at(-1).transform.position[0], before);
    assert.equal(x(), before);
    await pointer("pointerdown", 10);
    await pointer("pointermove", 45);
    const beforeRelease = previewMessages.length;
    await pointer("pointerup", 45);
    assert.equal(host.querySelector("[data-numeric-scale]"), null);
    assert.equal(x(), before + 0.1);
    assert.equal(s.document.generation, generation + 1);
    assert.equal(previewMessages.length, beforeRelease);
    s.document.undo();
    assert.equal(x(), before);
  } finally {
    s.preview.message = originalMessage;
    s.preview.ready = originalReady;
    s.preview.editorRevision = originalRevision;
    s.renderedGeneration = originalGeneration;
  }
});
