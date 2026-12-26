import assert from "node:assert/strict";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import path from "node:path";
import test from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";
import { Window } from "happy-dom";
import { Document, template } from "../src/documents.js";

test("a reopened sent attachment opens the correct project image", async () => {
  const webRoot = fileURLToPath(new URL("../", import.meta.url));
  const local = path.join(webRoot, ".local");
  await mkdir(local, { recursive: true });
  const scratch = await mkdtemp(path.join(local, "chat-image-test-"));
  const window = new Window({ url: "http://localhost:8080/" });
  for (const [key, value] of Object.entries({
    window,
    document: window.document,
    navigator: window.navigator,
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
          'export { AttachmentChips } from "./src/ui/attachment-chips.jsx";',
        resolveDir: webRoot,
      },
      bundle: true,
      packages: "external",
      platform: "node",
      format: "esm",
      outfile: output,
    });
    const { AttachmentChips } = await import(pathToFileURL(output));
    const snapshot = template(2);
    const pixel =
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aDb8AAAAASUVORK5CYII=";
    const first = "Assets/Imports/first.png";
    const second = "Assets/Imports/second.png";
    snapshot.files.push(
      { path: first, data: pixel },
      { path: second, data: "Ag==" },
    );
    snapshot.messages.push({
      id: "sent",
      role: "user",
      content: "References",
      attachments: [
        { path: first, name: "image.png", kind: "image" },
        { path: second },
        {
          path: "Assets/Imports/deleted.png",
          name: "Missing.png",
          kind: "image",
        },
      ],
    });
    const opened = new Document(JSON.parse(JSON.stringify(snapshot))).snapshot;
    await React.act(() =>
      root.render(
        React.createElement(AttachmentChips, {
          items: opened.messages[0].attachments,
          files: opened.files,
        }),
      ),
    );
    const buttons = host.querySelectorAll("button");
    assert.equal(buttons.length, 2, "Sent images have working preview buttons");
    assert.equal(host.querySelectorAll("img").length, 2);
    buttons[0].focus();
    await React.act(() => buttons[0].click());
    const dialog = host.querySelector("dialog");
    assert.ok(dialog.open);
    assert.equal(
      dialog.querySelector("img").src,
      `data:image/png;base64,${pixel}`,
    );
    await React.act(() => dialog.querySelector("button").click());
    assert.equal(dialog.open, false);
    assert.equal(document.activeElement, buttons[0]);
    await React.act(() => buttons[1].click());
    assert.equal(dialog.querySelector("strong").textContent, "second.png");
    assert.equal(dialog.querySelector("img").src, "data:image/png;base64,Ag==");
  } finally {
    await React.act(() => root.unmount());
    await window.happyDOM.close();
    await rm(scratch, { recursive: true, force: true });
  }
});
