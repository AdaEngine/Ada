import assert from "node:assert/strict";
import test from "node:test";
import { summarize } from "./metrics.mjs";

test("rates use elapsed time and nearest rank intervals, including stalls", () => {
    const times = [500, 510, 520, 530, 580, 640];
    const report = summarize(times);
    assert.equal(report.frames, 5);
    assert.equal(report.elapsedMS, 140);
    assert.equal(report.fps, 5000 / 140);
    assert.equal(report.medianMS, 10, "report the median interval");
    assert.equal(report.p95MS, 60);
    assert.equal(report.p99MS, 60);
    assert.equal(report.over50MS, 1);
    assert.deepEqual(times, [500, 510, 520, 530, 580, 640]);
});

test("incomplete or non-monotonic samples cannot receive a score", () => {
    for (const times of [[], [10], [10, 10], [10, 9], [NaN, 10], [1, Infinity]]) {
        assert.throws(() => summarize(times), /completion/);
    }
});

test("percentiles keep a single long tail separate", () => {
    const times = Array.from({ length: 101 }, (_, i) => i * 8 + Math.max(0, i - 95) * 10);
    const report = summarize(times);
    assert.equal(report.p95MS, 8);
    assert.equal(report.p99MS, 18);
});

test("only completed canvas presentations are sampled", async () => {
    const { observePresentations } = await import("./metrics.mjs");
    let completed = 0, rejected = 0, resolve;
    const host = {
        handle: bytes => bytes[0] === 11 ? Promise.resolve() : new Promise((ok, fail) => {
            if (bytes[4] === 9) fail(new Error("lost"));
            else resolve = ok;
        }),
        metrics: () => ({ presentedFrames: 1 }),
    };
    observePresentations(host, () => completed++, () => rejected++);
    await host.handle([11, 0, 0, 0]);
    const present = host.handle([12, 0, 0, 0]);
    assert.equal(completed, 0);
    resolve();
    await present;
    await assert.rejects(host.handle([12, 0, 0, 0, 9]));
    assert.equal(completed, 1);
    assert.equal(rejected, 1);
});

test("invalidation is sticky and partial samples never have FPS", async () => {
    const { Sample } = await import("./metrics.mjs");
    const frame = (presentedFrames, width = 1920) => ({ presentedFrames, surfaceSize: [width, 1080] });
    for (const change of ["resize", "load", "hidden", "gap"]) {
        const run = new Sample(frame(5), 10, "standard");
        run.append(frame(6), 20, "standard");
        if (change === "hidden") run.invalidate("Hidden tab");
        run.append(frame(change === "gap" ? 9 : 7, change === "resize" ? 1280 : 1920), 30,
            change === "load" ? "stress" : "standard");
        run.append(frame(8), 40, "standard");
        assert.equal(run.finish().valid, false);
        assert.equal(run.finish().fps, undefined);
    }
});

test("device loss before the present packet is reported", async () => {
    const { observePresentations } = await import("./metrics.mjs");
    const error = Object.assign(new Error("Device lost"), { status: 3 });
    const host = { handle: async () => { throw error; } };
    let observed;
    observePresentations(host, assert.fail, reason => { observed = reason; });
    await assert.rejects(host.handle([6, 0, 0, 0]), /Device lost/);
    assert.equal(observed, error);
});
