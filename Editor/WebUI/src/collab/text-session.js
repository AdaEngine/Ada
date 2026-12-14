// Live text replication within a negotiated editor session. Saved file
// revisions remain independent so publishing a snapshot cannot roll back text.
import { validPath } from "../documents.js";
import { SharedText } from "./shared-text.js";

const STATE_LIMIT = 16 * 1024 * 1024;
const CHUNK_UNITS = 20 * 1024;
const MAX_CHUNKS = Math.ceil(STATE_LIMIT / (CHUNK_UNITS - 1));
const CARET_INTERVAL = 67;
const MAX_CARET_ANCHOR = 64;
const MAX_CARET_PEERS = 8;
const MAX_CARET_SEQUENCE = 0x7fff_ffff;
const MAX_PENDING = 128;
const MAX_BACKLOG = 256;
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const isUUID = (id) => typeof id === "string" && UUID.test(id);
const authorKey = (author) => (isUUID(author) ? author.toLowerCase() : author);
export const isSharedTextPath = (path) =>
  validPath(path) &&
  /\.(ada|md|txt)$/i.test(path) &&
  !/^docs\/attachments(?:\/|$)/i.test(path);

const normalized = (text) => text.replace(/\r\n?/g, "\n");
const isLowSurrogate = (unit) => unit >= 0xdc00 && unit <= 0xdfff;
const isCaretAnchor = (anchor) =>
  anchor === null ||
  (typeof anchor === "string" && anchor.length <= MAX_CARET_ANCHOR);

function readCaret({ document, sequence, caret }) {
  if (
    !isUUID(document) ||
    !Number.isSafeInteger(sequence) ||
    sequence < 1 ||
    sequence > MAX_CARET_SEQUENCE
  )
    return null;
  if (caret === null) return { document, sequence, caret };
  const { anchor, head } = caret ?? {};
  return isCaretAnchor(anchor) && isCaretAnchor(head)
    ? { document, sequence, caret: { anchor, head } }
    : null;
}

function resolveCaret(replica, caret) {
  if (!replica || !caret) return null;
  const anchor = replica.offsetOfAnchor(caret.anchor);
  const head = replica.offsetOfAnchor(caret.head);
  return anchor !== null && head !== null ? { anchor, head } : null;
}

export function mapTextSelection(previous, current, selection) {
  const before = previous?.editingProjection;
  const after = current?.editingProjection;
  if (
    !previous?.identity ||
    previous.identity !== current?.identity ||
    !before ||
    !after
  )
    return null;
  return resolveCaret(after, {
    anchor: before.anchorAt(selection.anchor),
    head: before.anchorAt(selection.head),
  });
}

function stateChunks(body) {
  const chunks = [];
  let start = 0;
  while (start < body.length) {
    let end = Math.min(start + CHUNK_UNITS, body.length);
    // Each frame is valid Unicode on its own for native JSON decoding.
    if (isLowSurrogate(body.charCodeAt(end))) end--;
    chunks.push(body.slice(start, end));
    start = end;
  }
  return chunks;
}

// CodeMirror offsets are UTF-16. Keep unaffected anchors and never split a scalar.
export function textChanges(before, after) {
  if (before === after) return [];
  let from = 0;
  let to = before.length;
  let end = after.length;
  while (from < to && from < end && before[from] === after[from]) from++;
  if (
    isLowSurrogate(before.charCodeAt(from)) ||
    isLowSurrogate(after.charCodeAt(from))
  )
    from--;
  while (to > from && end > from && before[to - 1] === after[end - 1]) {
    to--;
    end--;
  }
  if (isLowSurrogate(before.charCodeAt(to))) {
    to++;
    end++;
  }
  return [{ from, to, insert: after.slice(from, end) }];
}

function lineEndingStyle(raw, replica) {
  const preferred = raw.match(/\r\n|\r|\n/)?.[0] ?? "\n";
  const original = new Map();
  if (raw.includes("\r")) {
    const endings = Array.from(
      raw.matchAll(/\r\n|\r|\n/g),
      (match) => match[0],
    );
    for (const [index, match] of Array.from(
      replica.text.matchAll(/\n/g),
    ).entries())
      original.set(replica.anchorAt(match.index + 1), endings[index]);
  }
  return { original, preferred };
}

