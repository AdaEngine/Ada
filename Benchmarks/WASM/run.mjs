import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { cpus, platform, release } from "node:os";
import { join } from "node:path";

const { chromium } = createRequire(import.meta.url)(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const [directory, before, after] = process.argv.slice(2);
if (!directory || !before) throw new Error("Usage: node run.mjs <results-directory> <url> [candidate-url]");
const urls = after ? { baseline: before, candidate: after } : { current: before };
for (const url of Object.values(urls)) {
    const { protocol, hostname, search, hash } = new URL(url);
    assert.ok(protocol === "http:" && ["localhost", "127.0.0.1", "[::1]"].includes(hostname) && !search && !hash,
        "Serve the export on loopback and supply its URL without parameters");
}
const loads = { fireflies: [10000, 50000], foundry: [1024, 4096] };
const workloads = Object.keys(loads).flatMap(scene => [0, 1].map(stress => ({
    scene, stress, name: scene + (stress ? "-stress" : "-standard"),
})));
const selected = workloads.filter(w => !process.env.WASM_WORKLOAD || process.env.WASM_WORKLOAD === w.name);
assert.ok(selected.length, "Unknown WASM_WORKLOAD");
await mkdir(directory, { recursive: true });
const browser = await chromium.launch({
    executablePath: process.env.SAGA_CHROMIUM, headless: true, args: ["--mute-audio"],
});
const machine = {
    cpu: cpus()[0]?.model, platform: platform(), release: release(), browser: browser.version(),
    driver: process.env.WASM_DRIVER, revisions: process.env.WASM_REVISIONS,
};
const save = (name, data) => writeFile(join(directory, name + ".json"), JSON.stringify(data, null, 2) + "\n");
async function measure(build, { scene, stress, name }, pair) {
    const id = [name, pair, build].join("-");
    const url = new URL(urls[build]);
    url.search = new URLSearchParams({ scene, stress, auto: 1 });
    const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 1 });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    page.on("console", m => {
        if (m.type() === "error" || /uncaptured|validation error|device lost|\[SAGA\] device operation failed/i.test(m.text())) errors.push(m.text());
    });
    let result;
    try {
        await page.goto(url.href, { timeout: 90000 });
        await page.waitForFunction(() => __adaDemo.frames >= 30 || __adaDemo.error, null, { timeout: 90000 });
        await page.evaluate(() => __adaDemo.start());
        await page.waitForFunction(() => __adaDemo.result, null, { polling: 250, timeout: 55000 });
        result = await page.evaluate(() => __adaDemo.result);
        assert.ok(result.valid, result.error);
        assert.equal(result.count, loads[scene][stress]);
        assert.equal(result.surface, "1920×1080");
        assert.equal(result.pixelRatio, 1);
        assert.equal(result.adapter.fallback, false);
        assert.ok(result.updates > 0 && result.callbacks > 0 && result.elapsedMS >= 30000);
        assert.ok(result.submissions >= result.frames && Math.abs(result.simulationSeconds * 1000 - result.elapsedMS) < 500,
            "Simulation time or GPU submissions diverged from presentation");
        assert.deepEqual(errors, []);
        await save(id, { id, url: url.href, machine, ...result });
        const { fps, p95MS, rafHz } = result;
        console.log(id, fps.toFixed(2), "FPS, p95", p95MS.toFixed(2), "ms, rAF", rafHz.toFixed(1), "Hz");
        return result;
    } catch (error) {
        await save(id, { id, url: url.href, machine, valid: false, error: error.message, errors });
        throw error;
    } finally {
        await page.close();
    }
}

function aggregate(runs) {
    const metrics = ["fps", "medianMS", "p95MS", "p99MS", "over50MS", "rafHz"];
    return Object.fromEntries(metrics.map(key => {
        const values = runs.map(run => run[key]).sort((a, b) => a - b);
        return [key, { median: values[Math.floor(values.length / 2)], range: values.at(-1) - values[0] }];
    }));
}
const summary = {};
try {
    for (const workload of selected) {
        const builds = Object.keys(urls);
        const runs = Object.fromEntries(builds.map(build => [build, []]));
        for (let pair = 1; pair <= (after ? 3 : 1); pair++) {
            for (const build of pair % 2 ? builds : [...builds].reverse()) {
                runs[build].push(await measure(build, workload, pair));
            }
        }
        summary[workload.name] = Object.fromEntries(builds.map(build => [build, aggregate(runs[build])]));
        await save("summary", summary);
    }
} finally {
    await browser.close();
}
