// A replicated growable array of Unicode scalars. Each insertion is an
// implicit chain, so a baseline file or a large paste uses one run.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const RUN = /^(.*)\.(0|[1-9][0-9]*)$/;
const ATOM = /^(.*):(0|[1-9][0-9]*)$/;
const LONE_SURROGATE = /[\ud800-\udfff]/u;
const HIGH_SURROGATE = /[\ud800-\udbff]/;
const MAX_INSERTS = 256;
const MAX_REMOVALS = 4096;
const MAX_OPERATION_BYTES = 96 * 1024;
const encoder = new TextEncoder();

const isUUID = (id) => typeof id === "string" && UUID.test(id);
const uint = (value) => Number.isSafeInteger(value) && value >= 0;
const isText = (text) => typeof text === "string" && !LONE_SURROGATE.test(text);

function runID(id) {
  if (id === "base") return id;
  const match = typeof id === "string" && RUN.exec(id);
  if (!match || !isUUID(match[1]) || Number(match[2]) >= MAX_INSERTS)
    return null;
  return id.toLowerCase();
}

function atomID(id) {
  const match = typeof id === "string" && ATOM.exec(id);
  if (!match || !runID(match[1]) || !uint(Number(match[2]))) return null;
  return id.toLowerCase();
}

function compareRank(leftClock, leftID, rightClock, rightID) {
  if (leftClock !== rightClock) return leftClock < rightClock ? -1 : 1;
  return leftID === rightID ? 0 : leftID < rightID ? -1 : 1;
}

function compareRuns(left, right) {
  return (
    compareRank(right.clock, right.creator, left.clock, left.creator) ||
    left.ordinal - right.ordinal
  );
}

function makeRun(id, creator, clock, ordinal, text, origin) {
  // BMP text (including combining scalars) maps UTF-16 indices directly.
  let offsets = null;
  if (HIGH_SURROGATE.test(text)) {
    offsets = [];
    let offset = 0;
    for (const scalar of text) {
      offsets.push(offset);
      offset += scalar.length;
    }
    offsets.push(offset);
  }
  return {
    id,
    creator,
    clock,
    ordinal,
    text,
    origin,
    offsets,
    length: offsets ? offsets.length - 1 : text.length,
    children: new Map(),
    removals: [],
  };
}

function utf16Offset(run, scalarIndex) {
  return run.offsets?.[scalarIndex] ?? scalarIndex;
}

function scalarOffset(run, utf16Index) {
  if (!run.offsets) return utf16Index;
  let start = 0;
  let end = run.offsets.length;
  while (start < end) {
    const middle = Math.floor((start + end) / 2);
    if (run.offsets[middle] < utf16Index) start = middle + 1;
    else end = middle;
  }
  return start;
}

function spanScalarOffset(span, offset) {
  return scalarOffset(
    span.run,
    utf16Offset(span.run, span.start) + offset - span.from,
  );
}

function spanAt(spans, offset, boundary = "to") {
  let start = 0;
  let end = spans.length;
  while (start < end) {
    const middle = Math.floor((start + end) / 2);
    if (spans[middle][boundary] <= offset) start = middle + 1;
    else end = middle;
  }
  return start;
}

function validChange(operation, header) {
  const { inserts, removes } = operation;
  if (
    !Array.isArray(inserts) ||
    !Array.isArray(removes) ||
    inserts.length > MAX_INSERTS ||
    removes.length > MAX_REMOVALS ||
    inserts.length + removes.length === 0
  )
    return null;

  const canonicalInserts = [];
  let insertedLength = 0;
  for (const insert of inserts) {
    if (!insert || !isText(insert.text) || !insert.text.length) return null;
    insertedLength += insert.text.length;
    if (insertedLength > MAX_OPERATION_BYTES) return null;
    const after = insert.after === null ? null : atomID(insert.after);
    if (after === null && insert.after !== null) return null;
    canonicalInserts.push({ after, text: insert.text });
  }

  const canonicalRemoves = [];
  for (const range of removes) {
    const run = runID(range?.run);
    if (
      !run ||
      !uint(range.start) ||
      !uint(range.count) ||
      range.count === 0 ||
      !uint(range.start + range.count)
    )
      return null;
    canonicalRemoves.push({ run, start: range.start, count: range.count });
  }
  const change = {
    ...header,
    inserts: canonicalInserts,
    removes: canonicalRemoves,
  };
  return encoder.encode(JSON.stringify(change)).length <= MAX_OPERATION_BYTES
    ? change
    : null;
}

function validOperation(operation) {
  if (!isUUID(operation?.id) || !uint(operation.clock) || !operation.clock)
    return null;
  const header = {
    id: operation.id.toLowerCase(),
    clock: operation.clock,
    kind: operation.kind,
  };
  if (operation.kind === "change") return validChange(operation, header);
  if (
    operation.kind !== "visibility" ||
    !isUUID(operation.target) ||
    typeof operation.active !== "boolean"
  )
    return null;
  return {
    ...header,
    target: operation.target.toLowerCase(),
    active: operation.active,
  };
}

