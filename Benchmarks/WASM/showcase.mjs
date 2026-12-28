import { observePresentations, Sample, summarize } from "./metrics.mjs";

const params = new URLSearchParams(location.search);
const scene = params.get("scene") === "foundry" ? "foundry" : "fireflies";
const foundry = scene === "foundry";
const labels = foundry ? ["1 024", "4 096"] : ["10 000", "50 000"];
const title = foundry ? "Orbital Foundry" : "Firefly Current";
document.title = title + " · AdaEngine";
document.documentElement.lang = "ru";
const panel = document.createElement("section");
panel.id = "showcase";
panel.className = scene;
panel.innerHTML = `
<header>
    <div><p><i></i> ADAENGINE <span>/</span> SWIFT WASM</p><h1>${title}</h1>
    <div class="detail" id="detail"></div></div>
    <div class="numbers"><b id="rate">—</b> <strong>FPS</strong>
    <svg viewBox="0 0 128 23" aria-hidden="true"><polyline id="plot" fill="none" stroke="currentColor" stroke-width="1.6"/></svg>
    <div class="detail" id="interval">Прогрев…</div></div>
</header>
<footer>
    <div class="hint">${foundry ? "Двигайте мышью, чтобы вращать камеру" : "Ведите рой за указателем"} · Щелчок запускает волну</div>
    <nav aria-label="Управление">
        <a id="fireflies" href="?scene=fireflies" aria-label="Firefly Current, клавиша 1">01 <span>Светлячки</span></a>
        <a id="foundry" href="?scene=foundry" aria-label="Orbital Foundry, клавиша 2">02 <span>Орбита</span></a>
        <div class="divide"></div>
        <button id="load" title="Сменить нагрузку (S)">Нагрузка <span></span></button>
        <button id="reset" title="Начать сначала (R)" aria-label="Начать сначала">
          <svg viewBox="0 0 24 24"><path d="M4 10a8 8 0 1 1 1.8 7M4 4v6h6"/></svg></button>
        <button id="hide" title="Скрыть панель (H)" aria-label="Скрыть панель">
          <svg viewBox="0 0 24 24"><path d="M3 9V4h5m8 0h5v5m0 6v5h-5m-8 0H3v-5M8 12h8"/></svg></button>
    </nav>
</footer>`;
document.body.append(panel);
const get = id => panel.querySelector("#" + id);
get(scene).setAttribute("aria-current", "page");
const error = document.createElement("div");
error.id = "showcase-error";
error.setAttribute("role", "alert");
document.body.append(error);
const restore = document.createElement("button");
restore.id = "restore";
restore.textContent = "Показать панель · H";
restore.hidden = true;
document.body.append(restore);

let epoch = performance.now(), suspended = null, lastHUD = 0, lastFrame, sample;
let times = [], ticks = 0, raf = 0, started, count = 0, monitor;
let firstTime, firstSubmission, resources;
const fixed = params.has("time") ? Number(params.get("time")) : NaN;
const workload = () => scene + (demo.stress ? "-stress" : "-standard");
const demo = globalThis.__adaDemo = {
    scene, stress: params.get("stress") === "1", auto: params.get("auto") === "1",
    cap: Number(params.get("cap")), x: 0, y: 0, pulse: -10, updates: 0,
    clock() {
        return Number.isFinite(fixed) ? fixed : ((suspended ?? performance.now()) - epoch) / 1000;
    },
    record(active, time) {
        if (sample && (active !== count || !Number.isFinite(time) || time <= this.time)) {
            invalidate("Simulation stopped or workload changed");
        }
        count = active;
        this.count = active;
        this.time = time;
        this.updates++;
    },
    start() {
        if (!lastFrame || document.hidden || suspended !== null || !count || this.error || Number.isFinite(fixed)) {
            throw new Error(this.error || "A visible animated frame is required");
        }
        reset();
        this.auto = true;
        this.result = null;
        started = performance.now();
    },
};

