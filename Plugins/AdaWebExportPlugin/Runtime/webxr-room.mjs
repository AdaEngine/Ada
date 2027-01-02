// The only objects crossing into Swift are snapshots. XRFrame, its subimages and
// their GPU textures are borrowed synchronously inside the session callback.
const identity = (x, y, z) => new Float32Array([1,0,0,0, 0,1,0,0, 0,0,1,0, x,y,z,1]);

export function preview(time, width, height) {
    const near = 0.05, far = 100, depth = far / (near - far);
    const scale = 1.65;
    const projection = new Float32Array([
        scale * height / width,0,0,0, 0,scale,0,0, 0,0,depth,-1, 0,0,near * depth,0
    ]);
    return { time, floor: true, head: identity(0, 1.6, 0),
        views: [{ width, height, pose: identity(0, 1.6, 0.62), projection }] };
}

const joints = [
    "wrist", "thumb-metacarpal", "thumb-phalanx-proximal", "thumb-phalanx-distal", "thumb-tip",
    ...["index-finger", "middle-finger", "ring-finger", "pinky-finger"].flatMap(finger =>
        ["metacarpal", "phalanx-proximal", "phalanx-intermediate", "phalanx-distal", "tip"]
            .map(part => finger + "-" + part))
];

export function sampleSource(source, frame, space, time, motion) {
    if (!source) return null;
    if (source.hand) {
        const samples = joints.map(name => {
            const joint = source.hand.get(name);
            const pose = joint && frame.getJointPose(joint, space);
            return pose ? { pose: pose.transform.matrix, radius: pose.radius } : null;
        });
        // WebXR starts at the wrist. The shared recognizer also expects a palm.
        const wrist = samples[0]?.pose, knuckle = samples[11]?.pose;
        if (!wrist || !knuckle) return null;
        const palm = wrist.slice();
        for (let i = 12; i < 15; i++) palm[i] = (wrist[i] + knuckle[i]) / 2;
        return { joints: [{ pose: palm }, ...samples] };
    }
    const grip = source.gripSpace && frame.getPose(source.gripSpace, space);
    if (!grip) {
        motion.delete(source);
        return null;
    }
    const aim = frame.getPose(source.targetRaySpace, space);
    const buttons = source.gamepad?.mapping === "xr-standard" ? source.gamepad.buttons : [];
    const point = grip.transform.position, previous = motion.get(source);
    let velocity = grip.linearVelocity;
    if (!velocity && previous && time > previous.time && time - previous.time <= 80) {
        const speed = 1000 / (time - previous.time);
        velocity = { x: (point.x - previous.x) * speed, y: (point.y - previous.y) * speed,
            z: (point.z - previous.z) * speed };
    }
    motion.set(source, { x: point.x, y: point.y, z: point.z, time });
    return { grip: grip.transform.matrix, aim: aim?.transform.matrix, velocity,
        trigger: buttons[0]?.value, squeeze: buttons[1]?.value };
}

export function destinations(binding, layer, views) {
    if (views.length !== 2) return null;
    const left = views.find(view => view.eye === "left");
    const right = views.find(view => view.eye === "right");
    if (!left || !right) return null;
    return [left, right].map(view => {
        const image = binding.getViewSubImage(layer, view);
        const { x, y, width, height } = image.viewport;
        return { view, texture: image.colorTexture, origin: [x, y, image.getViewDescriptor().baseArrayLayer ?? 0],
            width, height };
    });
}

// Never overwrite the visible pair while SAGA is presenting the next eye.
export class FrameStore {
    front = [];
    back = [];
    written = 0;

    constructor(device) { this.device = device; }

    stage(source) {
        const { width, height, format } = source;
        const index = this.written++;
        let texture = this.back[index];
        if (!texture || texture.width !== width || texture.height !== height || texture.format !== format) {
            texture?.destroy();
            texture = this.back[index] = this.device.createTexture({
                size: [width, height], format, usage: GPUTextureUsage.COPY_SRC | GPUTextureUsage.COPY_DST
            });
        }
        const encoder = this.device.createCommandEncoder();
        encoder.copyTextureToTexture({ texture: source }, { texture }, [width, height]);
        this.device.queue.submit([encoder.finish()]);
    }

    commit(expected) {
        if (expected && this.written === expected) {
            [this.front, this.back] = [this.back, this.front];
        }
        this.written = 0;
    }

    display(targets) {
        if (this.front.length !== targets.length || targets.some(({ width, height }, i) =>
            width !== this.front[i].width || height !== this.front[i].height)) return false;
        const encoder = this.device.createCommandEncoder();
        targets.forEach(({ texture, origin, width, height }, i) =>
            encoder.copyTextureToTexture({ texture: this.front[i] }, { texture, origin }, [width, height]));
        this.device.queue.submit([encoder.finish()]);
        return true;
    }

    clear() {
        for (const texture of [...this.front, ...this.back]) texture.destroy();
        this.front = [];
        this.back = [];
        this.written = 0;
    }
}