function workspaceText(replica, text, { original, preferred }) {
  if (!original.size && preferred === "\n") return text;
  const parts = [];
  let start = 0;
  let previousEnding = "";
  for (const ending of text.matchAll(/\n/g)) {
    const offset = ending.index + 1;
    const contents = text.slice(start, ending.index);
    let style = original.get(replica.anchorAt(offset)) ?? preferred;
    if (!contents && previousEnding === "\r" && style === "\n") style = "\r\n";
    parts.push(contents, style);
    previousEnding = style;
    start = offset;
  }
  parts.push(text.slice(start));
  return parts.join("");
}

function buildReplica(baseline, changes) {
  const replica = new SharedText(baseline);
  for (const { operation, author } of changes)
    if (!replica.apply(operation, authorKey(author))) return null;
  return replica;
}

export class SessionTextHost {
  #documents = new Map();
  #carets = new Map();

  constructor({ read, commit, send, locked, owns, allows }) {
    this.read = read;
    this.commit = commit;
    this.send = send;
    this.locked = locked;
    this.owns = owns;
    this.allows = allows;
  }

  receive(author, message) {
    if (!isSharedTextPath(message.path)) return;
    if (message.type === "edit.text.open") this.#open(author, message);
    else if (message.type === "edit.text.submit") this.#submit(author, message);
    else if (message.type === "edit.text.cursor")
      this.#updateCaret(author, message);
  }

  disconnect(peer) {
    for (const document of this.#documents.values())
      document.viewers.delete(peer);
    const previous = this.#carets.get(peer);
    this.#carets.delete(peer);
    if (previous?.caret) {
      this.#forwardCaret({
        ...previous,
        sequence: previous.sequence + 1,
        caret: null,
      });
    }
  }

  forgetUnshared() {
    for (const path of this.#documents.keys())
      if (!this.allows(path)) this.#documents.delete(path);
    for (const [peer, caret] of this.#carets)
      if (!this.allows(caret.path)) this.#carets.delete(peer);
  }

  #updateCaret(author, message) {
    const { path } = message;
    const document = this.#documents.get(path);
    const next = readCaret(message);
    const previous = this.#carets.get(author);
    if (
      !document?.viewers.has(author) ||
      !next ||
      next.document !== document.id ||
      next.sequence === MAX_CARET_SEQUENCE ||
      (previous?.sequence ?? 0) >= next.sequence ||
      (next.caret && !resolveCaret(document.replica, next.caret))
    )
      return;

    if (previous?.caret && previous.path !== path)
      this.#forwardCaret({ ...previous, sequence: next.sequence, caret: null });
    const update = { type: "edit.text.cursor", path, from: author, ...next };
    this.#carets.set(author, update);
    this.#forwardCaret(update);
  }

  #forwardCaret(update) {
    const document = this.#documents.get(update.path);
    if (!document) return;
    for (const peer of document.viewers)
      if (peer !== update.from) this.send(peer, update);
  }

  #open(author, { path, request }) {
    if (!isUUID(request)) return;
    if (!this.allows(path)) {
      this.send(author, { type: "edit.text.unavailable", path, request });
      return;
    }
    let document = this.#documents.get(path);
    if (!document) {
      const current = this.read(path);
      if (typeof current !== "string" || current.length > STATE_LIMIT / 2) {
        this.send(author, { type: "edit.text.unavailable", path, request });
        return;
      }
      const baseline = normalized(current);
      const replica = new SharedText(baseline);
      document = {
        id: crypto.randomUUID(),
        baseline,
        replica,
        entries: [],
        byOperation: new Map(),
        clock: 0,
        viewers: new Set(),
        budget: JSON.stringify(baseline).length + 64,
        workspaceText: current,
        lineEndingStyle: lineEndingStyle(current, replica),
      };
      this.#documents.set(path, document);
    }
    const body = JSON.stringify({
      baseline: document.baseline,
      entries: document.entries,
    });
    if (body.length > STATE_LIMIT) {
      this.send(author, { type: "edit.text.unavailable", path, request });
      return;
    }
    document.viewers.add(author);
    const chunks = stateChunks(body);
    this.send(author, {
      type: "edit.text.state",
      path,
      request,
      document: document.id,
      revision: document.entries.length,
      count: chunks.length,
    });
    for (const [index, data] of chunks.entries())
      this.send(author, {
        type: "edit.text.chunk",
        path,
        request,
        index,
        data,
      });
    for (const update of this.#carets.values())
      if (update.path === path && update.caret && update.from !== author)
        this.send(author, update);
  }

  #submit(author, { path, document: identity, operation, lease, base }) {
    const document = this.#documents.get(path);
    if (!isUUID(operation?.id)) return;
    const reject = (reason) =>
      this.send(author, {
        type: "edit.text.rejected",
        path,
        document: identity,
        operation: operation.id,
        reason,
      });
    if (!this.allows(path) || !document) {
      reject("changed");
      return;
    }
    if (!document.viewers.has(author)) return;
    if (identity !== document.id) {
      reject("changed");
      return;
    }
    const existing = document.byOperation.get(operation.id);
    if (existing) {
      if (
        existing.author === authorKey(author) &&
        JSON.stringify(existing.operation) === JSON.stringify(operation)
      )
        this.send(author, existing);
      else reject("invalid");
      return;
    }
    if (
      !Number.isSafeInteger(operation.clock) ||
      operation.clock > document.clock + 1
    ) {
      reject("invalid");
      return;
    }
    if ((base !== undefined || lease) && base !== document.entries.length) {
      reject("changed");
      return;
    }
    if (lease) {
      if (!this.owns(author, lease.request, lease.generation, [path])) {
        reject("released");
        return;
      }
    } else if (this.locked(path)) {
      reject("leased");
      return;
    }
    const size = JSON.stringify({ operation, author }).length + 1;
    if (document.budget + size > STATE_LIMIT) {
      reject("limit");
      return;
    }
    const before = document.workspaceText;
    let updated = before;
    if (
      !document.replica.apply(operation, authorKey(author), (text) => {
        updated = workspaceText(
          document.replica,
          text,
          document.lineEndingStyle,
        );
        return this.commit({ path, author, before, text: updated });
      })
    ) {
      reject("changed");
      return;
    }

    document.workspaceText = updated;
    document.budget += size;
    document.clock = Math.max(document.clock, operation.clock);
    const entry = { operation, author: authorKey(author) };
    document.entries.push(entry);
    const update = {
      type: "edit.text.accepted",
      path,
      document: identity,
      revision: document.entries.length,
      ...entry,
    };
    document.byOperation.set(operation.id, update);
    for (const peer of document.viewers) this.send(peer, update);
  }
}

