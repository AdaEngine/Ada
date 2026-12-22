import test from "node:test";
import assert from "node:assert/strict";
import { Preview } from "../src/preview.js";

function harness(autoReply = true, debugFrameRate = false) {
  let listener;
  const frames = [],
    sent = [],
    states = [];
  globalThis.window = {
    addEventListener(type, callback) {
      if (type === "message") listener = callback;
    },
  };
  globalThis.location = {
    protocol: "http:",
    hostname: "localhost",
    origin: "http://localhost:18443",
  };
  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: { gpu: {} },
  });
  globalThis.document = {
    createElement() {
      const frame = {
        setAttribute() {},
        remove() {
          this.removed = true;
        },
        contentWindow: {
          postMessage(message, origin) {
            sent.push({ message, origin, frame });
            if (autoReply) queueMicrotask(() => reply(sent.at(-1)));
          },
        },
      };
      frames.push(frame);
      return frame;
    },
  };
  const reply = (item, changes = {}) =>
    listener({
      source: item.frame.contentWindow,
      origin: "http://127.0.0.1:18444",
      data: {
        protocol: "ada-studio-preview-v1",
        id: item.message.id,
        value: { ready: true },
      },
      ...changes,
    });
  const preview = new Preview((state) => states.push(state), debugFrameRate);
  preview.host = {
    append(frame) {
      queueMicrotask(() => frame.onload());
    },
  };
  return {
    preview,
    frames,
    sent,
    states,
    reply,
    dispatch: (event) => listener(event),
  };
}
const config = { previewURL: "http://127.0.0.1:18444/studio-preview.html" };
const fakeCredential = "test value";
const snapshot = {
  title: "Scene",
  files: [{ path: ".ada/project.json", data: "e30=" }],
  messages: [{ content: "private chat" }],
  apiKey: fakeCredential,
};

test("FPS diagnostics belong to the ready debug Play revision", async () => {
  const release = harness();
  await release.preview.load(snapshot, config);
  assert.equal(release.sent[0].message.payload.debugFrameRate, undefined);

  const debug = harness(true, true);
  await debug.preview.load(snapshot, config, true);
  assert.equal(debug.sent[0].message.payload.debugFrameRate, undefined);
  await debug.preview.load(snapshot, config);
  assert.equal(
    debug.sent[1].message.payload.debugFrameRate,
    true,
    "Debug Play requests FPS",
  );

  const values = [];
  debug.preview.onFrameRate = (value) => values.push(value);
  const event = {
    source: debug.preview.frame.contentWindow,
    origin: "http://127.0.0.1:18444",
    data: {
      protocol: "ada-studio-preview-v1",
      event: "frame-rate",
      revision: debug.preview.editorRevision,
      fps: 58,
    },
  };
  debug.dispatch({ ...event, origin: "https://untrusted.example" });
  debug.dispatch({ ...event, data: { ...event.data, revision: "stale" } });
  debug.dispatch({ ...event, data: { ...event.data, fps: -1 } });
  debug.dispatch(event);
  debug.dispatch({ ...event, data: { ...event.data, fps: null } });
  await debug.preview.load(snapshot, config, true);
  debug.dispatch(event);
  assert.deepEqual(values, [58, null, null]);
});

test("editor commits require the current iframe, allowed origin and rendered revision", async () => {
  const h = harness(),
    events = [];
  h.preview.onEditorEvent = (...args) => events.push(args);
  await h.preview.load(snapshot, config, true);
  const event = {
    source: h.preview.frame.contentWindow,
    origin: "http://127.0.0.1:18444",
    data: {
      protocol: "ada-studio-preview-v1",
      event: "editor",
      type: "select",
      value: { id: "player" },
      revision: h.preview.editorRevision,
    },
  };
  h.dispatch({ ...event, source: {} });
  h.dispatch({ ...event, origin: "http://evil.example" });
  h.dispatch({ ...event, data: { ...event.data, revision: "stale" } });
  assert.equal(events.length, 0);
  h.dispatch(event);
  assert.equal(events.length, 1);
  const update = h.preview.load(
    {
      ...snapshot,
      files: [...snapshot.files, { path: "Assets/test.txt", data: "" }],
    },
    config,
    true,
  );
  await update;
  h.dispatch(event);
  assert.equal(events.length, 1);
  h.preview.stop();
  h.dispatch(event);
  assert.equal(events.length, 1);
});