// Split only at child anchors or active removal interval boundaries. Hidden
// spans still lead to their children, which may belong to another author.
function runParts(run) {
  const events = new Map([[run.length, 0]]);
  for (const anchor of run.children.keys()) events.set(anchor + 1, 0);
  for (const removal of run.removals) {
    if (!removal.record.active) continue;
    const { start, end } = removal;
    events.set(start, (events.get(start) ?? 0) + 1);
    events.set(end, (events.get(end) ?? 0) - 1);
  }
  const visible = run.origin?.active ?? true;
  const parts = [];
  let start = 0;
  let covered = 0;
  for (const boundary of [...events.keys()].sort((a, b) => a - b)) {
    if (boundary > start) {
      parts.push({ run, start, end: boundary, visible: visible && !covered });
    }
    const children = run.children.get(boundary - 1);
    if (children) {
      for (const child of children) parts.push(child);
    }
    covered += events.get(boundary);
    start = boundary;
  }
  return parts;
}

function project(roots) {
  const pending = roots.slice().reverse();
  const spans = [];
  const pieces = [];
  const locations = new Map();
  let from = 0;
  while (pending.length) {
    const part = pending.pop();
    if (!part.run) {
      const parts = runParts(part);
      for (let index = parts.length - 1; index >= 0; index--) {
        pending.push(parts[index]);
      }
      continue;
    }
    const { run, start, end, visible } = part;
    const piece = visible
      ? run.text.slice(utf16Offset(run, start), utf16Offset(run, end))
      : "";
    const to = from + piece.length;
    const span = { run, start, end, from, to };
    if (visible) {
      spans.push(span);
      pieces.push(piece);
    }
    const positions = locations.get(run.id);
    if (positions) positions.push(span);
    else locations.set(run.id, [span]);
    from = to;
  }
  return { text: pieces.join(""), spans, locations };
}

function appendRemoval(removes, run, start, count) {
  const previous = removes.at(-1);
  if (previous?.run === run && previous.start + previous.count === start)
    previous.count += count;
  else removes.push({ run, start, count });
}

function isScalarBoundary(text, offset) {
  const unit = text.charCodeAt(offset);
  return !(unit >= 0xdc00 && unit <= 0xdfff);
}

export class SharedText {
  #roots;
  #runs;
  #operations = new Map();
  #clock = 0;
  #projection = null;
  #accepting = false;

  constructor(baseline) {
    if (!isText(baseline)) throw new TypeError("Invalid shared text baseline");
    const base = makeRun("base", "", 0, 0, baseline, null);
    this.#roots = [base];
    this.#runs = new Map([["base", base]]);
  }

  get text() {
    return this.#view().text;
  }

