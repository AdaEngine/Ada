import { clone, validPath } from "../documents.js";
import { decode, encode } from "../platform.js";
import { parseSceneValue, stringifySceneValue } from "../scene-codec.js";
import { CHUNK } from "./protocol.js";

const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const MAX_ENTITIES = 4096;
const MAX_CHANGES = 100;
const MAX_OPERATIONS = 256;
const MAX_PATCH_BYTES = 90 * 1024;
const MAX_STATE_LENGTH = Math.ceil((16 * 1024 * 1024) / 3) * 4;
const MAX_STATE_CHUNKS = Math.ceil(MAX_STATE_LENGTH / CHUNK);
const MAX_QUEUED = 32;
const MAX_DEPTH = 10;
const ENTITY_FIELDS = new Set(["name", "enabled", "parent", "components"]);
const UNSAFE = new Set(["__proto__", "prototype", "constructor"]);
const encoder = new TextEncoder();
const uint = (value) => Number.isSafeInteger(value) && value >= 0;
const uuid = (value) => typeof value === "string" && UUID.test(value);
const boundedName = (value) =>
  typeof value === "string" && value.length > 0 && value.length <= 256;
const key = (value) => boundedName(value) && !UNSAFE.has(value);
const object = (value) =>
  value !== null && typeof value === "object" && !Array.isArray(value);
const equal = (a, b) => stringifySceneValue(a) === stringifySceneValue(b);
const encodeValue = (value) =>
  value === undefined ? null : stringifySceneValue(value);
const decodeValue = (value) =>
  value === null ? undefined : parseSceneValue(value);

export const isSharedScenePath = (path) =>
  validPath(path) && /\.ascn$/i.test(path);

function axisRoute(route) {
  return (
    route[0] === "components" &&
    ["AdaTransform.Transform", "AdaEngine.Transform"].includes(route[1]) &&
    ["position", "scale"].includes(route[2]) &&
    route.length === 3
  );
}

function routesOverlap(a, b) {
  return (
    a.entity === b.entity &&
    a.route.slice(0, b.route.length).every((part, i) => part === b.route[i])
  );
}

function resembles(value) {
  return (
    value?.format === "ada.scene" &&
    value.schemaVersion === 1 &&
    Array.isArray(value.entities) &&
    value.entities.length <= MAX_ENTITIES
  );
}

// Arrays are atomic except the independent position and scale axes. Quaternion
// members and recursively structured components keep their normal semantics.
function diffField(entity, route, before, after, out) {
  if (equal(before, after)) return;
  if (route.length < MAX_DEPTH && object(before) && object(after)) {
    for (const field of new Set([
      ...Object.keys(before),
      ...Object.keys(after),
    ]))
      diffField(
        entity,
        [...route, field],
        Object.hasOwn(before, field) ? before[field] : undefined,
        Object.hasOwn(after, field) ? after[field] : undefined,
        out,
      );
  } else if (
    axisRoute(route) &&
    Array.isArray(before) &&
    Array.isArray(after) &&
    before.length === 3 &&
    after.length === 3
  ) {
    for (let i = 0; i < 3; i++)
      diffField(entity, [...route, i], before[i], after[i], out);
  } else {
    out.push({
      entity,
      route,
      before: encodeValue(before),
      after: encodeValue(after),
    });
  }
}

function sceneDiff(before, after) {
  if (!resembles(before) || !resembles(after)) return null;
  const { entities: prior, ...previous } = before;
  const { entities: next, ...following } = after;
  if (!equal(previous, following)) return null;
  const old = new Map(prior.map((e) => [e.id, e]));
  const updated = new Map(next.map((e) => [e.id, e]));
  if (updated.size !== next.length) return null;
  const out = [];
  for (const [id, entity] of old) {
    const changed = updated.get(id);
    if (!changed) {
      diffField(id, [], entity, undefined, out);
      continue;
    }
    for (const field of ENTITY_FIELDS)
      diffField(id, [field], entity[field], changed[field], out);
  }
  for (const [id, entity] of updated)
    if (!old.has(id)) diffField(id, [], undefined, entity, out);
  return out.length ? readChanges(out) : out;
}