test("Editor, Play and changed snapshots retain one isolated engine frame", async () => {
  const h = harness();
  await h.preview.load(snapshot, config, true);
  const frame = h.preview.frame;
  await h.preview.load(snapshot, config, false);
  await h.preview.load(
    {
      ...snapshot,
      files: [...snapshot.files, { path: "Sources/Game.ada", data: "Lw==" }],
    },
    config,
    true,
  );
  assert.equal(h.frames.length, 1);
  assert.equal(h.preview.frame, frame);
  assert.equal(h.preview.hasFrame, true);
  assert.equal(h.preview.ready, true);
  assert.deepEqual(
    h.sent.map((s) => s.message.payload.editMode),
    [true, false, true],
  );
  for (const item of h.sent) {
    assert.equal("apiKey" in item.message.payload, false);
    assert.equal("messages" in item.message.payload, false);
  }
  h.preview.stop();
  assert.equal(frame.removed, true);
});
test("identical render requests are coalesced and unchanged scenes are retained", async () => {
  const h = harness();
  const first = h.preview.load(snapshot, config, true),
    second = h.preview.load(snapshot, config, true);
  assert.equal(first, second);
  await first;
  await h.preview.load(snapshot, config, true);
  assert.equal(h.sent.length, 1);
  h.preview.stop();
});
test("superseded in-flight requests cannot mark an old revision ready", async () => {
  const h = harness(false),
    first = h.preview.load(snapshot, config, true);
  first.catch(() => {});
  await new Promise(setImmediate);
  assert.equal(h.sent.length, 1);
  const last = h.preview.load(
    { ...snapshot, files: [{ path: "Sources/New.ada", data: "Lw==" }] },
    config,
    false,
  );
  h.reply(h.sent[0]);
  await assert.rejects(first, { name: "AbortError" });
  await new Promise(setImmediate);
  assert.equal(h.preview.ready, false);
  assert.equal(h.sent.length, 2);
  h.reply(h.sent[1]);
  await last;
  assert.equal(h.preview.ready, true);
  assert.equal(h.frames.length, 1);
  h.preview.stop();
});
test("foreign source and origin messages cannot acknowledge scene rendering", async () => {
  const h = harness(false),
    loaded = h.preview.load(snapshot, config, true);
  await new Promise(setImmediate);
  const request = h.sent[0];
  h.reply(request, { origin: "https://untrusted.example" });
  h.reply(request, { source: {} });
  assert.equal(h.preview.pending.size, 1);
  assert.equal(h.preview.ready, false);
  h.reply(request);
  await loaded;
  assert.equal(h.preview.pending.size, 0);
  h.preview.stop();
});
test("closing a project cancels rendering and rejects late responses", async () => {
  const h = harness(false),
    loaded = h.preview.load(snapshot, config, true);
  loaded.catch(() => {});
  await new Promise(setImmediate);
  h.preview.stop();
  await assert.rejects(loaded, { name: "AbortError" });
  h.reply(h.sent[0]);
  assert.equal(h.preview.ready, false);
  assert.equal(h.preview.frame, null);
});

test("startup failures require the isolated frame and reject pending and subsequent loads", async () => {
  const h = harness(false),
    loaded = h.preview.load(snapshot, config, true);
  loaded.catch(() => {});
  await new Promise(setImmediate);
  const event = {
    source: h.preview.frame.contentWindow,
    origin: "http://127.0.0.1:18444",
    data: {
      protocol: "ada-studio-preview-v1",
      event: "startup-error",
      message: "Missing Player module",
    },
  };
  h.dispatch({ ...event, source: {} });
  h.dispatch({ ...event, origin: "https://untrusted.example" });
  assert.equal(h.preview.pending.size, 1);
  h.dispatch(event);
  await assert.rejects(loaded, /Missing Player module/);
  assert.equal(h.preview.pending.size, 0);
  await assert.rejects(
    h.preview.load(snapshot, config, true),
    /Missing Player module/,
  );
  h.preview.stop();
  assert.equal(h.preview.startupError, null);
});

