import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";

const { chromium } = createRequire(import.meta.url)(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const origin = process.env.WASM_SHOWCASE ?? "http://127.0.0.1:8787/";

test("WebGPU preserves both sprite draws with a compact per-instance upload", async t => {
    const browser = await chromium.launch({ executablePath: process.env.SAGA_CHROMIUM });
    t.after(() => browser.close());
    const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    await page.goto(origin + "?scene=fireflies");
    await page.waitForFunction(() => __adaDemo.frames >= 30, null, { timeout: 90000 });
    const samples = await page.evaluate(async () => {
        const draws = [];
        const uploads = [];
        const draw = GPURenderPassEncoder.prototype.drawIndexed;
        const create = GPUDevice.prototype.createBuffer;
        GPURenderPassEncoder.prototype.drawIndexed = function (indices, count, ...rest) {
            if (indices === 6 && count > 1) draws.push(count);
            return draw.call(this, indices, count, ...rest);
        };
        GPUDevice.prototype.createBuffer = function (descriptor) {
            if (descriptor.mappedAtCreation && descriptor.usage === GPUBufferUsage.COPY_SRC) uploads.push(descriptor.size);
            return create.call(this, descriptor);
        };
        const target = __adaDemo.frames + 20;
        while (__adaDemo.frames < target) await new Promise(requestAnimationFrame);
        return { draws, largest: Math.max(...uploads) };
    });
    assert.deepEqual(errors, []);
    assert.ok(samples.draws.length >= 36 && samples.draws.every(count => count === 5000));
    assert.ok(samples.largest > 0 && samples.largest <= 32 * 10000,
        "Expected at most 32 bytes per sprite, largest staging upload was " + samples.largest);
});

test("a detached surface freezes the clock until it is visible and connected", async t => {
    const browser = await chromium.launch({ executablePath: process.env.SAGA_CHROMIUM });
    t.after(() => browser.close());
    const page = await browser.newPage();
    await page.goto(origin + "?scene=fireflies");
    await page.waitForFunction(() => __adaDemo.frames >= 15, null, { timeout: 90000 });
    const pause = await page.evaluate(async () => {
        const mount = document.querySelector("#ada-canvas-root");
        mount.remove();
        await new Promise(resolve => setTimeout(resolve, 200));
        const first = __adaDemo.clock();
        Object.defineProperty(document, "hidden", { configurable: true, value: true });
        document.dispatchEvent(new Event("visibilitychange"));
        document.body.append(mount);
        await new Promise(resolve => setTimeout(resolve, 150));
        const hidden = __adaDemo.clock();
        delete document.hidden;
        document.dispatchEvent(new Event("visibilitychange"));
        await new Promise(resolve => setTimeout(resolve, 150));
        const running = __adaDemo.clock();
        mount.remove();
        await new Promise(resolve => setTimeout(resolve, 150));
        const start = __adaDemo.clock();
        await new Promise(resolve => setTimeout(resolve, 150));
        const end = __adaDemo.clock();
        document.body.append(mount);
        return { first, hidden, running, start, end };
    });
    assert.equal(pause.end, pause.start, "detached canvas must pause simulation");
    assert.equal(pause.first, pause.hidden);
    assert.ok(pause.running > pause.hidden);
});