function safeValue(value, depth = 0) {
  if (depth > MAX_DEPTH + 4) return false;
  if (value === null || typeof value === "boolean" || typeof value === "string")
    return true;
  if (typeof value === "number") return Number.isFinite(value);
  if (typeof value === "bigint")
    return value >= -9223372036854775808n && value <= 18446744073709551615n;
  if (Array.isArray(value))
    return (
      value.length <= MAX_ENTITIES &&
      value.every((part) => safeValue(part, depth + 1))
    );
  return (
    object(value) &&
    Object.entries(value).every(
      ([name, child]) => key(name) && safeValue(child, depth + 1),
    )
  );
}

function validSceneValue(encoded, value) {
  return (
    encoded === null ||
    (typeof encoded === "string" &&
      safeValue(value) &&
      encodeValue(value) === encoded)
  );
}

function validChange({ entity, route, before, after }) {
  if (
    !boundedName(entity) ||
    !Array.isArray(route) ||
    route.length > MAX_DEPTH ||
    before === after
  )
    return false;
  const old = decodeValue(before);
  const next = decodeValue(after);
  if (!validSceneValue(before, old) || !validSceneValue(after, next))
    return false;
  if (!route.length) {
    const present = before === null ? next : old;
    return (
      (before === null || after === null) &&
      present?.id === entity &&
      typeof present.name === "string" &&
      (present.enabled === undefined || typeof present.enabled === "boolean") &&
      (present.parent == null || boundedName(present.parent)) &&
      object(present.components) &&
      Object.values(present.components).every(object)
    );
  }
  if (!ENTITY_FIELDS.has(route[0])) return false;
  if (route[0] !== "components") {
    if (route.length !== 1) return false;
    switch (route[0]) {
      case "name":
        return typeof old === "string" && typeof next === "string";
      case "enabled":
        return typeof old === "boolean" && typeof next === "boolean";
      case "parent":
        return (
          (old == null || boundedName(old)) &&
          (next === null || boundedName(next))
        );
    }
  }
  if (route.length < 2) return false;
  if (axisRoute(route.slice(0, -1)) && typeof route.at(-1) === "number")
    return (
      route.length === 4 &&
      [0, 1, 2].includes(route[3]) &&
      typeof old === "number" &&
      typeof next === "number" &&
      Math.abs(next) < 1_000_000 &&
      route.slice(0, -1).every(key)
    );
  if (!route.every(key)) return false;
  if (route.length === 2)
    return (
      (old === undefined || object(old)) && (next === undefined || object(next))
    );
  return (
    old == null ||
    next == null ||
    (typeof old === typeof next && Array.isArray(old) === Array.isArray(next))
  );
}

function readChanges(changes) {
  if (
    !Array.isArray(changes) ||
    !changes.length ||
    changes.length > MAX_CHANGES ||
    encoder.encode(JSON.stringify(changes)).length > MAX_PATCH_BYTES
  )
    return null;
  const checked = [];
  try {
    for (const change of changes) {
      if (
        !change ||
        !validChange(change) ||
        checked.some((previous) => routesOverlap(previous, change))
      )
        return null;
      const { entity, route, before, after } = change;
      checked.push({ entity, route, before, after });
    }
  } catch {
    return null;
  }
  return checked;
}

function locate(entity, route) {
  let target = entity;
  for (const part of route.slice(0, -1)) {
    if (!target || !Object.hasOwn(target, part)) return null;
    target = target[part];
  }
  return target && typeof target === "object"
    ? { target, field: route.at(-1) }
    : null;
}

function currentValue(value, change) {
  const entity = value.entities.find(({ id }) => id === change.entity);
  if (!change.route.length) return encodeValue(entity);
  const existing = locate(entity, change.route);
  return existing && Object.hasOwn(existing.target, existing.field)
    ? encodeValue(existing.target[existing.field])
    : null;
}

function applyChanges(value, changes) {
  const next = clone(value);
  for (const change of changes) {
    const { entity, route, before, after } = change;
    const index = next.entities.findIndex(({ id }) => id === entity);
    if (currentValue(next, change) !== before) return null;
    const replacement = decodeValue(after);
    if (!route.length) {
      if (replacement === undefined) next.entities.splice(index, 1);
      else next.entities.push(replacement);
      continue;
    }
    const destination = locate(next.entities[index], route);
    if (!destination) return null;
    const { target, field } = destination;
    if (replacement === undefined) delete target[field];
    else target[field] = replacement;
  }
  return resembles(next) ? next : null;
}

