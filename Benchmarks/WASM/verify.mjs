// Visual checks and input probes run outside the timed benchmark.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const { chromium } = createRequire(import.meta.url)(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const [directory, baseline, candidate] = process.argv.slice(2);
if (!candidate) throw new Error("Usage: node verify.mjs <results-directory> <baseline-url> <candidate-url>");
await mkdir(directory, { recursive: true });
const browser = await chromium.launch({ executablePath: process.env.SAGA_CHROMIUM, args: ["--mute-audio"] });
const errors = [];
const evidence = [];
async function open(url, query) {
    const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 1 });
    page.on("pageerror", e => errors.push(e.message));
    page.on("console", m => {
        if (m.type() === "error" || /uncaptured|validation error|device lost|\[SAGA\] device operation failed/i.test(m.text())) errors.push(m.text());
    });
    await page.goto(new URL("?" + query, url).href, { timeout: 90000 });
    await page.waitForFunction(() => __adaDemo.frames >= 40, null, { timeout: 90000 });
    return page;
}

async function compareAt(scene, stress, count) {
    let reference;
    for (const [label, url] of Object.entries({ baseline, candidate })) {
        const page = await open(url, "scene=" + scene + "&stress=" + stress + "&auto=1&time=2.5");
        const frame = await page.evaluate(async () => {
            const { captureStable } = await import("./saga-golden.mjs");
            const host = __adaSAGAHost;
            const golden = await captureStable(host, { width: 320, height: 180 });
            async function fullHash() {
                const image = await host.captureNextFrame();
                const digest = await crypto.subtle.digest("SHA-256", image.pixels);
                return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
            }
            const steps = [await fullHash()];
            for (const time of [3.25, 4.5, 2.5]) {
                const target = __adaDemo.frames + 5;
                __adaDemo.clock = () => time;
                for (let i = 0; i < 60 && (__adaDemo.frames < target || __adaDemo.time !== time); i++) {
                    await new Promise(requestAnimationFrame);
                }
                if (__adaDemo.frames < target || __adaDemo.time !== time) throw new Error("Checkpoint stalled");
                steps.push(await fullHash());
            }
            return {
                pixels: new Uint8Array(golden.pixels.buffer).toBase64(), width: golden.width, height: golden.height,
                hash: steps[0], steps,
                time: __adaDemo.time, count: __adaDemo.count, surface: host.metrics().surfaceSize,
            };
        });
        assert.deepEqual(frame.surface, [1920, 1080]);
        assert.equal(frame.count, count);
        assert.equal(frame.time, 2.5);
        assert.equal(new Set(frame.steps.slice(0, 3)).size, 3, "The image did not advance");
        assert.equal(frame.steps.at(-1), frame.hash, "The initial state was not restored");
        assert.ok(Buffer.from(frame.pixels, "base64").filter((v, i) => i % 4 !== 3 && v >= 135).length > 100, "Blank frame");
        if (reference) {
            const difference = await page.evaluate(async ([a, b]) => {
                const { compareFrames } = await import("./saga-golden.mjs");
                a.pixels = Uint8Array.fromBase64(a.pixels);
                b.pixels = Uint8Array.fromBase64(b.pixels);
                return compareFrames(a, b);
            }, [frame, reference]);
            console.log(scene, count, difference, "identical", frame.hash === reference.hash);
            evidence.push({ scene, count, difference, before: reference.steps, after: frame.steps });
            assert.ok(difference.ok);
            assert.deepEqual(frame.steps, reference.steps, "Unexpected frame sequence");
        }
        reference = frame;
        await page.screenshot({ path: join(directory, [label, scene, count].join("-") + ".png") });
        await page.close();
    }
}