function countCallback() {
    raf++;
    monitor = requestAnimationFrame(countCallback);
}
function stopSample() {
    if (monitor !== undefined) cancelAnimationFrame(monitor);
    monitor = undefined;
    started = undefined;
    sample = null;
}
function invalidate(reason) {
    if (started !== undefined) demo.result = { valid: false, error: reason };
    stopSample();
    times = [];
}
function fail(reason) {
    demo.error = String(reason);
    invalidate(demo.error);
    error.textContent = "Ошибка WebGPU · " + demo.error + ". Проверьте аппаратное ускорение и обновите страницу.";
}
function reset() {
    invalidate("Reset");
    epoch = suspended ?? performance.now();
    demo.pulse = -10;
    demo.x = demo.y = 0;
    get("rate").textContent = "—";
    get("interval").textContent = "Прогрев…";
    get("plot").setAttribute("points", "");
    get("load").setAttribute("aria-pressed", String(demo.stress));
    get("load").querySelector("span").textContent = labels[Number(demo.stress)];
}
function toggleHUD() {
    panel.hidden = !panel.hidden;
    restore.hidden = !panel.hidden;
}
get("load").onclick = () => {
    demo.stress = !demo.stress;
    reset();
};
get("reset").onclick = reset;
get("hide").onclick = restore.onclick = toggleHUD;
addEventListener("keydown", event => {
    if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
    const command = { Digit1: "fireflies", Digit2: "foundry", KeyS: "load", KeyR: "reset", KeyH: "hide" }[event.code];
    if (command) get(command).click();
});
addEventListener("pointermove", e => {
    if (demo.auto) return;
    demo.x = 2 * e.clientX / innerWidth - 1;
    demo.y = 1 - 2 * e.clientY / innerHeight;
}, { passive: true });
addEventListener("pointerdown", e => {
    if (!demo.auto && e.target.closest("canvas")) demo.pulse = demo.clock();
});
addEventListener("resize", () => invalidate("Viewport changed"));

function completed(frame) {
    const now = performance.now();
    if (document.hidden || suspended !== null || demo.error || !frame.surfaceSize || !count) return;
    lastFrame = frame;
    demo.frames = frame.presentedFrames;
    if (started !== undefined && now - started >= 5000) {
        if (!sample) {
            sample = new Sample(frame, now, workload());
            ticks = demo.updates;
            firstTime = demo.time;
            firstSubmission = frame.submissions;
            resources = [frame.remainingResources];
            raf = 0;
            monitor = requestAnimationFrame(countCallback);
        } else {
            sample.append(frame, now, workload());
            if (now - sample.times[0] >= resources.length * 1000) resources.push(frame.remainingResources);
            if (sample.error || now - sample.times[0] >= 30000) {
                const result = sample.finish();
                demo.result = result.valid ? {
                    ...result, scene, count, stress: demo.stress, seed: 42, pixelRatio: devicePixelRatio,
                    updates: demo.updates - ticks, callbacks: raf, rafHz: raf * 1000 / result.elapsedMS,
                    submissions: frame.submissions - firstSubmission, simulationSeconds: demo.time - firstTime,
                    liveResourcesPerSecond: resources,
                    userAgent: navigator.userAgent, adapter: globalThis.__adaSAGAHost.adapter,
                } : result;
                stopSample();
            }
        }
    }
    if (panel.hidden) return;
    times.push(now);
    if (now - lastHUD < 350 || times.length < 3) return;
    lastHUD = now;
    times = times.filter(t => t >= now - 1500);
    if (times.length < 3) return;
    const stats = summarize(times);
    get("rate").textContent = Math.round(stats.fps);
    get("interval").textContent = "P95  " + stats.p95MS.toFixed(1) + " мс";
    get("detail").textContent = count.toLocaleString("ru") + (foundry ? " деталей" : " спрайтов") + "  ·  " + frame.surfaceSize.join(" × ");
    const recent = times.slice(-65);
    get("plot").setAttribute("points", recent.slice(1).map((t, i) =>
        (i * 128 / (recent.length - 2)) + "," + Math.max(1, 23 - (t - recent[i]) * 0.62)).join(" "));
}

reset();
function attach() {
    const host = globalThis.__adaSAGAHost;
    if (!host) {
        if (document.querySelector("#ada-loader[data-state=error]")) return fail("Запуск не удался");
        requestAnimationFrame(attach);
        return;
    }
    if (host.adapter?.fallback) return fail("Требуется аппаратный адаптер");
    observePresentations(host, completed, fail);
    function syncActivity() {
        if (document.hidden || !document.querySelector("#ada-canvas-root canvas")) {
            if (suspended === null) {
                suspended = performance.now();
                invalidate(document.hidden ? "Hidden tab" : "Canvas detached");
            }
            return;
        }
        if (suspended !== null) {
            epoch += performance.now() - suspended;
            suspended = null;
        }
    }
    document.addEventListener("visibilitychange", syncActivity);
    new MutationObserver(changes => {
        // Ignore the HUD's frequent text replacements.
        const hasElement = node => node.nodeType === Node.ELEMENT_NODE;
        if (changes.some(change => [...change.addedNodes, ...change.removedNodes].some(hasElement))) syncActivity();
    }).observe(document.body, { childList: true, subtree: true });
    syncActivity();
}
attach();
