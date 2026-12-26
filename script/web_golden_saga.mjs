// Golden-frame check for the SAGA browser renderer.
//
//   node script/web_golden_saga.mjs <web-player-bundle> [--record] [--mado-lifecycle]
//   node script/web_golden_saga.mjs <studio-web-bundle> --studio-export [--actual=<png>]
//   node script/web_golden_saga.mjs <mesh2d-bundle> --mesh2d [--actual=<png>]
//   node script/web_golden_saga.mjs <physics3d-bundle> --physics3d [--actual=<png>]
//   node script/web_golden_saga.mjs <components-bundle> --components [--actual=<png>]
//
// <web-player-bundle> is an `AdaWebPlayer` export packed with Tests/WebGolden/SAGASmoke (see the README next to it).
// The bundle must contain `saga-golden.mjs` and `saga-webgpu.mjs` (shipped by the export plugin).
// With --record the settled frame replaces the golden PNG; otherwise it is compared with it and the exit code is
// 1 on mismatch.
//
// Needs `playwright-core` (or SAGA_PLAYWRIGHT=<path>) and a Chromium with WebGPU (SAGA_CHROMIUM=<executable>).
import assert from "node:assert/strict";
import { createReadStream } from "node:fs";
import { mkdir, readdir, readFile, stat, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { dirname, extname, join, normalize, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const record = args.includes("--record");
const studioExport = args.includes("--studio-export");
const madoLifecycle = args.includes("--mado-lifecycle");
const mesh2D = args.includes("--mesh2d");
const physics3D = args.includes("--physics3d");
const components = args.includes("--components");
if (record && (studioExport || mesh2D || physics3D || components)) throw new Error("The Studio export, 2D mesh, 3D physics and components smokes have no golden to record");
if ([studioExport, mesh2D, physics3D, components].filter(Boolean).length > 1) throw new Error("Pass one of --studio-export, --mesh2d, --physics3d or --components");
const bundle = args.find(arg => !arg.startsWith("--"));
if (!bundle) throw new Error("Pass the exported web player bundle directory");
const actualPath = args.find(arg => arg.startsWith("--actual="))?.slice("--actual=".length);

const legacyShader = /\.(?:glsl|vert|frag|comp|geom|tesc|tese)$/i;
const resourceManifest = JSON.parse(await readFile(join(bundle, "ada-resource-manifest.json"), "utf8"));
const resourceURLs = new Set(resourceManifest.map(entry => decodeURIComponent(entry.url)));
for (const { url } of resourceManifest) {
    const path = decodeURIComponent(url);
    assert.ok(!legacyShader.test(path), `Legacy shader resource in web manifest: ${url}`);
    // A view can add indirect lighting and then a reflection response target.
    // Check both stages even if the current scene has no live particles.
    if (path.endsWith("/AdaEngine_AdaCorePipelines.resources/Shaders/particles_3d.wesl")) {
        for (const suffix of ["", ".PARTICLE_INDIRECT", ".PARTICLE_INDIRECT.PARTICLE_REFLECTION_RESPONSE"]) {
            for (const stage of ["vert", "frag"]) {
                const required = `${path}${suffix}.${stage}.wgsl`;
                assert.ok(resourceURLs.has(required), `Missing web particle shader: ${required}`);
            }
        }
    }
}
for (const entry of await readdir(bundle, { recursive: true, withFileTypes: true })) {
    assert.ok(entry.isDirectory() || !legacyShader.test(entry.name), `Legacy shader in web bundle: ${entry.name}`);
}

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const goldenPath = join(root, "Tests/AdaEngineTests/GoldenFrames/saga-browser/smoke-160x96.png");
const types = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".wasm": "application/wasm",
    ".json": "application/json", ".png": "image/png", ".wgsl": "text/plain", ".glb": "model/gltf-binary" };

const server = createServer(async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    let path = normalize(join(resolve(bundle), decodeURIComponent(url.pathname)));
    if (url.pathname === "/golden/smoke-160x96.png" && !record) path = goldenPath;
    if (!path.startsWith(resolve(bundle)) && path !== goldenPath) { response.writeHead(403).end(); return; }
    try {
        if (!(await stat(path)).isFile()) throw new Error("not a file");
        response.writeHead(200, { "content-type": types[extname(path)] ?? "application/octet-stream", "cache-control": "no-store" });
        createReadStream(path).pipe(response);
    } catch {
        response.writeHead(404).end();
    }
});
await new Promise(done => server.listen(0, "127.0.0.1", done));
const origin = `http://127.0.0.1:${server.address().port}`;

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const browser = await chromium.launch({
    executablePath: process.env.SAGA_CHROMIUM,
    args: ["--enable-unsafe-webgpu", "--enable-features=Vulkan", ...(process.platform === "darwin" ? ["--use-angle=metal"] : [])],
});
let failed = false;
try {
    // Preserve the projection of the original smoke reference before downsampling.
    const viewport = studioExport ? { width: 1024, height: 700 } : { width: 1369, height: 829 };
    const page = await browser.newPage({ viewport, deviceScaleFactor: 1 });
    const pageErrors = [];
    page.on("console", message => { if (message.type() === "error") console.error("[page]", message.text()); });
    // The browser's own 404 console line omits the URL; report it so a missing asset can be traced.
    page.on("response", response => { if (response.status() >= 400) console.error("[http]", response.status(), response.url()); });
    page.on("pageerror", error => {
        pageErrors.push(error.message);
        console.error("[page]", error.stack);
    });
    if (madoLifecycle) {
        await page.addInitScript(() => {
            const requestFrame = globalThis.requestAnimationFrame.bind(globalThis);
            globalThis.madoAnimationFrames = 0;
            globalThis.requestAnimationFrame = callback => {
                if (!new Error().stack?.includes("/mado-runtime.js:")) return requestFrame(callback);
                return requestFrame(timestamp => {
                    globalThis.madoAnimationFrames += 1;
                    callback(timestamp);
                });
            };
        });
    }
    await page.goto(`${origin}/index.html?solo=1`);
    const startup = await page.waitForFunction(() => {
        const loader = document.querySelector("#ada-loader[data-state='error']");
        if (loader) return { error: loader.innerText };
        return globalThis.__adaSAGAHost?.metrics?.().presentedFrames > 0;
    }, null, { timeout: 120_000 }).catch(async error => {
        const state = await page.evaluate(() => ({
            loader: document.querySelector("#ada-loader")?.innerText,
            metrics: globalThis.__adaSAGAHost?.metrics?.(),
        }));
        throw new Error(`No SAGA frame was presented: ${JSON.stringify(state)}`, { cause: error });
    });
    const startupResult = await startup.jsonValue();
    if (startupResult.error) throw new Error(startupResult.error);
    if (madoLifecycle) await checkMadoLifecycle(page);
    if (studioExport) {
        const initial = await captureStudioSprite(page);
        await page.setViewportSize({ width: 760, height: 540 });
        await page.waitForFunction(previous => {
            const metrics = globalThis.__adaSAGAHost?.metrics?.();
            return metrics?.surfaceSize
                && (metrics.surfaceSize[0] !== previous.width || metrics.surfaceSize[1] !== previous.height)
                && metrics.presentedFrames > previous.frames;
        }, initial, { timeout: 30_000 });
        const resized = await captureStudioSprite(page);
        assert.deepEqual(pageErrors, []);
        if (actualPath) await page.screenshot({ path: actualPath });
        console.log(JSON.stringify({ initial, resized }));
    } else if (mesh2D) {
        const result = await captureMesh2D(page);
        assert.deepEqual(pageErrors, []);
        if (actualPath) await page.screenshot({ path: actualPath });
        console.log(JSON.stringify(result));
    } else if (components) {
        let result;
        try {
            result = await captureComponents(page);
        } finally {
            // Keep the frame when the check fails: the picture is the quickest way to see why.
            if (actualPath) await page.screenshot({ path: actualPath });
        }
        assert.deepEqual(pageErrors, []);
        console.log(JSON.stringify(result));
    } else if (physics3D) {
        const result = await capturePhysics3D(page);
        assert.deepEqual(pageErrors, []);
        if (actualPath) await page.screenshot({ path: actualPath });
        console.log(JSON.stringify(result));
    } else if (record) {
        const base64 = await page.evaluate(async () => {
            const golden = await import("./saga-golden.mjs");
            const frame = await golden.captureStable(globalThis.__adaSAGAHost);
            const bytes = new Uint8Array(await (await golden.frameToPng(frame)).arrayBuffer());
            let text = "";
            for (const byte of bytes) text += String.fromCharCode(byte);
            return btoa(text);
        });
        await mkdir(dirname(goldenPath), { recursive: true });
        await writeFile(goldenPath, Buffer.from(base64, "base64"));
        console.log(`Recorded ${goldenPath}`);
    } else {
        const { actualPNG, ...result } = await page.evaluate(async (saveActual) => {
            const golden = await import("./saga-golden.mjs");
            const { actual, ...rest } = await golden.checkGolden(globalThis.__adaSAGAHost, "./golden/smoke-160x96.png");
            if (!saveActual) return rest;
            const blob = await golden.frameToPng(actual);
            return { ...rest, actualPNG: Array.from(new Uint8Array(await blob.arrayBuffer())) };
        }, Boolean(actualPath));
        if (actualPath) await writeFile(actualPath, Buffer.from(actualPNG));
        console.log(JSON.stringify(result));
        failed = !result.ok;
    }
} finally {
    await browser.close();
    server.close();
}
process.exit(failed ? 1 : 0);

