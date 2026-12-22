import test from "node:test";
import assert from "node:assert/strict";
import {
  compileEngine,
  fetchResources,
} from "../../../Plugins/AdaWebExportPlugin/Runtime/startup.mjs";

const wasm = Uint8Array.of(0, 97, 115, 109, 1, 0, 0, 0);
test("Engine streams known bytes, suppresses encoded and unknown totals and handles a buffered fallback", async () => {
  for (const [headers, measured] of [
    [{ "content-type": "application/wasm", "content-length": "8" }, true],
    [
      {
        "content-type": "application/wasm",
        "content-length": "3",
        "content-encoding": "gzip",
      },
      false,
    ],
    [{ "content-type": "application/wasm" }, false],
    [{ "content-type": "application/octet-stream" }, false],
  ]) {
    const seen = [];
    const module = await compileEngine(
      new Response(wasm, { headers }),
      (...pair) => seen.push(pair),
    );
    assert.ok(module instanceof WebAssembly.Module);
    assert.deepEqual(seen, measured ? [[8, 8]] : []);
  }
  await assert.rejects(
    compileEngine(new Response(null, { status: 404 })),
    /404/,
  );
  await assert.rejects(
    compileEngine(new Response("broken")),
    WebAssembly.CompileError,
  );
});

test("Resource reads overlap within a fixed bound and preserve manifest order", async () => {
  const entries = Array.from({ length: 17 }, (_, i) => ({ url: String(i) }));
  let active = 0,
    peak = 0;
  const counts = [];
  const files = await fetchResources(
    entries,
    async (url) => {
      peak = Math.max(peak, ++active);
      await new Promise((resolve) => setTimeout(resolve, url === "0" ? 25 : 1));
      active--;
      return new Response(Uint8Array.of(Number(url)));
    },
    (n) => counts.push(n),
  );
  assert.equal(peak, 5);
  assert.deepEqual(
    files.map((bytes) => bytes[0]),
    entries.map((_, i) => i),
  );
  assert.deepEqual(
    counts,
    entries.map((_, i) => i + 1),
  );
  assert.deepEqual(await fetchResources([], fetch), []);
});

test("A missing file aborts sibling reads and rejects the whole resource set", async () => {
  let signal;
  await assert.rejects(
    fetchResources(
      [{ url: "broken" }, { url: "other" }],
      async (url, options) => {
        if (url === "broken") return new Response(null, { status: 404 });
        signal = options.signal;
        return new Promise((_, reject) =>
          signal.addEventListener("abort", () => reject(signal.reason)),
        );
      },
    ),
    /broken.*404/,
  );
  assert.equal(signal.aborted, true);
});