  #view() {
    this.#projection ??= project(this.#roots);
    return this.#projection;
  }

  /** A caret is anchored after the preceding scalar, or at the start. */
  anchorAt(offset) {
    return this.#anchorAt(this.#view(), offset);
  }

  #anchorAt({ text, spans }, offset) {
    if (
      !uint(offset) ||
      offset > text.length ||
      !isScalarBoundary(text, offset)
    )
      return undefined;
    if (offset === 0) return null;
    const left = spans[spanAt(spans, offset - 1)];
    return left
      ? `${left.run.id}:${spanScalarOffset(left, offset) - 1}`
      : undefined;
  }

  /** Deleted or undone scalars stay addressable in their projected position. */
  offsetOfAnchor(anchor) {
    return this.#offsetOfAnchor(this.#view(), anchor);
  }

  #offsetOfAnchor({ locations }, anchor) {
    if (anchor === null) return 0;
    const id = atomID(anchor);
    if (!id) return null;
    const split = id.lastIndexOf(":");
    const positions = locations.get(id.slice(0, split));
    if (!positions) return null;
    const index = Number(id.slice(split + 1));
    const span = positions[spanAt(positions, index, "end")];
    if (!span) return null;
    if (span.from === span.to) return span.from;
    return (
      span.from +
      utf16Offset(span.run, index + 1) -
      utf16Offset(span.run, span.start)
    );
  }

  /** The projection keeps the exact anchors the editor rendered. */
  captureEdits() {
    const view = this.#view();
    view.edits ??= Object.freeze({
      text: view.text,
      anchorAt: (offset) => this.#anchorAt(view, offset),
      offsetOfAnchor: (anchor) => this.#offsetOfAnchor(view, anchor),
      change: (changes, id, clock) =>
        this.#makeChange(view, changes, id, clock),
    });
    return view.edits;
  }

  makeChange(changes, id, rendered = this.captureEdits()) {
    return rendered.change(changes, id, this.#clock + 1);
  }

  #makeChange(view, changes, id, clock) {
    if (!Array.isArray(changes) || changes.length > MAX_INSERTS || !isUUID(id))
      return null;
    const { text, spans } = view;
    const inserts = [];
    const removes = [];
    let previousEnd = 0;
    for (const edit of changes) {
      if (!edit) return null;
      const { from, to, insert } = edit;
      if (
        !uint(from) ||
        !uint(to) ||
        from < previousEnd ||
        to < from ||
        to > text.length ||
        !isScalarBoundary(text, from) ||
        !isScalarBoundary(text, to) ||
        typeof insert !== "string"
      )
        return null;
      previousEnd = to;
      if (insert) {
        inserts.push({ after: this.#anchorAt(view, from), text: insert });
      }
      if (from === to) continue;
      for (let index = spanAt(spans, from); index < spans.length; index++) {
        const span = spans[index];
        if (span.from >= to) break;
        const start = spanScalarOffset(span, Math.max(from, span.from));
        const end = spanScalarOffset(span, Math.min(to, span.to));
        appendRemoval(removes, span.run.id, start, end - start);
      }
    }
    return validOperation({
      id,
      clock,
      kind: "change",
      inserts,
      removes,
    });
  }

  makeVisibility(target, active, id) {
    if (!isUUID(target)) return null;
    if (this.#operations.get(target.toLowerCase())?.kind !== "change")
      return null;
    return validOperation({
      id,
      clock: this.#clock + 1,
      kind: "visibility",
      target,
      active,
    });
  }

  /** An optional synchronous workspace write can decline a tentative update. */
  apply(operation, author, accept) {
    if (this.#accepting || typeof author !== "string" || !author.length)
      return false;
    const value = validOperation(operation);
    if (!value) return false;
    const encoded = JSON.stringify(value);
    const previous = this.#operations.get(value.id);
    if (previous)
      return previous.author === author && previous.encoded === encoded;

    const record = {
      author,
      encoded,
      kind: value.kind,
      clock: value.clock,
      active: true,
      visibilityClock: 0,
      visibilityID: "",
    };
    const rollback =
      value.kind === "change"
        ? this.#applyChange(value, record)
        : this.#applyVisibility(value, author);
    if (!rollback) return false;
    const priorView = this.#projection;
    this.#projection = null;
    if (accept && !this.#accept(accept)) {
      rollback();
      this.#projection = priorView;
      return false;
    }
    this.#operations.set(value.id, record);
    this.#clock = Math.max(this.#clock, value.clock);
    return true;
  }

  #accept(callback) {
    this.#accepting = true;
    try {
      return callback(this.text) !== false;
    } catch {
      return false;
    } finally {
      this.#accepting = false;
    }
  }

  #applyChange(operation, record) {
    const { id, clock } = operation;
    const additions = [];
    for (const [ordinal, { after, text }] of operation.inserts.entries()) {
      const run = makeRun(`${id}.${ordinal}`, id, clock, ordinal, text, record);
      if (after === null) {
        additions.push({ run, parent: null, index: 0 });
        continue;
      }
      const split = after.lastIndexOf(":");
      const parent = this.#runs.get(after.slice(0, split));
      const index = Number(after.slice(split + 1));
      if (!parent || index >= parent.length || clock <= parent.clock)
        return null;
      additions.push({ run, parent, index });
    }
    const deletions = [];
    for (const { run: id, start, count } of operation.removes) {
      const run = this.#runs.get(id);
      const end = start + count;
      if (!run || end > run.length || clock <= run.clock) return null;
      deletions.push({ run, start, end, record });
    }
    for (const { run, parent, index } of additions) {
      const siblings = parent
        ? (parent.children.get(index) ?? [])
        : this.#roots;
      siblings.push(run);
      siblings.sort(compareRuns);
      parent?.children.set(index, siblings);
      this.#runs.set(run.id, run);
    }
    for (const deletion of deletions) deletion.run.removals.push(deletion);
    return () => {
      for (const { run } of deletions) run.removals.pop();
      for (const { run, parent, index } of additions) {
        const siblings = parent ? parent.children.get(index) : this.#roots;
        siblings.splice(siblings.indexOf(run), 1);
        if (!siblings.length) parent?.children.delete(index);
        this.#runs.delete(run.id);
      }
    };
  }

  #applyVisibility(operation, author) {
    const target = this.#operations.get(operation.target);
    if (
      target?.kind !== "change" ||
      target.author !== author ||
      operation.clock <= target.clock
    )
      return null;
    const { active, visibilityClock, visibilityID } = target;
    if (
      compareRank(
        operation.clock,
        operation.id,
        visibilityClock,
        visibilityID,
      ) > 0
    ) {
      target.active = operation.active;
      target.visibilityClock = operation.clock;
      target.visibilityID = operation.id;
    }
    return () => {
      target.active = active;
      target.visibilityClock = visibilityClock;
      target.visibilityID = visibilityID;
    };
  }
}
