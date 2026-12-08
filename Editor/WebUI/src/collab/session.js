// Host and guest behavior of a session, independent of the DOM and of Studio.
// The host is authoritative: it admits guests, owns the shared files and
// forwards presence. It never broadcasts, because the relay would also deliver
// broadcasts to guests who are still waiting for admission.
import { LocalizedError } from "../localization.js";
import {
  SnapshotAssembler,
  cleanName,
  describeFiles,
  fileChunks,
  validPresence,
} from "./protocol.js";

export const HOST_COLOR = "#8b80f9";
const COLORS = [
  "#4fc3a1",
  "#e0a458",
  "#e57399",
  "#64b5f6",
  "#c5e063",
  "#4dd0e1",
  "#ff8a65",
];
const PRESENCE_INTERVAL = 67;
const EARLY_CHUNKS = 64;
/** A file list must fit one relay frame. */
const HEADER_LIMIT = 150_000;

class Session {
  participants = new Map();
  onChange = null;
  onPresence = null;
  sequence = 0;
  sentPresence = "";
  nextPresence = null;
  presenceTimer = null;
  lastSent = 0;

  constructor({
    connection,
    peerID,
    name,
    presenceInterval = PRESENCE_INTERVAL,
  }) {
    this.connection = connection;
    this.peerID = peerID;
    this.name = cleanName(name) ?? "?";
    this.presenceInterval = presenceInterval;
  }
  changed() {
    this.onChange?.();
  }
  /** Sends only changes, at most once per interval. */
  setPresence(value) {
    const key = JSON.stringify(value);
    if (key === this.sentPresence) {
      this.nextPresence = null;
      return;
    }
    this.nextPresence = { value, key };
    if (this.presenceTimer !== null) return;
    const wait = this.lastSent + this.presenceInterval - Date.now();
    if (wait <= 0) this.flushPresence();
    else
      this.presenceTimer = setTimeout(() => {
        this.presenceTimer = null;
        this.flushPresence();
      }, wait);
  }
  flushPresence() {
    if (!this.nextPresence) return;
    const { value, key } = this.nextPresence;
    this.nextPresence = null;
    const presence = validPresence({ ...value, sequence: ++this.sequence });
    if (!presence) return;
    this.sentPresence = key;
    this.lastSent = Date.now();
    this.latest = presence;
    this.publishPresence(presence);
  }
  acceptPresence(id, value) {
    const participant = this.participants.get(id);
    const presence = validPresence(value);
    if (
      !participant ||
      !presence ||
      presence.sequence <= (participant.presence?.sequence ?? -1)
    )
      return null;
    participant.presence = presence;
    this.onPresence?.();
    return presence;
  }
  stopTimers() {
    clearTimeout(this.presenceTimer);
    this.presenceTimer = null;
    this.nextPresence = null;
  }
}

export class HostSession extends Session {
  waiting = new Map();
  /** Declined or removed guests: they may not ask again on this connection. */
  blocked = new Set();
  rosterVersion = 0;
  wanted = null;
  shared = null;
  revision = 0;
  publishing = Promise.resolve();
  ended = false;

  get pending() {
    return Array.from(this.waiting, ([id, name]) => ({ id, name }));
  }

  control({ kind, peerID }) {
    if (kind === "disconnected") this.drop(peerID);
  }

  message(source, message) {
    if (this.ended) return;
    if (message.type === "hello") {
      const name = cleanName(message.name);
      if (
        name &&
        !this.blocked.has(source) &&
        !this.participants.has(source) &&
        !this.waiting.has(source)
      ) {
        this.waiting.set(source, name);
        this.changed();
      }
      return;
    }
    if (message.type === "presence") {
      const presence = this.acceptPresence(source, message);
      if (presence) this.forward(source, presence);
    }
  }

  admit(id) {
    const name = this.waiting.get(id);
    if (name === undefined || !this.shared) return;
    this.waiting.delete(id);
    const used = new Set(
      Array.from(this.participants.values(), (p) => p.color),
    );
    this.participants.set(id, {
      name,
      color: COLORS.find((color) => !used.has(color)) ?? COLORS[0],
      presence: null,
    });
    this.connection.send({ type: "admit", id }, id);
    this.sendRoster();
    const { title, files, metas } = this.shared;
    this.sendFiles(
      id,
      {
        type: "snapshot.begin",
        title,
        files: metas,
        removed: [],
      },
      files,
    );
    if (this.latest)
      this.connection.send(
        { type: "presence", from: this.peerID, ...this.latest },
        id,
      );
    for (const [from, participant] of this.participants)
      if (from !== id && participant.presence)
        this.connection.send(
          { type: "presence", from, ...participant.presence },
          id,
        );
    this.changed();
  }

