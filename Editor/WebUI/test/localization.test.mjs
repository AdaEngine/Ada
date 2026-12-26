import test from "node:test";
import assert from "node:assert/strict";
import { build } from "esbuild";
import { Window } from "happy-dom";
import { mkdtemp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import path from "node:path";
import { inspectLocalization } from "../scripts/check-localization.mjs";

let folder, ui, window, React, root, act, host;
const webRoot = fileURLToPath(new URL("../", import.meta.url));
test.before(async () => {
  await mkdir(path.join(webRoot, ".local"), { recursive: true });
  folder = await mkdtemp(path.join(webRoot, ".local/localization-test-"));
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
    export {Home} from './src/ui/home.jsx';
    export {Composer} from './src/ui/assistant.jsx';
    export {promptCompletion,requestPromptCompletion,validateCompletion} from './src/prompt-completion.js';
    export {Assets} from './src/ui/code-assets.jsx';
    export {ProjectOverview} from './src/ui/project-overview.jsx';
    export {Settings} from './src/ui/dialogs.jsx';
    export {RuntimeConsole} from './src/ui/runtime-console.jsx';
    export {SourceEditor} from './src/ui/source-editor.jsx';
    export {studio} from './src/ui/state.js';
    export {Document,template,scene} from './src/documents.js';
    export {normalizeInputActions} from './src/input-actions.js';
    export {AuthoringError} from './src/authoring-validation.js';
    export * from './src/localization.js';
    export {api} from './src/platform.js';
    export * from './src/editor-language.js';
    export {skillPresentation} from './src/skill-presentation.js';
    export {slashQuery,commandMatches} from './src/slash-commands.js';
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
test("typing in a long project chat updates the field before saving or publishing", async () => {
  const { studio, Composer, Document, template } = ui;
  const previous = {
    document: studio.document,
    workspace: studio.workspace,
    changed: studio.changed,
    prompt: studio.prompt,
    projectBrowser: studio.projectBrowser,
  };
  const snapshot = template(2);
  for (let index = 0; index < 580; index++)
    snapshot.messages.push({
      id: String(index),
      role: "tool",
      content: "Project tool history ".repeat(120),
    });
  const doc = new Document(snapshot);
  doc.chat((chat) => {
    chat.sessions.push({
      ...chat.sessions[0],
      id: "other",
      draft: "Other draft",
    });
  });
  let saves = 0;
  let hostRenders = 0;
  Object.assign(studio, {
    document: doc,
    workspace: { id: "long-chat" },
    prompt: "",
    projectBrowser: false,
    changed() {
      saves++;
      studio.emit();
    },
  });
  function Host() {
    React.useSyncExternalStore(studio.subscribe, studio.getVersion);
    hostRenders++;
    return React.createElement(Composer);
  }
  try {
    await render(Host);
    const rendersBefore = hostRenders;
    const field = host.querySelector("textarea");
    const type = (value) => {
      Object.getOwnPropertyDescriptor(
        window.HTMLTextAreaElement.prototype,
        "value",
      ).set.call(field, value);
      field.dispatchEvent(new window.Event("input", { bubbles: true }));
    };
    for (const draft of ["One", "One more", "One more revision"])
      await act(() => type(draft));
    assert.equal(field.value, "One more revision");
    assert.equal(studio.prompt, field.value);
    assert.equal(saves, 0, "Keystrokes must not save the full project");
    assert.equal(
      hostRenders,
      rendersBefore,
      "Keystrokes must not redraw the editor",
    );
    await act(() => new Promise((resolve) => setTimeout(resolve, 600)));
    assert.equal(saves, 1);
    assert.equal(studio.session.draft, "One more revision");
    await act(() => type("Keep this when switching"));
    await act(() => studio.switchSession("other"));
    assert.equal(studio.chat.sessions[0].draft, "Keep this when switching");
    assert.equal(field.value, "Other draft");
    await act(() => studio.switchSession("main"));
    assert.equal(field.value, "Keep this when switching");
  } finally {
    Object.assign(studio, previous);
    await act(() => root.render(null));
  }
});
test("opening the runtime console mounts its polling effect and shows current Player logs", async () => {
  language("en");
  const { studio, RuntimeConsole } = ui;
  const originalFrame = studio.preview.frame;
  const originalMessage = studio.preview.message;
  let reads = 0;
  studio.preview.frame = {};
  studio.preview.message = async () => {
    reads++;
    return ["QA round started", "QA star collected"];
  };
  try {
    await render(RuntimeConsole);
    assert.match(host.textContent, /QA round started/);
    assert.match(host.textContent, /QA star collected/);
    assert.equal(reads, 1);
    await act(() =>
      root.render(React.createElement(RuntimeConsole, { active: false })),
    );
    const atPause = reads;
    await act(() => new Promise((resolve) => setTimeout(resolve, 800)));
    assert.equal(reads, atPause);
    language("ru");
    await act(() =>
      root.render(React.createElement(RuntimeConsole, { active: false })),
    );
    assert.match(host.textContent, /Консоль/);
  } finally {
    await act(() => root.render(null));
    studio.preview.frame = originalFrame;
    studio.preview.message = originalMessage;
  }
});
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

test("input diagnostics follow language changes after the error was created", () => {
  language("en");
  let failure;
  try {
    ui.normalizeInputActions(
      [{ name: "Jump", deadZone: 0.2, bindings: [{ key: { _0: "space" } }] }],
      {
        defaultDeadZone: 0.2,
        bindings: [
          { kind: "key", name: "space", encoded: { key: { _0: " " } } },
        ],
      },
    );
  } catch (error) {
    failure = error;
  }
  assert.ok(failure);
  assert.match(failure.message, /Unsupported input binding/);
  language("ru");
  assert.match(failure.message, /Такая привязка ввода не поддерживается/);
  assert.equal(failure.diagnostics[0].message, failure.message);
  assert.equal(failure.diagnostics[0].path, "inputActions[0].bindings[0]");
  language("en");
});
test("component diagnostics translate both the envelope and the field error after a language switch", () => {
  language("en");
  const error = new ui.AuthoringError(
    "component.value",
    "entities.player.enabled",
    new ui.LocalizedError("Expected boolean"),
  );
  assert.match(error.message, /Expected boolean/);
  language("ru");
  assert.match(error.message, /Не удалось применить значение/);
  assert.match(error.message, /Нужно логическое значение/);
  assert.equal(error.diagnostics[0].detail, "Нужно логическое значение");
  assert.equal(error.diagnostics[0].path, "entities.player.enabled");
  language("en");
});

test("mounted panels change language and retain authored values and uncommitted input", async () => {
  const s = prepare();
  // A Russian object name is user data even when the interface is English.
  s.document.scene((value) => {
    value.entities.find((e) => e.id === s.selected).name = "Мой объект";
  });
  const documentBefore = s.document;
  const Panels = () =>
    React.createElement(
      React.Fragment,
      null,
      React.createElement(ui.Inspector),
      React.createElement(ui.Assets),
      React.createElement(ui.ProjectOverview),
    );
  await render(Panels);
  assert.doesNotMatch(
    host.textContent.replaceAll("Мой объект", ""),
    /[А-Яа-яЁё]/u,
  );
  assert.match(host.textContent, /Project assets/);
  assert.match(host.textContent, /Duplicate/);
  assert.match(host.textContent, /Private project · revision 7/);
  const name = host.querySelector(".inspector-content > label input");
  assert.equal(name.value, "Мой объект");
  const field = host.querySelector(
    ".component .field-label input:not([type=number]):not([type=color])",
  );
  assert.ok(field);
  await act(() => {
    Object.getOwnPropertyDescriptor(
      window.HTMLInputElement.prototype,
      "value",
    ).set.call(field, "unsaved field");
    field.dispatchEvent(new window.Event("input", { bubbles: true }));
  });
  language("ru");
  await render(Panels);
  assert.ok(host.textContent.includes(ui.t("Project assets")));
  assert.ok(host.textContent.includes(ui.t("Duplicate")));
  assert.equal(host.querySelector(".inspector-content > label input"), name);
  assert.equal(name.value, "Мой объект");
  if (field) assert.equal(field.value, "unsaved field");
  assert.equal(s.document, documentBefore);
  language("en");
  await render(Panels);
  assert.match(host.textContent, /Project assets/);
  assert.equal(name.value, "Мой объект");
});

test("changing the language in mounted Settings refreshes other mounted panels without clearing the API key", async () => {
  const s = prepare();
  s.providers = [
    {
      id: "fixture",
      title: "Fixture",
      models: [{ id: "plain", title: "Plain", tools: true }],
    },
  ];
  s.providerID = "fixture";
  s.modelID = "plain";
  s.account = { id: "settings-owner" };
  s.status = "saved";
  function SettingsHost() {
    React.useSyncExternalStore(s.subscribe, s.getVersion);
    return React.createElement(
      React.Fragment,
      null,
      React.createElement(ui.Settings),
      React.createElement(ui.ProjectOverview),
    );
  }
  await render(SettingsHost);
  const key = host.querySelector("input[type=password]");
  await enterField(key, "test-draft");
  const choice = host.querySelector('select[aria-label="Interface language"]');
  await act(() => {
    choice.value = "ru";
    choice.dispatchEvent(new window.Event("change", { bubbles: true }));
  });
  assert.equal(ui.currentLanguage(), "ru");
  assert.equal(
    host.querySelector("[role=dialog]").getAttribute("aria-label"),
    ui.t("Your assistant"),
  );
  assert.ok(
    host
      .querySelector(".project-overview")
      .textContent.includes(ui.t("YOUR PROJECT")),
  );
  assert.equal(host.querySelector("input[type=password]"), key);
  assert.equal(key.value, "test-draft");
  await act(() => {
    choice.value = "en";
    choice.dispatchEvent(new window.Event("change", { bubbles: true }));
  });
  assert.equal(
    host.querySelector("[role=dialog]").getAttribute("aria-label"),
    "Your assistant",
  );
  assert.equal(key.value, "test-draft");
  s.account = null;
  await act(() => root.render(null));
});

async function enterField(field, value) {
  await act(() => {
    Object.getOwnPropertyDescriptor(
      window.HTMLInputElement.prototype,
      "value",
    ).set.call(field, value);
    field.dispatchEvent(new window.Event("input", { bubbles: true }));
  });
}

async function chooseField(field, value) {
  await act(() => {
    field.value = value;
    field.dispatchEvent(new window.Event("change", { bubbles: true }));
  });
}

test("endpoint testing stages the catalog, cancels stale attempts and applies only an explicit selection", async () => {
  const s = prepare();
  const original = globalThis.fetch;
  s.account = { id: "gateway-owner" };
  s.status = "saved";
  s.settings = true;
  const model = () => host.querySelector('select[aria-label="Model"]');
  const provider = () => host.querySelector('select[aria-label="Provider"]');
  const url = () => host.querySelector("input[type=url]");
  const key = () => host.querySelector("input[type=password]");
  const action = () => host.querySelector(".endpoint-test button");
  const apply = () => host.querySelector(".assistant-connection .primary");
  const click = (button) => act(() => button.click());
  const base = "https://gateway.example.org/acme/v1";
  const catalog = () =>
    Response.json({ data: [{ id: "first" }, { id: "second" }] });
  try {
    await render(ui.Settings);
    assert.equal(model(), null);
    assert.ok(action().disabled);
    await enterField(url(), base + "/");
    assert.ok(action().disabled);
    await enterField(key(), "sample");
    let resolve, signal;
    globalThis.fetch = (_, options) =>
      new Promise((done) => {
        resolve = done;
        signal = options.signal;
      });
    await click(action());
    assert.equal(action().textContent, "Cancel");
    await click(action());
    assert.ok(signal.aborted);
    await act(() => resolve(catalog()));
    assert.equal(model(), null);
    await click(action());
    await chooseField(provider(), "anthropic");
    assert.ok(signal.aborted);
    await act(() => resolve(catalog()));
    assert.equal(model(), null);
    assert.equal(key().value, "");
    await enterField(url(), base);
    await enterField(key(), "fixture");
    globalThis.fetch = async () => new Response("fixture", { status: 401 });
    await click(action());
    assert.equal(model(), null);
    assert.match(
      host.querySelector('[role="alert"]').textContent,
      /Access denied/,
    );
    globalThis.fetch = async () => catalog();
    await click(action());
    assert.equal(model().value, "");
    assert.ok(apply().disabled);
    await chooseField(model(), "second");
    assert.ok(!apply().disabled);
    assert.equal(s.endpoint, null);
    await enterField(key(), "changed");
    assert.equal(model(), null);
    await click(action());
    await chooseField(model(), "second");
    await click(apply());
    assert.equal(s.endpoint.format, "anthropic");
    assert.equal(s.model.id, "second");
    assert.equal(s.endpoint.key, "changed");
    assert.equal(s.apiKey, "");
    await act(() => root.render(null));
    await render(ui.Settings);
    assert.equal(model().value, "second");
    await enterField(url(), "https://other.example.org/v1");
    assert.equal(key().value, "");
    assert.equal(model(), null);
    await enterField(key(), "different");
    globalThis.fetch = (_, options) =>
      new Promise((done) => {
        resolve = done;
        signal = options.signal;
      });
    await click(action());
    await act(() => root.render(null));
    assert.ok(signal.aborted);
    await act(() => resolve(catalog()));
    assert.equal(s.endpoint.base, base);
    assert.equal(s.endpoint.key, "changed");
  } finally {
    await act(() => root.render(null));
    globalThis.fetch = original;
    s.resetAssistantForAccount();
  }
});

test("application HTTP errors retain status while their message follows the current language", async () => {
  const original = globalThis.fetch;
  try {
    for (const [status, body, key] of [
      [500, {}, "Server error: {0}"],
      [
        402,
        {},
        "Not enough AI credits for this request. Check your balance in Cloud settings.",
      ],
      [
        403,
        { error: { message: "Active AI entitlement required" } },
        "Cloud Pro includes 500 AI credits per month. Subscribe to use Ada AI.",
      ],
    ]) {
      language("en");
      globalThis.fetch = async () => Response.json(body, { status });
      const error = await ui.api("/v1/ai/test").catch((error) => error);
      assert.equal(error.status, status);
      assert.equal(error.message, ui.t(key, status));
      language("ru");
      assert.equal(error.message, ui.t(key, status));
      assert.notEqual(error.message, key);
    }
  } finally {
    globalThis.fetch = original;
  }
});

test("existing application errors and viewport failures resolve in the current language", () => {
  const s = prepare();
  const error = new ui.LocalizedError("Unknown skill ID");
  s.fail(error);
  s.viewportError = error;
  assert.equal(s.error, "Unknown skill ID");
  language("ru");
  assert.equal(s.error, ui.t("Unknown skill ID"));
  assert.notEqual(s.error, "Unknown skill ID");
  assert.equal(s.viewportError, s.error);
  s.fail(new Error("ошибка из пользовательского кода"));
  language("en");
  assert.equal(s.error, "ошибка из пользовательского кода");
});

test("system language follows browser preference; new template names are localized only at creation", () => {
  language("system");
  Object.defineProperty(navigator, "languages", {
    value: ["ru-RU", "en"],
    configurable: true,
  });
  assert.equal(ui.currentLanguage(), "ru");
  const russian = ui.template(3);
  assert.equal(russian.title, "Долина ветров");
  language("en");
  assert.equal(ui.template(3).title, "Valley of winds");
  assert.equal(russian.title, "Долина ветров");
  assert.equal(ui.resolveLanguage("system", ["ja-JP"]), "en");
  localStorage.setItem("AdaEditor.language", "bad");
  assert.equal(ui.languagePreference(), "system");
});

test("workflow menu localizes bundled summaries and supports Russian search without changing instructions", () => {
  language("ru");
  const original = {
    id: "ada-assets",
    description: "Original workflow description",
    content: "Instructions",
  };
  const presented = ui.skillPresentation(original);
  assert.match(presented.description, /ресурсы/);
  assert.equal(presented.content, original.content);
  assert.equal(original.description, "Original workflow description");
  assert.equal(ui.commandMatches([presented], "ресурсы").length, 1);
  assert.equal(ui.slashQuery("/ресурсы", 8).query, "ресурсы");
  language("en");
  assert.equal(
    ui.skillPresentation(original).description,
    "Find, import and organize game assets.",
  );
});

test("open code search switches language without losing code, query, focus or caret", async () => {
  await act(() => root.render(null));
  language("en");
  const { EditorState, Compartment } = await import("@codemirror/state");
  const { EditorView } = await import("@codemirror/view");
  const { openSearchPanel, setSearchQuery, SearchQuery, getSearchQuery } =
    await import("@codemirror/search");
  const compartment = new Compartment();
  const parent = document.createElement("div");
  document.body.append(parent);
  const editor = new EditorView({
    parent,
    state: EditorState.create({
      doc: "// Русский комментарий\nvar score = 42;",
      selection: { anchor: 25 },
      extensions: compartment.of(ui.editorLanguageExtensions()),
    }),
  });
  try {
    openSearchPanel(editor);
    editor.dispatch({
      effects: setSearchQuery.of(
        new SearchQuery({
          search: "score",
          replace: "points",
          caseSensitive: true,
        }),
      ),
    });
    const input = editor.dom.querySelector('[name="search"]');
    input.focus();
    input.setSelectionRange(1, 4);
    language("ru");
    ui.refreshEditorLanguage(editor, compartment);
    assert.match(
      editor.dom.querySelector(".cm-search").textContent,
      /Заменить/,
    );
    assert.equal(editor.contentDOM.getAttribute("aria-label"), "Исходный код");
    assert.equal(getSearchQuery(editor.state).search, "score");
    assert.equal(getSearchQuery(editor.state).replace, "points");
    assert.equal(getSearchQuery(editor.state).caseSensitive, true);
    assert.equal(document.activeElement.getAttribute("name"), "search");
    assert.equal(document.activeElement.selectionStart, 1);
    assert.equal(document.activeElement.selectionEnd, 4);
    assert.equal(editor.state.selection.main.anchor, 25);
    assert.equal(
      editor.state.doc.toString(),
      "// Русский комментарий\nvar score = 42;",
    );
    const outside = document.createElement("input");
    document.body.append(outside);
    outside.focus();
    language("en");
    ui.refreshEditorLanguage(editor, compartment);
    assert.equal(document.activeElement, outside);
    assert.equal(getSearchQuery(editor.state).search, "score");
    assert.match(editor.dom.querySelector(".cm-search").textContent, /Replace/);
    outside.remove();
  } finally {
    editor.destroy();
    parent.remove();
  }
});

test("localization guard rejects literal and escaped Russian and accepts the native language name", async () => {
  const directory = path.join(folder, "guard");
  await mkdir(path.join(directory, "src"), { recursive: true });
  const file = path.join(directory, "src/fixture.jsx");
  for (const code of [
    'const x = "Привет";',
    'const x = "\\u041f\\u0440\\u0438\\u0432\\u0435\\u0442";',
    "const x = <p>Привет</p>;",
    "const x = `Привет ${name}`;",
  ]) {
    await writeFile(file, code);
    await assert.rejects(inspectLocalization(directory), /Hardcoded Russian/);
  }
  await writeFile(
    file,
    'const x = <option value="ru">Русский</option>; t("Find"); new LocalizedError("Invalid language");',
  );
  const inspected = await inspectLocalization(directory);
  assert.deepEqual([...inspected.keys].sort(), ["Find", "Invalid language"]);
});

test("Create offers game choices and accepts a local completion without sending it", async () => {
  const s = prepare();
  s.document = null;
  s.status = "saved";
  s.account = { id: "owner" };
  s.config = { enabled: true };
  s.creation = { dimension: 3, players: "single" };
  s.prompt = "";
  const originalSend = s.send,
    originalFetch = globalThis.fetch;
  const sends = [];
  s.send = async (...args) => sends.push(args);
  globalThis.fetch = async () => {
    throw new Error("Typing must not make an API request");
  };
  function CreateHost() {
    React.useSyncExternalStore(s.subscribe, s.getVersion);
    return React.createElement(ui.Home, { section: "create" });
  }
  const type = async (text) => {
    const textarea = host.querySelector("textarea");
    await act(() => {
      textarea.focus();
      Object.getOwnPropertyDescriptor(
        window.HTMLTextAreaElement.prototype,
        "value",
      ).set.call(textarea, text);
      textarea.dispatchEvent(new window.Event("input", { bubbles: true }));
    });
    await act(() => new Promise((resolve) => setTimeout(resolve, 340)));
    return textarea;
  };
  try {
    await render(CreateHost);
    assert.match(
      host.querySelector(".library-mascot img").src,
      /mascot-builder-v1/,
    );
    const dimension = host.querySelector('button[aria-label="Game dimension"]'),
      players = host.querySelector('button[aria-label="Player mode"]');
    assert.equal(
      dimension.closest(".composer-footer"),
      players.closest(".composer-footer"),
    );
    await act(() => dimension.click());
    assert.equal(dimension.getAttribute("aria-expanded"), "true");
    assert(
      document
        .querySelector("[role=menuitemradio][aria-checked=true]")
        .textContent.includes("3D"),
    );
    await act(() =>
      document.querySelectorAll("[role=menuitemradio]")[1].click(),
    );
    assert.equal(document.activeElement, dimension);
    await act(() => players.click());
    await act(() =>
      document.querySelectorAll("[role=menuitemradio]")[1].click(),
    );
    assert.deepEqual(s.creation, { dimension: 2, players: "multiplayer" });
    await act(() =>
      dimension.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "ArrowDown",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.equal(document.activeElement.getAttribute("aria-checked"), "true");
    await act(() =>
      document.activeElement.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Home",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert(document.activeElement.textContent.includes("3D"));
    assert.equal(s.creation.dimension, 2);
    await act(() =>
      document.activeElement.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Escape",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.equal(document.querySelector("[role=menu]"), null);
    assert.equal(document.activeElement, dimension);
    await act(() => players.click());
    await act(() =>
      host
        .querySelector("textarea")
        .dispatchEvent(new window.Event("pointerdown", { bubbles: true })),
    );
    assert.equal(document.querySelector("[role=menu]"), null);

    const textarea = await type("Create a plat");
    assert.ok(host.querySelector(".completion-mirror"));
    assert.equal(textarea.value, "Create a plat");
    assert.equal(sends.length, 0);
    await act(() =>
      textarea.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Tab",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.equal(
      textarea.value,
      "Create a platformer where I jump between floating islands and collect stars.",
    );
    assert.equal(sends.length, 0);
    await act(() =>
      textarea.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Enter",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.deepEqual(sends[0], [
      textarea.value,
      { creation: { dimension: 2, players: "multiplayer" }, newProject: true },
    ]);
    await type("Create a plat");
    await act(() =>
      textarea.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Escape",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.equal(host.querySelector(".completion-mirror"), null);
    await type("Create a puzzle");
    assert.ok(host.querySelector(".completion-mirror"));
    await act(() => {
      textarea.setSelectionRange(2, 2);
      textarea.dispatchEvent(
        new window.MouseEvent("mouseup", { bubbles: true }),
      );
      document.dispatchEvent(new window.Event("selectionchange"));
    });
    assert.equal(host.querySelector(".completion-mirror"), null);
    await type("Создай плат");
    assert.ok(
      host.querySelector(".completion-mirror").textContent.includes("прыгаю"),
    );
    assert.equal(textarea.value, "Создай плат");
    await act(() => textarea.blur());
    assert.equal(host.querySelector(".completion-mirror"), null);
    await act(() => {
      ui.setLanguage("ru");
      s.emit();
    });
    assert.ok(
      host
        .querySelector('button[aria-label="Размерность игры"]')
        .textContent.includes("2D"),
    );
    assert.ok(host.textContent.includes(ui.t("Multiplayer")));
  } finally {
    s.send = originalSend;
    globalThis.fetch = originalFetch;
    await act(() => root.render(null));
  }
});

test("completion preserves the exact prefix and never offers one inside selections, commands or URLs", () => {
  language("en");
  assert.equal(
    ui.promptCompletion("Create a plat", 13),
    "former where I jump between floating islands and collect stars.",
  );
  const input = "  cReAtE a plat";
  assert.equal(
    (input + ui.promptCompletion(input, input.length)).slice(0, input.length),
    input,
  );
  for (const text of ["/ada-", "https://", "Done.", "x", "Create a game /ada-"])
    assert.equal(ui.promptCompletion(text, text.length), "");
  assert.equal(ui.promptCompletion("Create a plat", 2), "");
  assert.equal(ui.promptCompletion("Create a plat", 13, 2), "");
});

test("Create accepts multiple picked, pasted and dropped media, shows removable chips and can send attachments without text", async () => {
  const s = prepare();
  s.document = null;
  s.homeAttachments = [];
  s.prompt = "";
  s.status = "saved";
  s.account = { id: "owner" };
  s.config = { enabled: true };
  const originalSend = s.send,
    calls = [];
  s.send = async (...args) => calls.push(args);
  function CreateHost() {
    React.useSyncExternalStore(s.subscribe, s.getVersion);
    return React.createElement(ui.Home, { section: "create" });
  }
  const settle = async () => {
    for (let i = 0; i < 5; i++)
      await new Promise((resolve) => setImmediate(resolve));
  };
  const media = (name) => new window.File([new Uint8Array([1, 2, 3])], name);
  try {
    await render(CreateHost);
    const picker = host.querySelector("input[type=file][multiple]"),
      plus = host.querySelector('button[aria-label="Attach a file"]');
    assert(picker);
    assert.equal(plus.disabled, false);
    assert(picker.accept.includes(".mp3"));
    assert(picker.accept.includes(".glb"));
    let opened = false;
    picker.click = () => {
      opened = true;
    };
    await act(() => plus.click());
    assert.equal(opened, true);
    Object.defineProperty(picker, "files", {
      value: [media("character.glb"), media("music.wav")],
      configurable: true,
    });
    await act(async () => {
      picker.dispatchEvent(new window.Event("change", { bubbles: true }));
      await settle();
    });
    assert.equal(s.homeAttachments.length, 2);
    assert.equal(host.querySelectorAll(".composer-attachment").length, 2);
    assert.ok(host.textContent.includes("character.glb"));
    assert.ok(host.textContent.includes("music.wav"));
    assert.equal(host.querySelector("button[type=submit]").disabled, false);
    await act(() =>
      host
        .querySelector('button[aria-label="Remove attachment character.glb"]')
        .click(),
    );
    assert.equal(s.homeAttachments.length, 1);
    const paste = new window.Event("paste", {
      bubbles: true,
      cancelable: true,
    });
    Object.defineProperty(paste, "clipboardData", {
      value: { files: [media("pasted.glb")] },
    });
    await act(async () => {
      host.querySelector("textarea").dispatchEvent(paste);
      await settle();
    });
    assert.equal(paste.defaultPrevented, true);
    assert.equal(s.homeAttachments.length, 2);
    const drop = new window.Event("drop", { bubbles: true, cancelable: true });
    Object.defineProperty(drop, "dataTransfer", {
      value: { files: [media("dropped.ogg")], types: ["Files"] },
    });
    await act(async () => {
      host.querySelector("form").dispatchEvent(drop);
      await settle();
    });
    assert.equal(drop.defaultPrevented, true);
    assert.equal(s.homeAttachments.length, 3);
    await act(() => host.querySelector("button[type=submit]").click());
    assert.equal(calls.length, 1);
    assert.equal(calls[0][0], "");
    assert.equal(s.homeAttachments.length, 3);
    await act(() => {
      language("ru");
      s.emit();
    });
    assert(host.querySelector('[aria-label="Убрать вложение music.wav"]'));
  } finally {
    s.send = originalSend;
    s.homeAttachments = [];
    await act(() => root.render(null));
  }
});

test("selected Codex completes arbitrary drafts, cancels stale requests and only appends after Tab", async () => {
  const s = prepare();
  s.document = null;
  s.prompt = "";
  s.homeAttachments = [];
  s.status = "saved";
  s.account = { id: "owner" };
  s.config = { enabled: true };
  s.providers = [
    {
      id: "local-codex",
      title: "Codex",
      transport: "codex",
      models: [{ id: "selected-model", title: "Selected", tools: true }],
    },
  ];
  s.providerID = "local-codex";
  s.modelID = "selected-model";
  s.billingMode = "codex";
  const originalFetch = globalThis.fetch,
    calls = [];
  globalThis.fetch = (url, options) => {
    assert.equal(url, "/v1/ai/complete");
    return new Promise((resolve) =>
      calls.push({
        body: JSON.parse(options.body),
        signal: options.signal,
        resolve,
      }),
    );
  };
  function Host() {
    React.useSyncExternalStore(s.subscribe, s.getVersion);
    return React.createElement(ui.Home, { section: "create" });
  }
  const settle = async () => {
    for (let i = 0; i < 3; i++)
      await new Promise((resolve) => setImmediate(resolve));
  };
  const type = async (text) => {
    const textarea = host.querySelector("textarea");
    await act(() => {
      textarea.focus();
      Object.getOwnPropertyDescriptor(
        window.HTMLTextAreaElement.prototype,
        "value",
      ).set.call(textarea, text);
      textarea.dispatchEvent(new window.Event("input", { bubbles: true }));
    });
    await act(() => new Promise((resolve) => setTimeout(resolve, 740)));
    return textarea;
  };
  const response = (suffix) =>
    new Response(
      "data: " + JSON.stringify({ type: "completion", suffix }) + "\n\n",
      { headers: { "Content-Type": "text/event-stream" } },
    );
  try {
    await render(Host);
    const textarea = await type("A space bakery where");
    assert(host.querySelector(".composer-focused"));
    assert.equal(calls.length, 1);
    assert.equal(calls[0].body.model, "selected-model");
    assert.equal(calls[0].body.text, textarea.value);
    assert(!("tools" in calls[0].body));
    assert(!("apiKey" in calls[0].body));
    assert(!("messages" in calls[0].body));
    await type("A space bakery where I");
    assert.equal(calls[0].signal.aborted, true);
    await act(async () => {
      calls[0].resolve(response(" OLD suggestion"));
      await settle();
    });
    assert.equal(host.querySelector(".completion-mirror"), null);
    assert.equal(calls.length, 2);
    await act(async () => {
      calls[1].resolve(response(" bake bread in zero gravity."));
      await settle();
    });
    assert(
      host
        .querySelector(".completion-mirror")
        .textContent.includes("zero gravity"),
    );
    assert.equal(textarea.value, "A space bakery where I");
    assert.equal(s.running, false);
    assert.equal(s.document, null);
    await act(() =>
      textarea.dispatchEvent(
        new window.KeyboardEvent("keydown", {
          key: "Tab",
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.equal(
      textarea.value,
      "A space bakery where I bake bread in zero gravity.",
    );
    await act(() => textarea.blur());
    assert.equal(host.querySelector(".composer-focused"), null);
  } finally {
    globalThis.fetch = originalFetch;
    await act(() => root.render(null));
  }
});

test("completion transport handles split SSE and rejects oversized or non-text suggestions", async () => {
  const bytes = new TextEncoder().encode(
    'data: {"type":"completion","suffix":" another world"}\n\n',
  );
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(bytes.slice(0, 23));
      controller.enqueue(bytes.slice(23));
      controller.close();
    },
  });
  let observed;
  assert.equal(
    await ui.requestPromptCompletion(
      { text: "Build a game" },
      undefined,
      async (url, options) => {
        observed = JSON.parse(options.body);
        return new Response(stream, {
          headers: { "Content-Type": "text/event-stream" },
        });
      },
    ),
    " another world",
  );
  assert.equal(observed.text, "Build a game");
  assert.equal(ui.validateCompletion("prefix suffix", "prefix"), " suffix");
  assert.equal(ui.validateCompletion("x".repeat(241), "prefix"), "");
  assert.equal(ui.validateCompletion("bad\nline", "prefix"), "");
  assert.equal(ui.validateCompletion({ suffix: "bad" }, "prefix"), "");
});

test("Create remains available after returning from a project and isolates its draft and attachments", async () => {
  const s = prepare();
  s.account = { id: "owner" };
  s.status = "saved";
  s.config = { enabled: true };
  s.projectBrowser = true;
  s.libraryView = "create";
  s.homePrompt = "";
  s.homeAttachments = [];
  const previous = s.document,
    selected = s.selected,
    preview = s.preview;
  previous.write("Docs/keep.md", "Existing project edit");
  previous.chat((chat) => {
    chat.sessions[0].draft = "Unsent project chat";
  });
  s.prompt = "Unsent project chat";
  const snapshot = JSON.stringify(previous.snapshot),
    undo = previous.undoStack.length;
  const oldChanged = s.changed,
    oldSave = s.save,
    oldSend = s.send;
  let changes = 0,
    sends = [];
  s.changed = () => {
    changes++;
  };
  s.save = async () => {};
  s.send = async (...args) => sends.push(args);
  function Host() {
    React.useSyncExternalStore(s.subscribe, s.getVersion);
    return s.projectBrowser
      ? React.createElement(ui.Home, { section: "create" })
      : React.createElement(ui.Composer);
  }
  const settle = async () => {
    for (let n = 0; n < 4; n++)
      await new Promise((resolve) => setImmediate(resolve));
  };
  try {
    await render(Host);
    assert(host.querySelector(".resume-project"));
    const field = host.querySelector(".home-composer textarea");
    assert(field);
    assert.equal(field.value, "");
    await act(() => {
      Object.getOwnPropertyDescriptor(
        window.HTMLTextAreaElement.prototype,
        "value",
      ).set.call(field, "New idea");
      field.dispatchEvent(new window.Event("input", { bubbles: true }));
    });
    assert.equal(s.homePrompt, "New idea");
    assert.equal(s.prompt, "Unsent project chat");
    assert.equal(s.session.draft, "Unsent project chat");
    assert.equal(JSON.stringify(previous.snapshot), snapshot);
    assert.equal(changes, 0);
    const picker = host.querySelector("input[type=file][multiple]");
    Object.defineProperty(picker, "files", {
      value: [new window.File([new Uint8Array([1, 2, 3])], "new.glb")],
      configurable: true,
    });
    await act(async () => {
      picker.dispatchEvent(new window.Event("change", { bubbles: true }));
      await settle();
    });
    assert.equal(s.homeAttachments.length, 1);
    assert.equal(s.session.attachments.length, 0);
    assert.equal(JSON.stringify(previous.snapshot), snapshot);
    const continuation = [...host.querySelectorAll("button")].find((button) =>
      button.textContent.includes("Continue working"),
    );
    await act(() => continuation.click());
    assert.equal(s.projectBrowser, false);
    assert.equal(host.querySelector("textarea").value, "Unsent project chat");
    assert.equal(s.document, previous);
    assert.equal(s.preview, preview);
    assert.equal(s.selected, selected);
    assert.equal(previous.undoStack.length, undo);
    await act(async () => {
      await s.browseProjects(false, "create");
    });
    assert.equal(
      host.querySelector(".home-composer textarea").value,
      "New idea",
    );
    assert.equal(host.querySelectorAll(".composer-attachment").length, 1);
    await act(() => host.querySelector("button[type=submit]").click());
    assert.equal(sends.length, 1);
    assert.equal(sends[0][0], "New idea");
    assert.equal(sends[0][1].newProject, true);
    assert.equal(JSON.stringify(previous.snapshot), snapshot);
    assert.equal(s.prompt, "Unsent project chat");
  } finally {
    s.changed = oldChanged;
    s.save = oldSave;
    s.send = oldSend;
    s.homeAttachments = [];
    s.homePrompt = "";
    await act(() => root.render(null));
  }
});