function rebaseChanges(current, changes) {
  const rebased = [];
  for (const change of changes) {
    if (
      !change.route.length ||
      change.route[0] === "parent" ||
      change.before === null ||
      change.after === null
    )
      return null;
    const before = currentValue(current, change);
    if (before === null) return null;
    if (before !== change.after) rebased.push({ ...change, before });
  }
  return rebased.length ? readChanges(rebased) : [];
}

export class SessionSceneHost {
  #documents = new Map();

  constructor({ read, commit, send, locked, owns, allows }) {
    Object.assign(this, { read, commit, send, locked, owns, allows });
  }

  receive(author, message) {
    if (!isSharedScenePath(message.path)) return;
    if (message.type === "edit.scene.open") this.#open(author, message);
    if (message.type === "edit.scene.submit") this.#submit(author, message);
  }

  disconnect(peer) {
    for (const entry of this.#documents.values()) entry.viewers.delete(peer);
  }

  forgetUnshared() {
    for (const path of this.#documents.keys())
      if (!this.allows(path)) this.#documents.delete(path);
  }

  #open(author, { path, request }) {
    if (!uuid(request)) return;
    if (!this.allows(path)) {
      this.send(author, { type: "edit.scene.unavailable", path, request });
      return;
    }
    let document = this.#documents.get(path);
    if (!document) {
      const current = this.read(path);
      if (resembles(current))
        document = {
          id: crypto.randomUUID(),
          value: current,
          revision: 0,
          history: [],
          viewers: new Set(),
        };
      if (document) this.#documents.set(path, document);
    }
    const data = document && encode(stringifySceneValue(document.value));
    if (!data || data.length > MAX_STATE_LENGTH) {
      this.send(author, { type: "edit.scene.unavailable", path, request });
      return;
    }
    document.viewers.add(author);
    const count = Math.ceil(data.length / CHUNK);
    this.send(author, {
      type: "edit.scene.state",
      path,
      request,
      document: document.id,
      revision: document.revision,
      count,
      own: document.history
        .filter((entry) => entry.author === author)
        .map(({ request, revision }) => ({ request, revision })),
    });
    for (let index = 0; index < count; index++)
      this.send(author, {
        type: "edit.scene.chunk",
        path,
        request,
        index,
        data: data.slice(index * CHUNK, (index + 1) * CHUNK),
      });
  }

  #submit(
    author,
    { path, request, document: identity, base, changes, lease, review },
  ) {
    const document = this.#documents.get(path);
    if (!uuid(request)) return;
    const reject = (reason) =>
      this.send(author, {
        type: "edit.scene.rejected",
        path,
        document: identity,
        request,
        reason,
      });
    if (!document || !this.allows(path)) {
      reject("changed");
      return;
    }
    if (!document.viewers.has(author)) return;
    const checked = readChanges(changes);
    const previous = document.history.find(
      (entry) => entry.request === request,
    );
    if (previous) {
      if (previous.author === author && equal(previous.changes, checked))
        this.send(author, previous);
      else reject("invalid");
      return;
    }
    if (
      !checked ||
      identity !== document.id ||
      !uint(base) ||
      base > document.revision
    ) {
      reject("changed");
      return;
    }
    if (
      lease
        ? !this.owns(author, lease.request, lease.generation, [path])
        : this.locked(path)
    ) {
      reject("leased");
      return;
    }
    if (
      ((lease || review === true) && base !== document.revision) ||
      base < document.revision - document.history.length ||
      document.history.some(
        (entry) =>
          entry.revision > base &&
          entry.author !== author &&
          entry.changes.some((a) => checked.some((b) => routesOverlap(a, b))),
      )
    ) {
      reject("changed");
      return;
    }
    const value = applyChanges(document.value, checked);
    if (!value || !this.commit({ path, before: document.value, value })) {
      reject("changed");
      return;
    }
    document.value = value;
    const update = {
      type: "edit.scene.accepted",
      path,
      document: document.id,
      request,
      revision: ++document.revision,
      author,
      changes: checked,
    };
    document.history.push(update);
    if (document.history.length > MAX_OPERATIONS) document.history.shift();
    for (const peer of document.viewers) this.send(peer, update);
  }
}