async function interact(scene, count, stressCount) {
    const latency = [];
    for (const url of [baseline, candidate]) {
        const page = await open(url, "scene=" + scene + "&time=2.5");
        const result = await page.evaluate(async () => {
            const { captureStable, compareFrames, captureGolden } = await import("./saga-golden.mjs");
            const canvas = document.querySelector("#ada-canvas-root canvas");
            const host = __adaSAGAHost;
            const options = { width: 320, height: 180 };
            const sample = () => captureStable(host, options);
            let previous = await sample();
            const intervals = [];
            for (let i = 0; i < 7; i++) {
                const start = host.metrics().presentedFrames;
                canvas.dispatchEvent(new PointerEvent("pointermove", {
                    clientX: i % 2 ? 540 : 1200, clientY: 400, bubbles: true,
                }));
                let delta;
                for (let j = 0; j < 8; j++) {
                    const next = await captureGolden(host, options);
                    if (compareFrames(previous, next).badFraction > 0.01) {
                        delta = host.metrics().presentedFrames - start;
                        break;
                    }
                }
                if (!delta) throw new Error("No response to pointer");
                intervals.push(delta);
                previous = await sample();
            }
            canvas.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));
            for (let j = 0; j < 6; j++) await new Promise(requestAnimationFrame);
            const wave = await sample();
            return { intervals, change: compareFrames(previous, wave).badFraction };
        });
        assert.ok(result.change > 0, "Click did not change the image");
        latency.push(result.intervals.sort((a, b) => a - b)[3]);
        await page.keyboard.press("s");
        await page.waitForFunction(n => __adaDemo.count === n, stressCount);
        await page.locator("#load").click();
        await page.waitForFunction(n => __adaDemo.count === n, count);
        await page.keyboard.press("r");
        assert.deepEqual(await page.evaluate(() => [__adaDemo.x, __adaDemo.y, __adaDemo.pulse]), [0, 0, -10]);
        await page.keyboard.press("h");
        assert.ok(await page.locator("#showcase").isHidden());
        await page.keyboard.press("h");
        assert.ok(await page.locator("#showcase").isVisible());
        await page.close();
    }
    console.log(scene, "pointer to readback, median completed frames", latency);
    evidence.push({ scene, latency });
    assert.ok(latency[1] <= latency[0], "Input took an extra median frame");
}

async function lifecycle(cap) {
    const page = await open(candidate, "scene=fireflies&cap=" + cap);
    const rate = await page.evaluate(async () => {
        const start = performance.now(), before = __adaDemo.frames;
        await new Promise(resolve => setTimeout(resolve, 3000));
        return (__adaDemo.frames - before) * 1000 / (performance.now() - start);
    });
    console.log("Requested", cap, "observed", rate);
    evidence.push({ cap, rate });
    assert.ok(rate > cap * 0.85 && rate < cap * 1.05);
    await page.evaluate(() => __adaDemo.start());
    await page.setViewportSize({ width: 850, height: 540 });
    await page.waitForFunction(() => __adaSAGAHost.metrics().surfaceSize?.[0] === 850 && __adaDemo.result?.valid === false);
    await page.evaluate(() => __adaDemo.start());
    // Playwright forces focus in headless Chrome. Exercise the visibility handler
    // explicitly, then test actual suspension with a detached Mado surface below.
    const hidden = await page.evaluate(async () => {
        Object.defineProperty(document, "hidden", { configurable: true, value: true });
        document.dispatchEvent(new Event("visibilitychange"));
        const paused = __adaDemo.clock();
        await new Promise(resolve => setTimeout(resolve, 200));
        const elapsed = __adaDemo.clock() - paused;
        delete document.hidden;
        document.dispatchEvent(new Event("visibilitychange"));
        return [__adaDemo.result?.error, elapsed];
    });
    assert.deepEqual(hidden, ["Hidden tab", 0]);
    const before = await page.evaluate(() => {
        __adaDemo.start();
        globalThis.detachedMount = document.querySelector("#ada-canvas-root");
        detachedMount.remove();
        return __adaDemo.frames;
    });
    await page.waitForFunction(() => !__adaSAGAHost.metrics().surfaceSize && __adaDemo.result?.valid === false);
    const idle = await page.evaluate(async () => {
        const first = __adaSAGAHost.metrics().presentedFrames;
        const paused = __adaDemo.clock();
        await new Promise(resolve => setTimeout(resolve, 200));
        const last = __adaSAGAHost.metrics().presentedFrames;
        document.body.append(detachedMount);
        return [last - first, __adaDemo.clock() - paused];
    });
    assert.deepEqual(idle, [0, 0]);
    await page.waitForFunction(n => __adaDemo.frames > n + 4, before);
    evidence.push({ cap, hidden, idle, resumed: true });
    await page.close();
}

try {
    for (const [scene, standard, stress] of [["fireflies", 10000, 50000], ["foundry", 1024, 4096]]) {
        await compareAt(scene, 0, standard);
        await compareAt(scene, 1, stress);
        await interact(scene, standard, stress);
    }
    await lifecycle(30);
    await lifecycle(60);
    assert.deepEqual(errors, []);
} finally {
    await writeFile(join(directory, "checks.json"), JSON.stringify({ evidence, errors }, null, 2) + "\n");
    await browser.close();
}
