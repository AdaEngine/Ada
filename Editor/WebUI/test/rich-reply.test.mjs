import assert from "node:assert/strict";
import { build } from "esbuild";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import test from "node:test";

const result = await build({
  stdin: {
    contents:
      'import React from "react";import {renderToStaticMarkup} from "react-dom/server";import {Markdown} from "./src/ui/chat-content.jsx";import {studio} from "./src/ui/state.js";export function render(text,interactive=true){studio.document={snapshot:{files:[{path:"Assets/key.png",data:"YWJj"}],messages:[]}};return renderToStaticMarkup(React.createElement(Markdown,{text,interactive}));}',
    loader: "jsx",
    resolveDir: fileURLToPath(new URL("..", import.meta.url)),
  },
  bundle: true,
  platform: "node",
  format: "cjs",
  write: false,
  loader: { ".css": "empty" },
  define: { __STUDIO_AGENT_LOCALES__: "{}" },
  logLevel: "silent",
});
globalThis.window = { addEventListener() {} };
const module = { exports: {} };
new Function("module", "exports", "require", result.outputFiles[0].text)(
  module,
  module.exports,
  createRequire(import.meta.url),
);
const { render } = module.exports;
const fence = (kind, value) =>
  "~~~".replaceAll("~", String.fromCharCode(96)) +
  kind +
  "\n" +
  value +
  "\n" +
  String.fromCharCode(96).repeat(3);

test("controls and task details render without a blank line after the table", () => {
  const html = render(
    "### Управление\n| Клавиша | Действие |\n|---|---|\n| A / D | Движение |\n| Space | Прыжок |\n| J / ЛКМ | Стрельба |\n| S | Тихо |\n| R | Перезапуск |\n**Первая задача:** *беги*\n- Один\n- Два\n1. Раз\n2. Два",
  );
  assert.ok(html.includes("<table>"), "Controls need a real table");
  assert.equal(html.match(/<td\b/g)?.length, 10);
  assert.match(html, /<th scope="col">Клавиша/);
  assert.match(html, /<strong>Первая задача:<\/strong>/);
  assert.match(html, /<em>беги/);
  assert.match(html, /<ul>/);
  assert.match(html, /<ol>/);
  assert.match(
    render(
      "x | y\n:---|---:\na\\|b | " +
        String.fromCharCode(96) +
        "c|d" +
        String.fromCharCode(96),
    ),
    /a\|b.*<code>c\|d/s,
  );
});
test("explicit previews and Markdown links resolve only safe local media", () => {
  const body =
    '<figure><img alt="Key" src="Assets/key.png"><figcaption><a href="https://example.org/key">Key</a></figcaption></figure>';
  const html = render(fence("ada-preview", body));
  assert.match(html, /<figure>/);
  assert.match(html, /src="data:image\/png;base64,YWJj"/);
  assert.match(html, /rel="noopener noreferrer"/);
  assert.match(
    render("[Library](https://example.org/)"),
    /href="https:\/\/example.org\//,
  );
  assert.match(render("![Key](Assets/key.png)"), /<img /);
  for (const value of [
    fence("html", body),
    fence("ada-preview", body).slice(0, -1),
    fence("ada-preview", body).slice(0, -3),
  ])
    assert.doesNotMatch(render(value), /<figure>|<img /);
  assert.doesNotMatch(render(fence("ada-preview", body), false), /<img /);
});
test("hostile content stays inert and has a readable fallback", () => {
  for (const value of [
    '<iframe src="https://tracker.test"></iframe>',
    '<img src="https://tracker.test/i">',
    '<img src="Assets/key.png" onerror="bad()">',
    '<a href="javascript:bad()">X</a>',
    "<svg><script>x</script></svg>",
    "<div style='color:red'>Danger</div>",
    '<a href="https://user@example.com">link</a>',
    "<p>".repeat(300),
  ]) {
    const html = render(fence("ada-preview", value));
    assert.doesNotMatch(
      html,
      /<(?:svg|script|iframe|img|a)\b| style="color:red/,
    );
    assert.ok(html.length > 40);
  }
  assert.doesNotMatch(
    render("[bad](javascript:bad) ![bad](https://example.org/pixel)"),
    /<a |<img /,
  );
  assert.match(render(fence("js", "**literal**")), /<code>\*\*literal\*\*/);
});
