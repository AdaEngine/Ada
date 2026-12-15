// The host owns the queue and checks the expiration even if no timer has fired.
import { validPath } from "../documents.js";

const MAX_PATHS = 8;
const MAX_PATH_BYTES = 2048;
const MAX_PENDING_PER_PEER = 4;
const MAX_REQUESTS_PER_PEER = 4096;
export const LEASE_DURATION = 20_000;
export const LEASE_LIMIT = 120_000;
export const WAIT_LIMIT = 300_000;
const DEVICE_NAME = /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i;
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const isGeneration = (value) => Number.isSafeInteger(value) && value > 0;
const collides = (a, b) =>
  a === b || a.startsWith(b + "/") || b.startsWith(a + "/");
const overlaps = (a, b) =>
  a.some((path) => b.some((other) => collides(path, other)));

function isEditablePath(path) {
  return (
    validPath(path) &&
    /\.(ada|ascn|md|txt)$/i.test(path) &&
    !/^docs\/attachments(?:\/|$)/i.test(path) &&
    path
      .split("/")
      .every((part) => !part.endsWith(".") && !DEVICE_NAME.test(part))
  );
}

function checkedPathKeys(paths) {
  if (
    !Array.isArray(paths) ||
    paths.length === 0 ||
    paths.length > MAX_PATHS ||
    !paths.every(isEditablePath) ||
    paths.reduce((size, path) => size + path.length, 0) > MAX_PATH_BYTES
  )
    return null;
  const keys = paths.map((path) => path.toLowerCase()).sort();
  for (let index = 0; index < keys.length; index++)
    if (keys.slice(index + 1).some((other) => collides(keys[index], other)))
      return null;
  return keys;
}

export function readEditLocks(message) {
  if (
    !Number.isSafeInteger(message.revision) ||
    message.revision < 0 ||
    !Array.isArray(message.leases) ||
    message.leases.length > MAX_PENDING_PER_PEER * 8
  )
    return null;
  const leases = [];
  const allKeys = [];
  for (const entry of message.leases) {
    const keys = checkedPathKeys(entry?.paths);
    if (
      !keys ||
      typeof entry.peer !== "string" ||
      !entry.peer ||
      entry.peer.length > 64 ||
      overlaps(allKeys, keys)
    )
      return null;
    leases.push({ peer: entry.peer, paths: entry.paths.slice() });
    allKeys.push(...keys);
  }
  return { revision: message.revision, leases };
}

export class SessionWriteLeases {
  #requests = new Map();
  #queue = [];
  #grants = new Set();
  #generation = 0;
  #timer = null;
  #revision = 0;
  #projected = new Set();

  constructor({ respond, publish, now = () => performance.now() }) {
    this.respond = respond;
    this.publish = publish;
    this.now = now;
  }