async function checkMadoLifecycle(page) {
    const mount = page.locator("#ada-canvas-root");
    await mount.locator("canvas[data-mado-window]").waitFor({ state: "visible" });
    const presented = await mount.evaluate(element => {
        globalThis.detachedMadoMount = element;
        const frames = globalThis.__adaSAGAHost.metrics().presentedFrames;
        element.remove();
        return frames;
    });
    await page.waitForFunction(() => globalThis.__adaSAGAHost.metrics().surfaceSize === null);
    const idleFrames = await page.evaluate(async () => {
        // Drain callbacks that were requested before the surface suspended.
        for (let frame = 0; frame < 2; frame++) {
            await new Promise(resolve => requestAnimationFrame(resolve));
        }
        const start = globalThis.madoAnimationFrames;
        await new Promise(resolve => setTimeout(resolve, 200));
        return globalThis.madoAnimationFrames - start;
    });
    assert.equal(idleFrames, 0, "Mado kept scheduling frames with its canvas suspended");

    await page.evaluate(() => {
        document.body.append(globalThis.detachedMadoMount);
        delete globalThis.detachedMadoMount;
    });
    await page.waitForFunction(previous => {
        const metrics = globalThis.__adaSAGAHost.metrics();
        return metrics.surfaceSize && metrics.presentedFrames > previous;
    }, presented);
    console.log("The Mado canvas stopped scheduling frames while unmounted and presented again after remount.");
}

