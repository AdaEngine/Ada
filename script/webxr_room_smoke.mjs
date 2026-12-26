// Run against a served export. Synthetic tracking drives the actual Swift/WASM game,
// SAGA and a two-layer WebGPU texture. Does not measure headset performance.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { writeFile, mkdir } from "node:fs/promises";
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.SAGA_PLAYWRIGHT ?? "playwright-core");
const url = process.argv[2] ?? "http://127.0.0.1:8475/";
const output = process.argv[3] ?? ".build-tools/webxr-captures";
await mkdir(output, { recursive: true });

function installSession() {
    const pose = (x, y, z) => ({
        position: { x, y, z },
        matrix: new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]),
    });
    class Session extends EventTarget {
        visibilityState = "visible";
        inputSources = [
            {
                handedness: "left",
                targetRayMode: "tracked-pointer",
                gripSpace: {},
                targetRaySpace: {},
                gamepad: { mapping: "xr-standard", buttons: [{ value: 0 }, { value: 0 }] },
            },
        ];
        async requestReferenceSpace() {
            return Object.assign(new EventTarget(), { getOffsetReferenceSpace: offset => ({ height: window.viewerY - offset.position.y }) });
        }
        updateRenderState(o) {
            this.state = o;
        }
        requestAnimationFrame(fn) {
            requestAnimationFrame((t) => {
                if (this.ended) return;
                fn(t, {
                    session: this,
                    getJointPose: (name) => this.joint(name),
                    getPose: () => ({ transform: pose(...this.coords) }),
                    getViewerPose: space => ({
                        transform: pose(0, space.height ?? window.viewerY, 0),
                        views: ["left", "right"].map((eye, i) => ({
                            eye,
                            transform: pose(i ? 0.032 : -0.032, space.height ?? window.viewerY, 0),
                            projectionMatrix: new Float32Array([
                                1, 0, 0, 0, 0, 1, 0, 0, 0, 0, -1.0005, -1, 0, 0, -0.050025, 0,
                            ]),
                        })),
                    }),
                });
            });
        }
        joint(name) {
            const gap = this.pinching ? 0.004 : 0.032;
            const byName = {
                wrist: [-0.22, 1.52, -0.34],
                "middle-finger-phalanx-proximal": [-0.22, 1.52, -0.44],
                "thumb-tip": [-0.22 - gap, 1.52, -0.52],
                "index-finger-tip": [-0.22 + gap, 1.52, -0.52],
                "middle-finger-tip": [-0.24, 1.48, -0.52],
                "ring-finger-tip": [-0.26, 1.48, -0.52],
                "pinky-finger-tip": [-0.28, 1.48, -0.52],
            };
            return byName[name] ? { transform: pose(...byName[name]), radius: 0.007 } : null;
        }
        coords = [-0.22, 1.52, -0.22];
        async end() {
            this.ended = true;
            this.dispatchEvent(new Event("end"));
            this.texture?.destroy();
        }
    }
    Object.defineProperty(navigator, "xr", {
        value: {
            isSessionSupported: async () => true,
            requestSession: async () => {
                if (!window.attempted) {
                    window.attempted = true;
                    throw new Error("test refusal");
                }
                return (window.live = new Session());
            },
        },
    });
    window.XRRigidTransform = class { constructor(position) { this.position = position; } };
    window.XRGPUBinding = class {
        constructor(session, device) {
            this.session = session;
            this.device = device;
        }
        createProjectionLayer(o) {
            this.session.texture = this.device.createTexture({
                size: [640, 640, 2],
                format: o.colorFormat,
                usage: o.textureUsage | GPUTextureUsage.COPY_SRC,
            });
            return {};
        }
        getViewSubImage(layer, view) {
            return {
                colorTexture: this.session.texture,
                viewport: { x: 0, y: 0, width: 640, height: 640 },
                getViewDescriptor: () => ({ baseArrayLayer: view.eye === "left" ? 0 : 1 }),
            };
        }
    };
    window.readEyes = async () => {
        const device = __adaWebXR.store.device;
        const size = 640 * 640 * 4;
        const buf = device.createBuffer({ size: size * 2, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
        const encoder = device.createCommandEncoder();
        encoder.copyTextureToBuffer(
            { texture: live.texture },
            { buffer: buf, bytesPerRow: 2560, rowsPerImage: 640 },
            [640, 640, 2],
        );
        device.queue.submit([encoder.finish()]);
        await buf.mapAsync(GPUMapMode.READ);
        const images = [0, 1].map((i) => {
            const c = document.createElement("canvas");
            c.width = c.height = 640;
            c.getContext("2d").putImageData(
                new ImageData(new Uint8ClampedArray(buf.getMappedRange(i * size, size).slice(0)), 640, 640),
                0,
                0,
            );
            return c.toDataURL().split(",")[1];
        });
        buf.destroy();
        return images;
    };
}

const browser = await chromium.launch({
    executablePath: process.env.SAGA_CHROMIUM,
    args: ["--enable-unsafe-webgpu", "--enable-features=Vulkan"],
});
try {
    const page = await browser.newPage({ viewport: { width: 980, height: 660 } });
    const errors = [];
    page.on("pageerror", (error) => errors.push(String(error)));
    page.on("console", (message) => {
        if (message.type() === "error") errors.push(message.text());
    });
    await page.addInitScript(installSession);
    await page.goto(url);
    const frames = async (n = 6) => {
        const end = await page.evaluate((n) => (globalThis.__adaSAGAHost?.metrics().presentedFrames ?? 0) + n, n);
        await page.waitForFunction((end) => globalThis.__adaSAGAHost?.metrics().presentedFrames >= end, end, {
            timeout: 90000,
        });
    };
    const capture = async (name) => {
        const pair = await page.evaluate(() => readEyes());
        assert.ok(pair[0] !== pair[1], "Left and right images must differ");
        for (const [i, v] of pair.entries())
            await writeFile(output + "/" + name + i + ".png", Buffer.from(v, "base64"));
        return pair;
    };
    await frames(4);
    const enter = () => page.getByRole("button", { name: "Enter VR" }).click();
    await enter();
    await page.getByText(/test refusal/).waitFor();
    await frames(2);
    for (let i = 0; i < 2; i++) {
        await page.evaluate(height => { window.viewerY = height; }, i ? 1.1 : 1.6);
        await enter();
        await frames(10);
        const floor = await page.evaluate(() => __adaWebXR.floorY);
        assert.ok(Math.abs(floor - (i ? 0.5 : 0)) < 0.001, "Floor must follow the measured seated height");
        const original = await capture("entry" + i);
        const set = async (xyz, trigger, squeeze) => {
            await page.evaluate(
                ([xyz, t, s]) => {
                    live.coords = xyz;
                    live.inputSources[0].gamepad.buttons = [{ value: t }, { value: s }];
                },
                [xyz, trigger, squeeze],
            );
            await frames();
        };
        await set([0, 1.28, -0.44], 0, 0);
        await set([0, 1.28, -0.44], 0, 1);
        await set([0.4, 1.68, -0.65], 0, 1);
        await set([0.4, 1.68, -0.65], 0, 0);
        const aim = [-0.22, 1.52, -0.22];
        await set(aim, 0, 0);
        const moved = await capture("moved" + i);
        assert.ok(
            moved.every((v, index) => v !== original[index]),
            "Cube must move",
        );
        await set(aim, 1, 0);
        await set([0, 1.52, -0.22], 0, 0);
        await set(aim, 0, 0);
        const outside = await capture("outside" + i);
        assert.ok(
            outside.every((v, index) => v !== original[index]),
            "Releasing outside must cancel",
        );
        if (i === 0) {
            await set(aim, 1, 0);
            await set(aim, 0, 0);
        } else {
            await page.evaluate(() => {
                live.controller = live.inputSources[0];
                live.inputSources = [{ handedness: "left", hand: { get: (name) => name } }];
            });
            await frames(8);
            await page.evaluate(() => (live.pinching = true));
            await frames();
            await page.evaluate(() => (live.pinching = false));
            await frames();
            await page.evaluate(() => (live.inputSources = [live.controller]));
            await frames(8);
        }
        const reset = await capture("reset" + i);
        assert.ok(
            reset.every((v, index) => v === original[index]),
            "Reset failed for " + (i ? "hand" : "controller"),
        );
        await page.evaluate(() => live.end());
        await frames(4);
        assert.equal(await page.evaluate(() => __adaWebXR.store.front.length), 1);
        console.log("Verified stereo, move, release outside, reset and exit", i);
    }
    assert.deepEqual(errors, []);
} finally {
    await browser.close();
}