export class SessionSceneClient {
  #documents = new Map();
  #agentOperations = new Map();
  #interrupted = [];

  constructor({ author, send, changed, locked, commit }) {
    Object.assign(this, { author, send, changed, locked, commit });
  }

  get pendingText() {
    const pending = Array.from(this.#documents.values(), (doc) =>
      this.#draft(doc),
    );
    return [...this.#interrupted, ...pending.filter(Boolean)];
  }

  #draft(doc) {
    if (!doc.pending.length) return null;
    const changes = doc.pending.map((patch) => patch.changes);
    return { path: doc.path, text: stringifySceneValue(changes, 2) };
  }

  open(path) {
    if (!isSharedScenePath(path) || this.#documents.has(path)) return;
    const document = {
      path,
      revision: 0,
      current: null,
      shown: null,
      pending: [],
      updates: new Map(),
      undo: [],
      redo: [],
      gap: null,
      waiters: new Set(),
    };
    this.#documents.set(path, document);
    this.#request(document);
  }

  document(path) {
    const doc = this.#documents.get(path);
    if (!doc) return null;
    const patch = doc.conflict && doc.pending[0];
    const fields = patch?.changes.map((change) => {
      const onAxis = axisRoute(change.route.slice(0, -1));
      const entity = doc.current.entities.find(
        ({ id }) => id === change.entity,
      );
      return {
        key: stringifySceneValue([change.entity, change.route]),
        entity: entity?.name ?? change.entity,
        component: change.route[0] === "components" ? change.route[1] : null,
        field: onAxis ? change.route[2] : (change.route.at(-1) ?? ""),
        axis: onAxis ? ["X", "Y", "Z"][change.route[3]] : null,
        current: currentValue(doc.current, change),
        proposed: change.after,
      };
    });
    return {
      ready: !!doc.current && !doc.loading && !doc.unavailable,
      unavailable: doc.unavailable,
      accepted: doc.current,
      revision: doc.revision,
      value: doc.shown,
      undo: doc.undo.length > 0,
      redo: doc.redo.length > 0,
      conflict: patch && {
        reason: doc.conflict,
        fields,
        canApply:
          patch.kind === "edit" && !!rebaseChanges(doc.current, patch.changes),
      },
    };
  }

  edit(path, mutate) {
    const doc = this.#documents.get(path);
    if (!this.#canEdit(doc)) return false;
    const next = clone(doc.shown);
    mutate(next);
    const changes = sceneDiff(doc.shown, next);
    if (!changes) return false;
    if (!changes.length) return true;
    return this.#queue(doc, { kind: "edit", changes, base: doc.revision });
  }

  history(path, undo) {
    const doc = this.#documents.get(path);
    if (!this.#canEdit(doc) || doc.pending.length) return false;
    const entry = (undo ? doc.undo : doc.redo).at(-1);
    if (!entry) return false;
    const changes = undo
      ? entry.changes.map(({ before, after, ...rest }) => ({
          ...rest,
          before: after,
          after: before,
        }))
      : entry.changes;
    return this.#queue(doc, {
      kind: undo ? "undo" : "redo",
      changes,
      base: entry.revision,
    });
  }

  async refresh(path, signal) {
    signal?.throwIfAborted();
    if (!isSharedScenePath(path)) return null;
    const existing = this.#documents.get(path);
    if (existing) {
      if (existing.loading) await this.#waitForState(existing, signal);
      signal?.throwIfAborted();
      if (this.#documents.get(path) !== existing) return null;
      this.#request(existing);
    } else this.open(path);
    return this.#waitForState(this.#documents.get(path), signal);
  }

  #waitForState(doc, signal) {
    if (!doc.loading) return Promise.resolve(this.document(doc.path));
    return new Promise((resolve, reject) => {
      const wake = () => {
        cleanup();
        resolve(this.document(doc.path));
      };
      const cancel = () => {
        cleanup();
        reject(signal.reason);
      };
      const deadline = setTimeout(wake, 20_000);
      const cleanup = () => {
        clearTimeout(deadline);
        doc.waiters.delete(wake);
        signal?.removeEventListener("abort", cancel);
      };
      doc.waiters.add(wake);
      signal?.addEventListener("abort", cancel, { once: true });
    });
  }

  async submitAgent(path, revision, grant, mutate) {
    const { request: leaseRequest, generation, signal, assertHeld } = grant;
    signal?.throwIfAborted();
    const doc = this.#documents.get(path);
    if (!doc?.current || doc.loading || doc.revision !== revision) return false;
    const next = clone(doc.current);
    mutate(next);
    const changes = sceneDiff(doc.current, next);
    if (!changes) return false;
    if (!changes.length) return true;
    const request = crypto.randomUUID();
    assertHeld();
    return new Promise((resolve, reject) => {
      const complete = (accepted) => {
        cleanup();
        resolve(accepted);
      };
      const cancel = () => {
        cleanup();
        reject(signal.reason);
      };
      const deadline = setTimeout(() => complete(false), 20_000);
      const cleanup = () => {
        clearTimeout(deadline);
        this.#agentOperations.delete(request);
        signal?.removeEventListener("abort", cancel);
      };
      this.#agentOperations.set(request, complete);
      signal?.addEventListener("abort", cancel, { once: true });
      this.send({
        type: "edit.scene.submit",
        path,
        document: doc.id,
        request,
        changes,
        base: revision,
        lease: { request: leaseRequest, generation },
      });
    });
  }

  resolve(path, revision, apply) {
    const doc = this.#documents.get(path);
    if (
      !doc?.conflict ||
      doc.revision !== revision ||
      doc.loading ||
      this.locked(path)
    )
      return false;
    const patch = doc.pending[0];
    if (apply && patch.kind !== "edit") return false;
    const changes = apply ? rebaseChanges(doc.current, patch.changes) : [];
    if (!changes) return false;
    doc.pending.shift();
    doc.conflict = null;
    if (changes.length)
      doc.pending.unshift({
        request: crypto.randomUUID(),
        kind: "edit",
        changes,
        base: revision,
        review: true,
      });
    this.#refreshProjection(doc);
    return true;
  }

  receive(message) {
    const doc = this.#documents.get(message.path);
    if (!doc) return;
    const state = doc.loading;
    switch (message.type) {
      case "edit.scene.state":
        if (
          state?.request !== message.request ||
          !uuid(message.document) ||
          !uint(message.revision) ||
          !uint(message.count) ||
          message.count < 1 ||
          message.count > MAX_STATE_CHUNKS
        )
          return;
        state.header = message;
        this.#finish(doc);
        return;
      case "edit.scene.chunk":
        if (
          state?.request !== message.request ||
          !uint(message.index) ||
          message.index >= MAX_STATE_CHUNKS ||
          typeof message.data !== "string" ||
          message.data.length > CHUNK
        )
          return;
        state.chunks.set(message.index, message.data);
        this.#finish(doc);
        return;
      case "edit.scene.unavailable":
        if (state?.request === message.request) {
          doc.loading = null;
          doc.unavailable = true;
          for (const wake of doc.waiters) wake();
          this.changed();
        }
        return;
      case "edit.scene.accepted":
        if (
          !uuid(message.document) ||
          !uint(message.revision) ||
          message.revision <= doc.revision ||
          doc.updates.size >= MAX_OPERATIONS
        )
          return;
        doc.updates.set(message.revision, message);
        this.#apply(doc);
        return;
      case "edit.scene.rejected":
        if (
          doc.id === message.document &&
          this.#agentOperations.has(message.request)
        ) {
          this.#agentOperations.get(message.request)(false);
          return;
        }
        if (
          doc.id === message.document &&
          doc.pending[0]?.request === message.request
        ) {
          doc.conflict = ["changed", "leased"].includes(message.reason)
            ? message.reason
            : "changed";
          this.#refreshProjection(doc);
        }
    }
  }

  locksChanged() {
    for (const doc of this.#documents.values())
      if (!this.locked(doc.path) && !doc.conflict) this.#sendNext(doc);
  }

  close() {
    this.forgetPaths(this.#documents.keys());
    for (const complete of this.#agentOperations.values()) complete(false);
  }

  forgetPaths(paths) {
    for (const path of paths) {
      const doc = this.#documents.get(path);
      if (!doc) continue;
      const draft = this.#draft(doc);
      if (draft) this.#interrupted.push(draft);
      this.#documents.delete(path);
      clearTimeout(doc.gap);
      for (const wake of doc.waiters) wake();
    }
  }

  #request(doc) {
    if (doc.loading) return;
    doc.unavailable = false;
    doc.loading = { request: crypto.randomUUID(), chunks: new Map() };
    this.send({
      type: "edit.scene.open",
      path: doc.path,
      request: doc.loading.request,
    });
  }

  #canEdit(doc) {
    return (
      doc?.current &&
      !doc.loading &&
      !doc.unavailable &&
      !doc.conflict &&
      !this.locked(doc.path) &&
      doc.pending.length < MAX_QUEUED
    );
  }

  #queue(doc, patch) {
    doc.pending.push({ request: crypto.randomUUID(), ...patch });
    this.#refreshProjection(doc);
    return true;
  }

  #sendNext(doc) {
    const patch = doc.pending[0];
    if (
      !patch ||
      patch.sent ||
      doc.loading ||
      doc.conflict ||
      this.locked(doc.path)
    )
      return;
    const { request, changes, base, review } = patch;
    patch.sent = true;
    this.send({
      type: "edit.scene.submit",
      path: doc.path,
      document: doc.id,
      request,
      changes,
      base,
      ...(review && { review: true }),
    });
  }