  decline(id) {
    if (!this.waiting.delete(id)) return;
    this.blocked.add(id);
    this.connection.send({ type: "decline" }, id);
    this.changed();
  }

  remove(id) {
    if (!this.participants.has(id)) return;
    this.blocked.add(id);
    // Dropping forgets everything queued for them, so tell them afterwards.
    this.drop(id);
    this.connection.send({ type: "remove" }, id);
  }

  drop(id) {
    const waited = this.waiting.delete(id);
    const admitted = this.participants.delete(id);
    if (!waited && !admitted) return;
    this.connection.discard?.(id);
    if (admitted) {
      this.sendRoster();
      this.onPresence?.();
    }
    this.changed();
  }

  /** Records the current project and sends guests what differs. */
  publish(snapshot) {
    this.wanted = snapshot;
    const work = async () => {
      // While the last transfer is still queued, newer saves replace this one.
      while (
        !this.ended &&
        this.participants.size &&
        this.connection.backlog?.() > 0
      )
        await new Promise((resolve) => setTimeout(resolve, 50));
      const snapshot = this.wanted;
      if (!snapshot || this.ended) return;
      this.wanted = null;
      const metas = await describeFiles(snapshot.files);
      if (this.ended) return;
      const previous = new Map(
        this.shared?.metas.map((m) => [m.path, m.sha256]),
      );
      const changed = metas.filter((m) => previous.get(m.path) !== m.sha256);
      const paths = new Set(metas.map((m) => m.path));
      const removed = [...previous.keys()].filter((path) => !paths.has(path));
      if (JSON.stringify([metas, removed]).length > HEADER_LIMIT)
        throw new LocalizedError("This project has too many files to share");
      if (
        this.shared &&
        !changed.length &&
        !removed.length &&
        snapshot.title === this.shared.title
      )
        return;
      this.revision++;
      this.shared = { title: snapshot.title, files: snapshot.files, metas };
      const names = new Set(changed.map((m) => m.path));
      const files = snapshot.files.filter((f) => names.has(f.path));
      for (const id of this.participants.keys())
        this.sendFiles(
          id,
          {
            type: "files.changed",
            title: snapshot.title,
            files: changed,
            removed,
          },
          files,
        );
    };
    this.publishing = this.publishing.catch(() => {}).then(work);
    return this.publishing;
  }

  sendFiles(id, header, files) {
    const revision = this.revision;
    const send = (message) => this.connection.send(message, id, { bulk: true });
    send({ ...header, revision });
    for (const file of files)
      for (const chunk of fileChunks(file, revision)) send(chunk);
    send({ type: "snapshot.end", revision });
  }

  roster() {
    return [
      { id: this.peerID, name: this.name, color: HOST_COLOR, host: true },
      ...Array.from(this.participants, ([id, p]) => ({
        id,
        name: p.name,
        color: p.color,
        host: false,
      })),
    ];
  }

  sendRoster() {
    const participants = this.roster();
    const version = ++this.rosterVersion;
    for (const id of this.participants.keys())
      this.connection.send({ type: "roster", version, participants }, id);
  }

  publishPresence(presence) {
    for (const id of this.participants.keys())
      this.connection.send(
        { type: "presence", from: this.peerID, ...presence },
        id,
      );
  }

  forward(from, presence) {
    for (const id of this.participants.keys())
      if (id !== from)
        this.connection.send({ type: "presence", from, ...presence }, id);
  }

  end() {
    if (this.ended) return;
    for (const id of [...this.participants.keys(), ...this.waiting.keys()]) {
      this.connection.discard?.(id);
      this.connection.send({ type: "remove", reason: "ended" }, id);
    }
    this.ended = true;
    this.stopTimers();
    this.participants.clear();
    this.waiting.clear();
    this.connection.close();
    this.changed();
  }
}

export class GuestSession extends Session {
  state = "connecting";
  own = null;
  rosterVersion = 0;
  /** Poses that arrived ahead of their roster entry. */
  unlisted = new Map();
  host = null;
  snapshot = null;
  files = [];
  revision = null;
  assemblers = new Map();
  early = [];
  onSnapshot = null;
  applying = Promise.resolve();

  get progress() {
    const assembler = this.assemblers.get(this.revision);
    return assembler
      ? { received: assembler.received, total: assembler.total }
      : null;
  }

  get over() {
    return [
      "declined",
      "removed",
      "ended",
      "expired",
      "unreachable",
      "failed",
    ].includes(this.state);
  }