export class RoomDriver {
    session = null;
    pending = false;
    reset = true;
    expected = 0;
    motion = new WeakMap();
    sources = [];
    stopped = false;
    floorY = 0;
    transitions = [];
    controls = null;

    constructor(canvas, status, button) {
        this.canvas = canvas;
        this.status = status;
        this.button = button;
        button.onclick = () => this.enter();
    }

    connect(device, compatible) {
        this.store = new FrameStore(device);
        this.context = this.canvas.getContext("webgpu");
        this.context.configure({ device, format: "rgba8unorm", alphaMode: "opaque", usage: GPUTextureUsage.COPY_DST });
        device.lost.then(() => this.fail("Graphics device lost. Reload the page."));
        if (this.xrCompatible && !compatible) this.unavailable("No compatible XR graphics adapter.");
        this.schedulePreview();
    }

    unavailable(reason) {
        this.button.hidden = true;
        this.status.textContent = reason;
    }

    fail(reason) {
        this.stopped = true;
        this.session?.end().catch(() => {});
        this.invalidate();
        this.unavailable(reason);
        console.error(reason);
    }

    invalidate() {
        this.expected = 0;
        this.store?.clear();
        this.reset = true;
        this.motion = new WeakMap();
        this.controls = null;
        this.transitions.length = 0;
        this.sources = [];
        this.tracked = [];
        this.interrupted = true;
        this.cancelInput();
    }

    cancelInput() {
        if (this.interrupted && this.receive) {
            const receive = this.receive;
            this.receive = null;
            this.interrupted = false;
            receive(null);
        }
    }

    next(receive) {
        this.store.commit(this.expected);
        this.expected = 0;
        this.receive = receive;
        this.cancelInput();
    }

    present(texture) {
        if (this.expected) this.store.stage(texture);
    }

    send(snapshot) {
        if (!this.receive || this.stopped) return;
        const receive = this.receive;
        this.receive = null;
        this.expected = snapshot.views.length;
        snapshot.reset = this.reset;
        this.reset = false;
        receive(snapshot);
    }

    schedulePreview() {
        if (this.stopped || this.session || this.windowFrame != null) return;
        this.windowFrame = requestAnimationFrame(time => {
            this.windowFrame = null;
            if (this.stopped || this.session) return;
            this.schedulePreview();
            const scale = Math.min(devicePixelRatio, 1440 / Math.max(1, innerWidth), 960 / Math.max(1, innerHeight));
            const width = Math.max(1, Math.round(innerWidth * scale));
            const height = Math.max(1, Math.round(innerHeight * scale));
            if (this.canvas.width !== width || this.canvas.height !== height) {
                this.canvas.width = width;
                this.canvas.height = height;
                this.invalidate();
            }
            if (this.store.front.length) {
                this.store.display([{ texture: this.context.getCurrentTexture(), origin: [0,0,0], width, height }]);
            }
            if (this.receive) this.send(preview(time, width, height));
        });
    }

    async enter() {
        if (this.pending || this.session || this.stopped) return;
        this.pending = true;
        this.button.disabled = true;
        this.status.textContent = "Starting VR…";
        let session;
        try {
            session = await navigator.xr.requestSession("immersive-vr", {
                requiredFeatures: ["webgpu"], optionalFeatures: ["local-floor", "hand-tracking"]
            });
            if (this.stopped) { await session.end(); return; }
            this.session = session;
            cancelAnimationFrame(this.windowFrame);
            this.windowFrame = null;
            this.invalidate();
            const events = new AbortController();
            const listen = (target, type, run) => target.addEventListener(type, run, { signal: events.signal });
            listen(session, "end", () => {
                events.abort();
                this.leave(session);
            });
            listen(session, "visibilitychange", () => this.invalidate());
            listen(session, "inputsourceschange", () => this.invalidate());
            let floor = true;
            const reference = await session.requestReferenceSpace("local-floor").catch(() => {
                floor = false;
                return session.requestReferenceSpace("local");
            });
            if (this.session !== session) return;
            const binding = new XRGPUBinding(session, this.store.device);
            const layer = binding.createProjectionLayer({
                colorFormat: "rgba8unorm", textureUsage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_DST
            });
            session.updateRenderState({ layers: [layer], depthNear: 0.05, depthFar: 100 });
            this.status.textContent = "Use the headset menu to exit VR.";
            let space;
            listen(reference, "reset", () => { space = null; this.invalidate(); });
            const tick = (time, frame) => {
                if (this.session !== session || this.stopped) return;
                try {
                    session.requestAnimationFrame(tick);
                    if (session.visibilityState !== "visible") return;
                    if (!space) {
                        const first = frame.getViewerPose(reference);
                        if (!first) return;
                        const { x, y, z } = first.transform.position;
                        const m = first.transform.matrix;
                        const angle = Math.atan2(m[8], m[10]) / 2;
                        // Place the table at the same reach in local and floor-relative spaces.
                        // Keep the preview's table and panel within reach for seated players.
                        // Floor geometry and collision use the measured plane in this space.
                        this.floorY = floor ? 1.6 - y : 0;
                        space = reference.getOffsetReferenceSpace(new XRRigidTransform(
                            { x, y: y - 1.6, z },
                            { x: 0, y: Math.sin(angle), z: 0, w: Math.cos(angle) }
                        ));
                    }
                    this.draw(time, frame, space, binding, layer);
                } catch (error) {
                    this.leave(session, error);
                    session.end().catch(() => {});
                }
            };
            session.requestAnimationFrame(tick);
        } catch (error) {
            if (session) await session.end().catch(() => {});
            this.leave(session, error);
        } finally {
            this.pending = false;
            this.button.disabled = Boolean(this.session);
        }
    }