  get projection() {
    return {
      type: "edit.locks",
      revision: this.#revision,
      leases: Array.from(this.#grants, ({ peer, paths }) => ({
        peer,
        paths: paths.slice(),
      })),
    };
  }

  receive(peer, { type, request, paths, generation }) {
    if (
      !["edit.acquire", "edit.renew", "edit.release"].includes(type) ||
      typeof request !== "string" ||
      !UUID.test(request)
    )
      return;
    const id = request.toLowerCase();
    const clock = this.now();
    this.#advance(clock);
    let known = this.#requests.get(peer);
    const previous = known?.get(id);
    switch (type) {
      case "edit.acquire": {
        if (previous) {
          this.#send(peer, id, previous);
          return;
        }
        const keys = checkedPathKeys(paths);
        if (!keys) {
          this.#send(peer, id, { state: "rejected", reason: "invalid" });
          return;
        }
        if (
          (known?.size ?? 0) >= MAX_REQUESTS_PER_PEER ||
          this.#queue.filter((entry) => entry.peer === peer).length +
            Array.from(this.#grants).filter((entry) => entry.peer === peer)
              .length >=
            MAX_PENDING_PER_PEER
        ) {
          this.#send(peer, id, { state: "rejected", reason: "busy" });
          return;
        }
        if (!known) this.#requests.set(peer, (known = new Map()));
        const entry = {
          id,
          peer,
          paths: paths.slice(),
          keys,
          state: "queued",
          expires: clock + WAIT_LIMIT,
        };
        known.set(id, entry);
        this.#queue.push(entry);
        this.#advance(clock);
        if (entry.state === "queued") this.#send(peer, id, entry);
        return;
      }
      case "edit.renew":
        if (
          previous?.state === "granted" &&
          previous.generation === generation
        ) {
          previous.expires = Math.min(clock + LEASE_DURATION, previous.limit);
          this.#send(peer, id, previous);
          this.#advance(clock);
        } else if (previous?.state === "released")
          this.#send(peer, id, previous);
        return;
      case "edit.release":
        if (
          generation !== undefined &&
          (!isGeneration(generation) || previous?.generation !== generation)
        )
          return;
        if (previous?.state === "released") {
          this.#send(peer, id, previous);
          return;
        }
        if (previous) {
          this.#finish(previous, "canceled");
        } else if ((known?.size ?? 0) < MAX_REQUESTS_PER_PEER) {
          if (!known) this.#requests.set(peer, (known = new Map()));
          const terminal = { state: "released", reason: "canceled" };
          known.set(id, terminal);
          this.#send(peer, id, terminal);
        }
        this.#advance(clock);
        return;
    }
  }

  owns(peer, request, generation, paths) {
    if (typeof request !== "string" || !UUID.test(request)) return false;
    const current = this.#requests.get(peer)?.get(request.toLowerCase());
    const keys = checkedPathKeys(paths);
    return (
      current?.state === "granted" &&
      current.generation === generation &&
      current.expires > this.now() &&
      !!keys &&
      keys.length === current.keys.length &&
      keys.every((path, index) => path === current.keys[index])
    );
  }

  disconnect(peer) {
    for (const grant of this.#grants)
      if (grant.peer === peer) this.#grants.delete(grant);
    this.#queue = this.#queue.filter((entry) => entry.peer !== peer);
    this.#requests.delete(peer);
    this.#advance(this.now());
  }

  revokePaths(paths) {
    if (!paths.length) return;
    const keys = paths.map((path) => path.toLowerCase());
    for (const entry of [...this.#grants, ...this.#queue])
      if (overlaps(entry.keys, keys)) this.#finish(entry, "canceled");
    this.#advance(this.now());
  }

  close() {
    clearTimeout(this.#timer);
    this.#timer = null;
    this.#requests.clear();
    this.#queue = [];
    this.#grants.clear();
    this.#projected.clear();
  }

  #advance(clock) {
    for (const entry of this.#grants)
      if (entry.expires <= clock) this.#finish(entry, "expired");

    const blockers = Array.from(this.#grants).flatMap(({ keys }) => keys);
    const remaining = [];
    for (const entry of this.#queue) {
      if (entry.state !== "queued") continue;
      if (entry.expires <= clock) {
        this.#finish(entry, "wait-timeout");
        continue;
      }
      if (overlaps(entry.keys, blockers)) {
        remaining.push(entry);
      } else {
        entry.state = "granted";
        entry.generation = ++this.#generation;
        entry.expires = clock + LEASE_DURATION;
        entry.limit = clock + LEASE_LIMIT;
        this.#grants.add(entry);
        this.#send(entry.peer, entry.id, entry);
      }
      // An older request reserves its ordering across its entire file set.
      blockers.push(...entry.keys);
    }
    this.#queue = remaining;

    if (
      this.#projected.size !== this.#grants.size ||
      Array.from(this.#grants).some((entry) => !this.#projected.has(entry))
    ) {
      this.#projected = new Set(this.#grants);
      this.#revision++;
      this.publish(this.projection);
    }
    clearTimeout(this.#timer);
    const next = Math.min(
      ...Array.from(this.#grants, (entry) => entry.expires),
      ...remaining.map((entry) => entry.expires),
    );
    this.#timer = Number.isFinite(next)
      ? setTimeout(
          () => this.#advance(this.now()),
          Math.max(1, Math.ceil(next - clock)),
        )
      : null;
  }

  #finish(entry, reason) {
    this.#grants.delete(entry);
    entry.state = "released";
    const terminal = {
      state: "released",
      generation: entry.generation,
      reason,
    };
    this.#requests.get(entry.peer).set(entry.id, terminal);
    this.#send(entry.peer, entry.id, terminal);
  }

  #send(peer, request, { state, generation, reason }) {
    this.respond(peer, {
      type: "edit.lease",
      request,
      state,
      generation,
      reason,
    });
  }
}