async function captureStudioSprite(page) {
    const result = await page.evaluate(async () => {
        const host = globalThis.__adaSAGAHost;
        const { captureStable } = await import("./saga-golden.mjs");
        const frame = await captureStable(host, { width: 320, height: 200 });
        let spritePixels = 0;
        for (let index = 0; index < frame.pixels.length; index += 4) {
            const red = frame.pixels[index];
            const green = frame.pixels[index + 1];
            const blue = frame.pixels[index + 2];
            if (red > 155 && red > green + 40 && red > blue + 40) spritePixels++;
        }
        const { surfaceSize, presentedFrames } = host.metrics();
        return { width: surfaceSize?.[0], height: surfaceSize?.[1], frames: presentedFrames, spritePixels };
    });
    assert.ok(result.width > 0 && result.height > 0, "SAGA did not report a drawable surface");
    assert.ok(result.spritePixels > 25, "No orange Shader Graph sprite in the presented frame");
    return result;
}

// The 2D mesh smoke asserts colors instead of comparing a reference image: a saturated red quad must cover part of
// the left half only, a saturated green circle part of the right half only, and nothing else may be drawn.
async function captureMesh2D(page) {
    const result = await page.evaluate(async () => {
        const host = globalThis.__adaSAGAHost;
        const { captureStable } = await import("./saga-golden.mjs");
        const frame = await captureStable(host, { width: 320, height: 200 });
        const counts = { redLeft: 0, redRight: 0, greenLeft: 0, greenRight: 0, other: 0 };
        for (let index = 0; index < frame.pixels.length; index += 4) {
            const red = frame.pixels[index], green = frame.pixels[index + 1], blue = frame.pixels[index + 2];
            const left = (index / 4) % frame.width < frame.width / 2;
            if (red > 200 && green < 60 && blue < 60) counts[left ? "redLeft" : "redRight"]++;
            else if (green > 200 && red < 60 && blue < 60) counts[left ? "greenLeft" : "greenRight"]++;
            else if (red > 40 || green > 40 || blue > 40) counts.other++;
        }
        return { width: frame.width, height: frame.height, ...counts };
    });
    const covered = result.width * result.height;
    assert.ok(result.redLeft > covered * 0.02, `Red quad missing on the left: ${JSON.stringify(result)}`);
    assert.ok(result.greenRight > covered * 0.02, `Green circle missing on the right: ${JSON.stringify(result)}`);
    assert.equal(result.redRight + result.greenLeft, 0, `Mesh drawn on the wrong side: ${JSON.stringify(result)}`);
    // Anti-aliased edges are allowed, but not a stray fill.
    assert.ok(result.other < covered * 0.02, `Unexpected pixels: ${JSON.stringify(result)}`);
    return result;
}