function touches(change, other) {
  if (change.kind !== "change" || other.kind !== "change") return true;
  const contains = ({ run, start, count }, anchor) => {
    const split = anchor?.lastIndexOf(":") ?? -1;
    if (split < 0 || anchor.slice(0, split) !== run) return false;
    const offset = Number(anchor.slice(split + 1));
    return offset >= start && offset < start + count;
  };
  return (
    change.removes.some(
      (range) =>
        other.removes.some(
          (next) =>
            range.run === next.run &&
            range.start < next.start + next.count &&
            next.start < range.start + range.count,
        ) || other.inserts.some(({ after }) => contains(range, after)),
    ) ||
    other.removes.some((range) =>
      change.inserts.some(({ after }) => contains(range, after)),
    )
  );
}

export class SessionTextClient {
  #documents = new Map();
  #agentOperations = new Map();
  #interrupted = [];

  get pendingText() {
    const pending = Array.from(this.#documents.values(), (document) =>
      this.#draft(document),
    ).filter(Boolean);
    return [...this.#interrupted, ...pending];
  }

  #draft(document) {
    const text =
      document.conflict?.proposed ??
      document.review?.text ??
      (document.pending.length ? document.optimistic?.text : undefined);
    return typeof text === "string" ? { path: document.path, text } : null;
  }
  #nextCaret = null;
  #sentCaret = "";
  #caretSequence = 0;
  #caretTimer = null;
  #lastCaretAt = -Infinity;

  constructor({ author, send, changed, locked }) {
    this.author = authorKey(author);
    this.send = send;
    this.changed = changed;
    this.locked = locked;
  }

