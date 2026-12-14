import { LocalizedError } from "../localization.js";
import { LEASE_DURATION, LEASE_LIMIT, WAIT_LIMIT } from "./leases.js";

const RENEW_INTERVAL = LEASE_DURATION / 2;
const WAIT_GRACE = 5_000;

const unavailable = () =>
  new LocalizedError("Could not obtain shared write access");
const expired = () => new LocalizedError("Shared write access expired");
const timedOut = () =>
  new LocalizedError("Timed out waiting for shared write access");
const closed = () => new LocalizedError("The session ended.");

function leaseError(reason) {
  switch (reason) {
    case "expired":
      return expired();
    case "wait-timeout":
      return timedOut();
    case "canceled":
      return new LocalizedError("Shared write access was canceled");
    default:
      return unavailable();
  }
}

/** Holds a session file lease only for the lifetime of one agent mutation. */
export class AgentWriteLease {
  #session;
  #requests = new Map();
  #closed = false;
  #listener = (message) => this.#receive(message);

  constructor(session) {
    this.#session = session;
    session.onEditLease = this.#listener;
  }

  async run(paths, { signal, onWaiting } = {}, operation) {
    signal?.throwIfAborted();
    if (this.#closed || this.#session.ended || this.#session.over)
      throw closed();
    if (this.#session.editing === false || this.#session.editingReady === false)
      throw unavailable();

    const request = crypto.randomUUID();
    let grant, stop;
    const acquired = new Promise((resolve) => {
      grant = resolve;
    });
    const stopped = new Promise((_, reject) => {
      stop = reject;
    });
    const acquiring = Promise.race([acquired, stopped]);
    const controller = new AbortController();
    const entry = {
      request,
      grant,
      stop,
      controller,
      onWaiting,
      waiting: false,
      waitingShown: false,
      generation: null,
      sentRenewal: null,
      deadline: Infinity,
      timer: null,
      renewal: null,
    };
    this.#requests.set(request, entry);
    const cancel = () => this.#stop(entry, signal.reason);
    signal?.addEventListener("abort", cancel, { once: true });
    entry.timer = setTimeout(
      () => this.#stop(entry, timedOut()),
      WAIT_LIMIT + WAIT_GRACE,
    );

    try {
      try {
        this.#session.editLease({
          type: "edit.acquire",
          request,
          paths: paths.slice(),
        });
      } catch (error) {
        this.#stop(entry, error);
      }
      const generation = await acquiring;
      const assertHeld = () => {
        controller.signal.throwIfAborted();
        if (
          this.#requests.get(request) !== entry ||
          performance.now() >= entry.deadline
        )
          throw expired();
      };
      assertHeld();
      const result = await Promise.race([
        operation({
          request,
          generation,
          assertHeld,
          signal: controller.signal,
        }),
        stopped,
      ]);
      assertHeld();
      return result;
    } finally {
      signal?.removeEventListener("abort", cancel);
      this.#requests.delete(request);
      clearTimeout(entry.timer);
      clearInterval(entry.renewal);
      this.#setWaiting(entry, false);
      try {
        const release = { type: "edit.release", request };
        if (entry.generation !== null) release.generation = entry.generation;
        this.#session.editLease(release);
      } catch {
        // The authority also releases the lease on transport close or expiry.
      }
    }
  }

  close() {
    this.#closed = true;
    if (this.#session.onEditLease === this.#listener)
      this.#session.onEditLease = null;
    for (const entry of this.#requests.values()) this.#stop(entry, closed());
  }

  #receive({ request, state, generation, reason }) {
    const entry = this.#requests.get(request);
    if (!entry || entry.controller.signal.aborted) return;

    if (state === "queued") {
      if (entry.generation === null) this.#setWaiting(entry, true);
      return;
    }
    if (state === "released" || state === "rejected") {
      if (entry.generation === null || entry.generation === generation)
        this.#stop(entry, leaseError(reason));
      return;
    }
    if (
      state !== "granted" ||
      !Number.isSafeInteger(generation) ||
      generation <= 0
    )
      return;

    if (entry.generation === null) {
      const now = performance.now();
      entry.generation = generation;
      entry.limit = now + LEASE_LIMIT;
      this.#setWaiting(entry, false);
      this.#expireAt(entry, now + LEASE_DURATION);
      entry.renewal = setInterval(() => this.#renew(entry), RENEW_INTERVAL);
      entry.grant(generation);
    } else if (entry.generation === generation && entry.sentRenewal !== null) {
      if (performance.now() >= entry.deadline) {
        this.#stop(entry, expired());
        return;
      }
      this.#expireAt(
        entry,
        Math.min(entry.sentRenewal + LEASE_DURATION, entry.limit),
      );
      entry.sentRenewal = null;
    }
  }

  #renew(entry) {
    if (entry.controller.signal.aborted) return;
    const now = performance.now();
    if (now >= entry.deadline) {
      this.#stop(entry, expired());
      return;
    }
    if (entry.sentRenewal !== null) return;
    entry.sentRenewal = now;
    try {
      this.#session.editLease({
        type: "edit.renew",
        request: entry.request,
        generation: entry.generation,
      });
    } catch (error) {
      this.#stop(entry, error);
    }
  }

  #expireAt(entry, deadline) {
    clearTimeout(entry.timer);
    entry.deadline = deadline;
    entry.timer = setTimeout(
      () => this.#stop(entry, expired()),
      Math.max(0, Math.ceil(deadline - performance.now())),
    );
  }

  #stop(entry, error) {
    if (entry.controller.signal.aborted) return;
    entry.controller.abort(error);
    entry.stop(error);
  }

  #setWaiting(entry, waiting) {
    if (!entry.onWaiting || entry.waiting === waiting) return;
    entry.waiting = waiting;
    // Keep callbacks outside the authority's synchronous host-local dispatch.
    queueMicrotask(() => {
      if (
        entry.waiting !== waiting ||
        entry.waitingShown === waiting ||
        (waiting && entry.controller.signal.aborted)
      )
        return;
      entry.waitingShown = waiting;
      try {
        entry.onWaiting(waiting);
      } catch (error) {
        this.#stop(entry, error);
      }
    });
  }
}