// The 3D physics smoke asserts geometry instead of comparing a reference image. A red cube starts 5 m above a green floor.
// After it has had time to fall and settle, the lowest red pixel must lie inside the floor's top face (below the floor's
// far edge on screen). A cube that never moved would sit above the floor, one that fell through would be missing.
async function capturePhysics3D(page) {
    await page.waitForFunction(() => globalThis.__adaSAGAHost?.metrics?.().presentedFrames >= 300, null, { timeout: 120_000 });
    const result = await page.evaluate(async () => {
        const host = globalThis.__adaSAGAHost;
        const { captureStable } = await import("./saga-golden.mjs");
        const frame = await captureStable(host, { width: 320, height: 200 });
        const bounds = { red: { top: Infinity, bottom: -1, count: 0 }, green: { top: Infinity, bottom: -1, count: 0 } };
        for (let index = 0; index < frame.pixels.length; index += 4) {
            const red = frame.pixels[index], green = frame.pixels[index + 1], blue = frame.pixels[index + 2];
            const row = Math.floor(index / 4 / frame.width);
            const kind = red > 120 && green < 60 && blue < 60 ? "red" : green > 120 && red < 60 && blue < 60 ? "green" : null;
            if (!kind) continue;
            bounds[kind].top = Math.min(bounds[kind].top, row);
            bounds[kind].bottom = Math.max(bounds[kind].bottom, row);
            bounds[kind].count++;
        }
        return { width: frame.width, height: frame.height, ...bounds };
    });
    const covered = result.width * result.height;
    assert.ok(result.green.count > covered * 0.02, `Floor missing: ${JSON.stringify(result)}`);
    assert.ok(result.red.count > covered * 0.002, `Cube missing (fell through the floor?): ${JSON.stringify(result)}`);
    assert.ok(result.red.bottom > result.green.top, `Cube is still above the floor: ${JSON.stringify(result)}`);
    assert.ok(result.red.bottom <= result.green.bottom, `Cube is below the floor: ${JSON.stringify(result)}`);
    return result;
}

// The components smoke loads one scene with every asset-free supported component. Reaching a presented frame means every
// decoder accepted its payload; the frame itself must show the red spot light cone on the white wall and stay dark
// outside it.
async function captureComponents(page) {
    const result = await page.evaluate(async () => {
        const host = globalThis.__adaSAGAHost;
        const { captureStable } = await import("./saga-golden.mjs");
        const frame = await captureStable(host, { width: 320, height: 200 });
        const redAt = (x, y) => {
            const index = (y * frame.width + x) * 4;
            return frame.pixels[index] > frame.pixels[index + 1] + 40 && frame.pixels[index] > frame.pixels[index + 2] + 40;
        };
        let red = 0, corners = 0;
        for (let y = 0; y < frame.height; y++) {
            for (let x = 0; x < frame.width; x++) {
                if (!redAt(x, y)) continue;
                red++;
                if (y > frame.height * 0.75 && (x < frame.width * 0.15 || x > frame.width * 0.85)) corners++;
            }
        }
        return { width: frame.width, height: frame.height, red, corners };
    });
    assert.ok(result.red > result.width * result.height * 0.03, `Spot light cone missing: ${JSON.stringify(result)}`);
    assert.equal(result.corners, 0, `Light outside the cone: ${JSON.stringify(result)}`);
    return result;
}