  open(path) {
    if (!isSharedTextPath(path) || this.#documents.has(path)) return;
    const document = {
      path,
      state: null,
      baseline: null,
      current: null,
      optimistic: null,
      entries: [],
      pending: [],
      pendingAt: new Map(),
      updates: new Map(),
      gapTimer: null,
      inflight: null,
      conflict: null,
      review: null,
      resyncedForReplay: false,
      unavailable: false,
      waiters: new Set(),
      carets: new Map(),
      undo: [],
      redo: [],
    };
    this.#documents.set(path, document);
    this.#request(document);
  }

  document(path) {
    const document = this.#documents.get(path);
    if (!document) return null;
    const text = document.conflict
      ? document.current?.text
      : document.optimistic?.text;
    return {
      ready:
        !!document.current &&
        !document.state &&
        !document.unavailable &&
        !document.review,
      unavailable: document.unavailable,
      revision: document.entries.length,
      acceptedText: document.current?.text,
      identity: document.id,
      editingProjection: document.conflict
        ? null
        : document.optimistic?.captureEdits(),
      text,
      conflict: document.conflict,
    };
  }

  carets(path) {
    const document = this.#documents.get(path);
    if (!document?.current) return [];
    const replica = document.conflict ? document.current : document.optimistic;
    return Array.from(document.carets, ([peer, update]) => {
      const range =
        update.document === document.id
          ? resolveCaret(replica, update.caret)
          : null;
      return range ? { peer, ...range } : null;
    }).filter(Boolean);
  }

  pruneCarets(participants) {
    for (const document of this.#documents.values())
      for (const peer of document.carets.keys())
        if (!participants.has(peer)) document.carets.delete(peer);
  }

  setCaret(path, range) {
    if (range === null) {
      if (this.#nextCaret?.path !== path) return;
      this.#nextCaret = { ...this.#nextCaret, caret: null };
    } else {
      const document = this.#documents.get(path);
      if (!document?.current || document.state) return;
      const replica = document.conflict
        ? document.current
        : document.optimistic;
      const anchor = replica.anchorAt(range.anchor);
      const head = replica.anchorAt(range.head);
      if (anchor === undefined || head === undefined) return;
      this.#nextCaret = {
        path,
        document: document.id,
        caret: { anchor, head },
      };
    }
    this.#scheduleCaret();
  }

  #scheduleCaret() {
    if (!this.#nextCaret || this.#caretTimer !== null) return;
    const wait = this.#lastCaretAt + CARET_INTERVAL - performance.now();
    if (wait <= 0) this.#flushCaret();
    else {
      this.#caretTimer = setTimeout(() => {
        this.#caretTimer = null;
        this.#flushCaret();
      }, wait);
    }
  }

  #flushCaret() {
    const next = this.#nextCaret;
    const key = JSON.stringify(next);
    if (key === this.#sentCaret) return;
    const document = this.#documents.get(next.path);
    if (
      !document?.current ||
      document.id !== next.document ||
      (next.caret && !resolveCaret(document.current, next.caret))
    )
      // A local optimistic anchor becomes publishable after acknowledgement.
      return;
    this.#sentCaret = key;
    this.#lastCaretAt = performance.now();
    this.send({
      type: "edit.text.cursor",
      ...next,
      sequence: ++this.#caretSequence,
    });
  }