    leave(session, error) {
        if (this.session && this.session !== session) return;
        this.session = null;
        if (this.stopped) return;
        this.invalidate();
        this.status.textContent = error ? "VR unavailable. " + error.message + " Try again." : "Room preview";
        this.button.disabled = false;
        this.schedulePreview();
    }

    draw(time, frame, space, binding, layer) {
        const pose = frame.getViewerPose(space);
        const targets = pose && destinations(binding, layer, pose.views);
        if (!targets) {
            if (!this.reset) this.invalidate();
            return;
        }
        const sizes = targets.map(t => [t.width, t.height].join("x")).join("/");
        const inputs = Array.from(frame.session.inputSources);
        const sources = ["left", "right"].map(side => inputs.find(input =>
            input.handedness === side && (input.hand || input.targetRayMode === "tracked-pointer")));
        if (sizes !== this.sizes || sources.some((source, i) => source !== this.sources[i])) {
            this.invalidate();
            this.sizes = sizes;
            this.sources = sources;
        }
        this.store.display(targets);
        // Observe dropouts even between two Swift ticks. A release after a
        // missing sample must cancel capture, never activate the old target.
        const samples = sources.map(source => sampleSource(source, frame, space, time, this.motion));
        const tracked = samples.map(sample => sample?.joints
            ? [5, 10, 15, 20, 25].every(i => sample.joints[i])
            : Boolean(sample?.aim && sample.trigger != null));
        if (this.tracked?.some((valid, i) => valid && !tracked[i])) {
            this.invalidate();
            return;
        }
        this.tracked = tracked;
        // Preserve edges with their actual poses. Never queue head poses or borrowed GPU objects.
        // Match the shared grip and pinch hysteresis, including rearming after loss.
        const controls = samples.map((sample, i) => {
            const previous = this.controls?.[i] ?? 0;
            if (sample?.joints) {
                const a = sample.joints[5]?.pose, b = sample.joints[10]?.pose;
                return a && b && Math.hypot(a[12]-b[12], a[13]-b[13], a[14]-b[14]) < (previous ? .04 : .025) ? 1 : 0;
            }
            const down = (value, bit) => value > (previous & bit ? .4 : .65) ? bit : 0;
            return down(sample?.trigger, 1) | down(sample?.squeeze, 2);
        });
        if (this.controls && controls.some((value, i) => value !== this.controls[i])) {
            if (this.transitions.length >= 8) {
                this.invalidate();
                return;
            }
            this.transitions.push(samples);
        }
        this.controls = controls;
        if (!this.receive) return;
        const [left, right] = this.transitions.shift() ?? samples;
        this.send({ time, floor: true, floorY: this.floorY, head: pose.transform.matrix, left, right,
            views: targets.map(({ view, width, height }) => ({
                width, height,
                pose: view.transform.matrix, projection: view.projectionMatrix
            })) });
    }
}

export async function openRoom(openWebGPU) {
    const canvas = document.createElement("canvas");
    document.getElementById("ada-canvas-root").append(canvas);
    const bar = document.createElement("div");
    bar.style.cssText = "position:fixed;bottom:5%;left:50%;transform:translateX(-50%);display:flex;align-items:center;gap:12px;padding:10px 16px;background:#0b1c2bed;border:1px solid #34516a;border-radius:12px;color:white;font:15px system-ui;max-width:90vw;width:max-content";
    const status = document.createElement("span");
    status.setAttribute("role", "status");
    status.textContent = "Room preview";
    const button = document.createElement("button");
    button.textContent = "Enter VR";
    button.style.cssText = "color:#092235;background:#68e0ee;border:0;border-radius:7px;min-height:44px;padding:0 20px;cursor:pointer;font:600 16px system-ui;white-space:nowrap";
    bar.append(status, button);
    document.body.append(bar);
    const driver = new RoomDriver(canvas, status, button);
    if (!isSecureContext) driver.unavailable("Open over HTTPS to enter VR.");
    else if (!navigator.xr || !await navigator.xr.isSessionSupported("immersive-vr").catch(() => false))
        driver.unavailable("VR requires a WebXR headset browser.");
    else if (!globalThis.XRGPUBinding) driver.unavailable("This browser cannot use WebGPU in VR.");
    driver.xrCompatible = !button.hidden;
    const host = await openWebGPU(null, { presentation: driver });
    if (!driver.store) throw new Error("Export with the WebXR-compatible SAGA browser host.");
    globalThis.__adaWebXR = driver;
    return host;
}
