// The baseline and the last completion bound the measured intervals.
export function summarize(times) {
    const frames = times.length - 1;
    const elapsedMS = times.at(-1) - times[0];
    const intervals = times.slice(1).map((time, index) => time - times[index]);
    if (frames < 1 || intervals.some(dt => !Number.isFinite(dt) || dt <= 0)) {
        throw new Error("Missing or invalid canvas completion timestamps");
    }
    intervals.sort((a, b) => a - b);
    const rank = q => intervals[Math.ceil(q * frames) - 1];
    return {
        frames, elapsedMS, fps: frames * 1000 / elapsedMS,
        medianMS: rank(0.5), p95MS: rank(0.95), p99MS: rank(0.99),
        over50MS: intervals.reduce((sum, dt) => sum + Number(dt > 50), 0),
    };
}

// Attach to this export's host only. Operation 12 completes after the canvas copy.
// Never count a queue submission, an acquisition, or a rejected presentation.
export function observePresentations(host, complete, fail) {
    const handle = host.handle;
    host.handle = function(bytes, ...args) {
        const reply = handle.call(this, bytes, ...args);
        const presenting = bytes[0] === 12 && !bytes[1] && !bytes[2] && !bytes[3];
        reply.then(presenting ? () => complete(host.metrics()) : undefined, fail);
        return reply;
    };
}

export class Sample {
    constructor(first, now, workload) {
        this.start = first.presentedFrames;
        this.surface = first.surfaceSize.join("×");
        this.workload = workload;
        this.times = [now];
    }
    append(frame, now, workload) {
        if (frame.surfaceSize?.join("×") !== this.surface) this.invalidate("Canvas size changed");
        if (workload !== this.workload) this.invalidate("Workload changed");
        if (frame.presentedFrames !== this.start + this.times.length) this.invalidate("Lost canvas completion");
        if (!this.error) this.times.push(now);
    }
    invalidate(message) {
        this.error ??= message;
    }
    finish() {
        if (this.error) return { valid: false, error: this.error };
        try {
            return { valid: true, ...summarize(this.times), surface: this.surface, times: this.times };
        } catch (error) {
            return { valid: false, error: error.message };
        }
    }
}