  #refreshProjection(doc) {
    let value = doc.current;
    if (!doc.conflict) {
      for (const patch of doc.pending) {
        const next = applyChanges(value, patch.changes);
        if (!next) break;
        value = next;
      }
    }
    doc.shown = value;
    this.#sendNext(doc);
    this.changed();
  }

  #finish(doc) {
    const { header, chunks } = doc.loading;
    if (!header || chunks.size < header.count) return;
    const pieces = [];
    for (let index = 0; index < header.count; index++) {
      if (!chunks.has(index)) return;
      pieces.push(chunks.get(index));
    }
    try {
      const data = pieces.join("");
      if (data.length > MAX_STATE_LENGTH) throw new Error("invalid scene size");
      const value = parseSceneValue(decode(data));
      if (!resembles(value) || !this.commit(doc.path, value))
        throw new Error("invalid scene");
      if (Array.isArray(header.own) && header.own.length <= MAX_OPERATIONS)
        for (const entry of header.own)
          if (
            uuid(entry?.request) &&
            uint(entry.revision) &&
            entry.revision <= header.revision
          )
            this.#acceptOwnAction(doc, entry.request, entry.revision);
      if (doc.current && doc.pending.length) doc.conflict ??= "changed";
      doc.current = value;
      doc.id = header.document;
      doc.revision = header.revision;
      doc.loading = null;
      this.#apply(doc);
    } catch {
      doc.loading = null;
      doc.unavailable = true;
      this.changed();
    }
    for (const wake of doc.waiters) wake();
  }

  #acceptOwnAction(doc, request, revision) {
    this.#agentOperations.get(request)?.(true);
    const patch = doc.pending[0];
    if (patch?.request !== request) return;
    doc.pending.shift();
    if (patch.kind === "undo") {
      const action = doc.undo.pop();
      doc.redo.push({ ...action, revision });
    } else {
      if (patch.kind === "redo") doc.redo.pop();
      else doc.redo = [];
      doc.undo.push({ changes: patch.changes, revision });
      if (doc.undo.length > MAX_OPERATIONS) doc.undo.shift();
    }
  }

  #apply(doc) {
    if (!doc.current || doc.loading) return;
    for (const [revision, update] of doc.updates)
      if (revision <= doc.revision || update.document !== doc.id)
        doc.updates.delete(revision);
    while (doc.updates.has(doc.revision + 1)) {
      const { changes, author, request, revision } = doc.updates.get(
        doc.revision + 1,
      );
      doc.updates.delete(revision);
      const checked = readChanges(changes);
      const value = checked && applyChanges(doc.current, checked);
      if (!value || !this.commit(doc.path, value)) {
        this.#request(doc);
        this.changed();
        return;
      }
      doc.current = value;
      doc.revision = revision;
      if (author === this.author) this.#acceptOwnAction(doc, request, revision);
    }
    clearTimeout(doc.gap);
    doc.gap = doc.updates.size
      ? setTimeout(() => {
          this.#request(doc);
          this.changed();
        }, 300)
      : null;
    this.#refreshProjection(doc);
  }
}