  #receiveCaret(document, message) {
    const { from } = message;
    const update = readCaret(message);
    const previous = document.carets.get(from);
    if (
      typeof from !== "string" ||
      !from.length ||
      from.length > 64 ||
      authorKey(from) === this.author ||
      !update ||
      (previous?.sequence ?? 0) >= update.sequence ||
      (!previous && document.carets.size >= MAX_CARET_PEERS)
    )
      return;
    document.carets.set(from, update);
    this.changed();
  }

  edit(path, changes, rendered) {
    const document = this.#documents.get(path);
    if (!document?.optimistic || document.conflict || document.review)
      return false;
    const current = document.optimistic.text;
    const projection =
      rendered?.identity === document.id &&
      rendered?.editingProjection?.text === rendered?.startingText
        ? rendered.editingProjection
        : undefined;
    const matches =
      rendered?.startingText === undefined ||
      rendered.startingText === current ||
      projection;
    const locked = this.locked(path);
    const writable = !document.state && document.pending.length < MAX_PENDING;
    const operation =
      writable && matches
        ? document.optimistic.makeChange(
            changes,
            crypto.randomUUID(),
            projection,
          )
        : null;
    if (
      operation &&
      (!locked || rendered) &&
      this.#enqueue(document, operation)
    ) {
      document.undo.push(operation.id);
      document.redo = [];
      if (locked) {
        this.#preserve(document, "leased");
        this.changed();
        return false;
      }
      return true;
    }
    if (
      typeof rendered?.proposed === "string" &&
      rendered.proposed !== current
    ) {
      document.conflict = {
        reason: "changed",
        from: document.entries.length,
        proposed: rendered.proposed,
      };
      this.changed();
    }
    return false;
  }

  history(path, undo) {
    const document = this.#documents.get(path);
    if (!this.#canSubmit(document)) return false;
    const source = undo ? document.undo : document.redo;
    const target = source.at(-1);
    if (!target) return false;
    const operation = document.optimistic.makeVisibility(
      target,
      !undo,
      crypto.randomUUID(),
    );
    if (!operation || !this.#enqueue(document, operation)) return false;
    source.pop();
    (undo ? document.redo : document.undo).push(target);
    return true;
  }

  async refresh(path, signal) {
    signal?.throwIfAborted();
    if (!isSharedTextPath(path)) return null;
    const existing = this.#documents.get(path);
    if (existing) this.#request(existing);
    else this.open(path);
    const document = this.#documents.get(path);
    if (!document.state) return this.document(path);
    return new Promise((resolve, reject) => {
      const wake = () => {
        cleanup();
        resolve(this.document(path));
      };
      const cancel = () => {
        cleanup();
        reject(signal.reason);
      };
      const deadline = setTimeout(wake, 20_000);
      const cleanup = () => {
        clearTimeout(deadline);
        document.waiters.delete(wake);
        signal?.removeEventListener("abort", cancel);
      };
      document.waiters.add(wake);
      signal?.addEventListener("abort", cancel, { once: true });
    });
  }

  async submitAgent(
    path,
    revision,
    replacement,
    { request, generation, signal },
  ) {
    signal?.throwIfAborted();
    const document = this.#documents.get(path);
    if (
      !document?.current ||
      document.state ||
      document.entries.length !== revision
    )
      return false;
    const changes = textChanges(document.current.text, normalized(replacement));
    if (!changes.length) return true;
    const operation = document.current.makeChange(changes, crypto.randomUUID());
    if (!operation) return false;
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
        this.#agentOperations.delete(operation.id);
        signal?.removeEventListener("abort", cancel);
      };
      this.#agentOperations.set(operation.id, complete);
      signal?.addEventListener("abort", cancel, { once: true });
      this.send({
        type: "edit.text.submit",
        path,
        document: document.id,
        operation,
        base: revision,
        lease: { request, generation },
      });
    });
  }

  rememberResolution(path, text) {
    const conflict = this.#documents.get(path)?.conflict;
    if (conflict && typeof text === "string" && text.length <= STATE_LIMIT)
      conflict.proposed = text;
  }

  resolve(path, revision, text) {
    const document = this.#documents.get(path);
    if (
      !document?.conflict ||
      document.entries.length !== revision ||
      !document.current ||
      document.state ||
      this.locked(path)
    )
      return false;
    const replica = buildReplica(document.baseline, document.entries);
    if (!replica) return false;
    const operation =
      typeof text === "string" && text !== replica.text
        ? replica.makeChange(
            textChanges(replica.text, text),
            crypto.randomUUID(),
          )
        : null;
    if (typeof text === "string" && text !== replica.text && !operation)
      return false;

    const discarded = new Set(document.pendingAt.keys());
    document.undo = document.undo.filter((id) => !discarded.has(id));
    document.redo = document.redo.filter((id) => !discarded.has(id));
    document.pending = [];
    document.pendingAt.clear();
    document.inflight = null;
    document.optimistic = replica;
    document.conflict = null;
    if (operation) {
      document.review = { id: operation.id, base: revision, text };
      if (this.#enqueue(document, operation)) document.undo.push(operation.id);
      else this.#retainReview(document);
    }
    this.changed();
    return true;
  }

  receive(message) {
    const document = this.#documents.get(message.path);
    if (!document) return;
    const state = document.state;
    switch (message.type) {
      case "edit.text.cursor":
        this.#receiveCaret(document, message);
        return;
      case "edit.text.state":
        if (
          !state ||
          message.request !== state.request ||
          !isUUID(message.document) ||
          !Number.isSafeInteger(message.revision) ||
          message.revision < 0 ||
          !Number.isSafeInteger(message.count) ||
          message.count < 1 ||
          message.count > MAX_CHUNKS
        )
          return;
        state.header = message;
        this.#finishState(document);
        return;
      case "edit.text.chunk":
        if (
          !state ||
          message.request !== state.request ||
          !Number.isSafeInteger(message.index) ||
          message.index < 0 ||
          message.index >= MAX_CHUNKS ||
          typeof message.data !== "string" ||
          message.data.length > CHUNK_UNITS
        )
          return;
        state.chunks.set(message.index, message.data);
        this.#finishState(document);
        return;
      case "edit.text.unavailable":
        if (state?.request === message.request) {
          document.state = null;
          document.unavailable = true;
          for (const wake of document.waiters) wake();
          this.changed();
        }
        return;
      case "edit.text.accepted":
        if (
          !isUUID(message.document) ||
          !Number.isSafeInteger(message.revision) ||
          message.revision <= document.entries.length ||
          document.updates.size >= MAX_BACKLOG
        )
          return;
        document.updates.set(message.revision, message);
        this.#applyUpdates(document);
        return;
      case "edit.text.rejected":
        if (
          message.document === document.id &&
          this.#agentOperations.has(message.operation)
        ) {
          this.#agentOperations.get(message.operation)(false);
          return;
        }
        if (
          message.document !== document.id ||
          !document.inflight ||
          message.operation !== document.inflight
        )
          return;
        document.inflight = null;
        if (document.review?.id === message.operation) {
          this.#retainReview(document);
          this.#request(document);
        } else this.#preserve(document, message.reason);
        this.locksChanged();
        this.changed();
    }
  }

  locksChanged() {
    for (const document of this.#documents.values()) {
      if (this.locked(document.path)) {
        document.resyncedForReplay = false;
        if (document.state) document.state.afterUnlock = false;
        continue;
      }
      if (!document.current || document.state) continue;
      const conflict = document.conflict;
      if (conflict?.reason === "leased") {
        if (!document.resyncedForReplay) {
          this.#request(document, true);
          continue;
        }
        const accepted = document.entries.slice(conflict.from);
        const overlap = accepted.some(({ operation }) =>
          document.pending.some((change) => touches(change, operation)),
        );
        if (overlap) {
          conflict.reason = "changed";
          this.changed();
          continue;
        }
        const replica = buildReplica(document.baseline, document.entries);
        if (
          !replica ||
          !document.pending.every((operation) =>
            replica.apply(operation, this.author),
          )
        ) {
          conflict.reason = "changed";
          this.changed();
          continue;
        }
        document.optimistic = replica;
        document.conflict = null;
        document.resyncedForReplay = false;
        this.changed();
      }
      if (!document.conflict) this.#sendNext(document);
    }
  }

  close() {
    clearTimeout(this.#caretTimer);
    this.#caretTimer = null;
    this.#nextCaret = null;
    this.forgetPaths(this.#documents.keys());
    for (const complete of this.#agentOperations.values()) complete(false);
  }

  forgetPaths(paths) {
    for (const path of paths) {
      const document = this.#documents.get(path);
      if (!document) continue;
      const draft = this.#draft(document);
      if (draft) this.#interrupted.push(draft);
      if (this.#nextCaret?.path === path) this.#nextCaret = null;
      this.#documents.delete(path);
      clearTimeout(document.gapTimer);
      for (const wake of document.waiters) wake();
    }
  }

  #request(document, afterUnlock = false) {
    if (document.state) return;
    const request = crypto.randomUUID();
    document.unavailable = false;
    document.state = { request, header: null, chunks: new Map(), afterUnlock };
    this.send({ type: "edit.text.open", path: document.path, request });
  }

  #canSubmit(document) {
    return (
      document?.current &&
      !document.state &&
      !document.conflict &&
      !document.review &&
      document.pending.length < MAX_PENDING &&
      !this.locked(document.path)
    );
  }

  #enqueue(document, operation) {
    if (!document.optimistic.apply(operation, this.author)) return false;
    document.pending.push(operation);
    document.pendingAt.set(operation.id, document.entries.length);
    this.#sendNext(document);
    this.changed();
    return true;
  }

  #sendNext(document) {
    const operation = document.pending[0];
    if (
      !operation ||
      document.inflight ||
      document.state ||
      this.locked(document.path) ||
      document.conflict
    )
      return;
    document.inflight = operation.id;
    const review =
      document.review?.id === operation.id ? document.review : null;
    this.send({
      type: "edit.text.submit",
      path: document.path,
      document: document.id,
      operation,
      ...(review ? { base: review.base } : {}),
    });
  }

  #retainReview(document) {
    const review = document.review;
    if (!review) return;
    document.conflict = {
      reason: "changed",
      from: review.base,
      proposed: review.text,
    };
    document.pending = document.pending.filter(
      (operation) => operation.id !== review.id,
    );
    document.undo = document.undo.filter((id) => id !== review.id);
    document.pendingAt.delete(review.id);
    document.review = null;
  }

  #preserve(document, reason) {
    document.conflict ??= {
      reason,
      from:
        document.pendingAt.get(document.pending[0]?.id) ??
        document.entries.length,
      proposed: document.optimistic.text,
    };
  }

  #finishState(document) {
    const { header, chunks, afterUnlock } = document.state;
    if (!header || chunks.size < header.count) return;
    const parts = [];
    for (let index = 0; index < header.count; index++) {
      const part = chunks.get(index);
      if (part === undefined) return;
      parts.push(part);
    }
    try {
      const { baseline, entries } = JSON.parse(parts.join(""));
      if (
        typeof baseline !== "string" ||
        !Array.isArray(entries) ||
        header.revision !== entries.length
      )
        throw new Error("invalid text state");
      const current = buildReplica(baseline, entries);
      const optimistic = buildReplica(baseline, entries);
      if (!current || !optimistic) throw new Error("invalid text operations");

      if (document.pending.length) {
        const known = new Set(entries.map(({ operation }) => operation.id));
        if (document.review) {
          if (known.has(document.review.id)) document.review = null;
          else this.#retainReview(document);
        }
        document.pending = document.pending.filter(
          (operation) => !known.has(operation.id),
        );
        document.inflight = null;
        for (const id of known) document.pendingAt.delete(id);
        if (document.pending.length) this.#preserve(document, "changed");
        else if (document.conflict?.reason === "leased")
          document.conflict = null;
      }
      document.id = header.document;
      document.baseline = baseline;
      document.entries = entries;
      document.current = current;
      document.optimistic = optimistic;
      document.state = null;
      document.resyncedForReplay = afterUnlock && !this.locked(document.path);
      this.#applyUpdates(document);
      this.locksChanged();
    } catch {
      document.state = null;
      document.unavailable = true;
    }
    for (const wake of document.waiters) wake();
    this.changed();
  }

  #applyUpdates(document) {
    if (!document.current || document.state) return;
    for (const [revision, update] of document.updates) {
      if (
        revision <= document.entries.length ||
        update.document !== document.id
      )
        document.updates.delete(revision);
    }
    while (document.updates.has(document.entries.length + 1)) {
      const revision = document.entries.length + 1;
      const { operation, author: peer } = document.updates.get(revision);
      const author = authorKey(peer);
      document.updates.delete(revision);
      if (!document.current.apply(operation, author)) {
        this.#request(document);
        return;
      }
      if (!document.conflict && !document.optimistic.apply(operation, author))
        this.#preserve(document, "changed");
      document.entries.push({ operation, author });
      if (author === this.author)
        this.#agentOperations.get(operation.id)?.(true);
      if (document.inflight === operation.id && author === this.author) {
        document.inflight = null;
        document.pendingAt.delete(operation.id);
        document.pending.shift();
        if (document.review?.id === operation.id) document.review = null;
      }
    }
    clearTimeout(document.gapTimer);
    document.gapTimer = document.updates.size
      ? setTimeout(() => this.#request(document), 300)
      : null;
    this.#sendNext(document);
    this.#scheduleCaret();
    this.changed();
  }
}