  control({ kind, peerID }) {
    if (this.over) return;
    if (kind === "ready") {
      this.host = peerID;
      this.state = "waiting";
      this.connection.send({ type: "hello", name: this.name });
      this.changed();
    } else if (
      kind === "ended" ||
      (kind === "disconnected" && peerID === this.host)
    )
      this.finish("ended");
  }

  message(source, message) {
    if (this.over || source !== this.host) return;
    try {
      this.receive(message);
    } catch {
      this.finish("failed");
    }
  }

  receive(message) {
    // The relay does not keep order: project data implies admission.
    if (
      this.state === "waiting" &&
      !["decline", "remove"].includes(message.type)
    )
      this.state = "receiving";
    switch (message.type) {
      case "admit":
        break;
      case "decline":
        this.finish("declined");
        return;
      case "remove":
        this.finish(message.reason === "ended" ? "ended" : "removed");
        return;
      case "roster":
        if (!(message.version > this.rosterVersion)) return;
        this.rosterVersion = message.version;
        this.updateRoster(message.participants);
        break;
      case "presence":
        if (this.participants.has(message.from))
          this.acceptPresence(message.from, message);
        else if (
          typeof message.from === "string" &&
          (this.unlisted.has(message.from) || this.unlisted.size < 16)
        )
          this.unlisted.set(message.from, message);
        return;
      case "snapshot.begin":
        if (this.revision !== null) throw new Error("unexpected");
        this.revision = message.revision;
        this.accept(message);
        break;
      case "files.changed":
        // May overtake the snapshot; it is applied after it.
        this.accept(message);
        break;
      case "snapshot.chunk": {
        const assembler = this.assemblers.get(message.revision);
        if (assembler) assembler.add(message);
        else {
          // The relay may deliver a chunk ahead of its header.
          if (this.early.length >= EARLY_CHUNKS) throw new Error("unexpected");
          this.early.push(message);
          return;
        }
        break;
      }
      default:
        return;
    }
    this.apply();
    this.changed();
  }

  accept(message) {
    if (this.assemblers.size >= 32) throw new Error("backlog");
    const assembler = new SnapshotAssembler(message);
    assembler.title = String(message.title).slice(0, 240);
    this.assemblers.set(assembler.revision, assembler);
    this.early = this.early.filter((chunk) => {
      if (chunk.revision !== assembler.revision) return true;
      assembler.add(chunk);
      return false;
    });
  }

  /** Applies complete revisions in order. */
  apply() {
    const work = async () => {
      for (;;) {
        const assembler = this.assemblers.get(this.revision);
        if (this.over || !assembler?.complete) return;
        const files = await assembler.finish(this.files);
        if (this.over) return;
        this.assemblers.delete(this.revision);
        this.revision++;
        this.files = files;
        this.snapshot = {
          formatVersion: 1,
          title: assembler.title,
          files,
          messages: [],
        };
        this.state = "live";
        this.onSnapshot?.(this.snapshot);
        this.changed();
      }
    };
    this.applying = this.applying.then(work).catch(() => this.finish("failed"));
  }

  updateRoster(list) {
    if (!Array.isArray(list) || list.length > 64) throw new Error("roster");
    const next = new Map();
    for (const entry of list) {
      const name = cleanName(entry?.name);
      if (
        typeof entry?.id !== "string" ||
        entry.id === this.peerID ||
        !name ||
        !/^#[0-9a-f]{6}$/.test(entry.color)
      )
        continue;
      next.set(entry.id, {
        name,
        color: entry.color,
        host: entry.host === true,
        presence: this.participants.get(entry.id)?.presence ?? null,
      });
    }
    this.participants = next;
    const own = list.find((entry) => entry?.id === this.peerID);
    this.own = /^#[0-9a-f]{6}$/.test(own?.color) ? { color: own.color } : null;
    for (const [from, message] of this.unlisted)
      if (next.has(from)) {
        this.unlisted.delete(from);
        this.acceptPresence(from, message);
      }
    this.onPresence?.();
  }

  publishPresence(presence) {
    if (this.state === "live")
      this.connection.send({ type: "presence", ...presence });
    // Send it again once the project has arrived.
    else this.sentPresence = "";
  }

  finish(state) {
    if (this.over) return;
    this.state = state;
    this.snapshot = null;
    this.files = [];
    this.assemblers.clear();
    this.early = [];
    this.unlisted.clear();
    this.participants.clear();
    this.stopTimers();
    this.connection.close();
    this.onPresence?.();
    this.changed();
  }

  leave() {
    this.finish("ended");
  }
}