test("asynchronous runtime diagnostics require the current source, origin and accepted revision", async () => {
  const h = harness(),
    diagnostics = [];
  h.preview.onDiagnostics = (value) => diagnostics.push(value);
  await h.preview.load(snapshot, config, false);
  const event = {
    source: h.preview.frame.contentWindow,
    origin: "http://127.0.0.1:18444",
    data: {
      protocol: "ada-studio-preview-v1",
      event: "runtime-diagnostics",
      revision: h.preview.editorRevision,
      diagnostics: ["Invalid script field"],
    },
  };
  h.dispatch({ ...event, source: {} });
  h.dispatch({ ...event, origin: "http://untrusted.example" });
  h.dispatch({ ...event, data: { ...event.data, revision: "old" } });
  assert.equal(diagnostics.length, 0);
  h.dispatch(event);
  assert.deepEqual(diagnostics, [["Invalid script field"]]);
  h.preview.stop();
  h.dispatch(event);
  assert.equal(diagnostics.length, 1);
});

test("Only the active first load accepts bounded startup progress", async () => {
  const { preview, dispatch, sent, reply } = harness(false);
  const load = preview.load(snapshot, config, true);
  await new Promise((resolve) => setImmediate(resolve));
  const first = sent[0];
  const event = {
    origin: new URL(config.previewURL).origin,
    source: first.frame.contentWindow,
    data: {
      protocol: "ada-studio-preview-v1",
      event: "startup-progress",
      revision: first.message.payload.revision,
      phase: "resources",
      completed: 3,
      total: 14,
    },
  };
  const updates = [];
  preview.onStartup = (value) => updates.push(value);
  try {
    dispatch({ ...event, origin: "https://other.invalid" });
    dispatch({ ...event, source: {} });
    for (const invalid of [
      { revision: "old" },
      { phase: "unknown" },
      { total: 2 },
      { completed: -1 },
      { total: Infinity },
      { completed: "3" },
    ])
      dispatch({ ...event, data: { ...event.data, ...invalid } });
    assert.equal(updates.length, 0);
    dispatch(event);
    assert.deepEqual(updates, [
      { phase: "resources", completed: 3, total: 14 },
    ]);
    dispatch({
      ...event,
      data: {
        ...event.data,
        phase: "frame",
        completed: undefined,
        total: undefined,
      },
    });
    assert.equal(preview.startup.phase, "frame");
    reply(first);
    await load;
    assert.equal(preview.startup, null);
    dispatch(event);
    assert.equal(preview.startup, null);
    const warm = preview.load(snapshot, config);
    await new Promise((resolve) => setImmediate(resolve));
    dispatch({
      ...event,
      data: { ...event.data, revision: sent[1].message.payload.revision },
    });
    assert.equal(preview.startup, null);
    reply(sent[1]);
    await warm;
  } finally {
    preview.stop();
    await load.catch(() => {});
  }
});

test("Stopping a load clears its startup phase and rejects late progress", async () => {
  const { preview, dispatch, sent } = harness(false);
  const load = preview.load(snapshot, config);
  await new Promise((resolve) => setImmediate(resolve));
  preview.stop();
  await assert.rejects(load, { name: "AbortError" });
  dispatch({
    origin: new URL(config.previewURL).origin,
    source: sent[0].frame.contentWindow,
    data: {
      protocol: "ada-studio-preview-v1",
      event: "startup-progress",
      revision: sent[0].message.payload.revision,
      phase: "graphics",
    },
  });
  assert.equal(preview.startup, null);
});
