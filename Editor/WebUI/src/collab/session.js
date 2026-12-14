// Host and guest behavior of a session, independent of the DOM and of Studio.
// The host is authoritative: it admits guests, owns the shared files and
// forwards presence. It never broadcasts, because the relay would also deliver
// broadcasts to guests who are still waiting for admission.
import { LocalizedError } from "../localization.js";
import { readEditLocks, SessionWriteLeases } from "./leases.js";
import { SessionSceneClient, SessionSceneHost } from "./scene-session.js";
import { SessionTextClient, SessionTextHost } from "./text-session.js";
import { decode } from "../platform.js";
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

function namedCarets(path, client, participants) {
  return (
    client?.carets(path).flatMap((caret) => {
      const participant = participants.get(caret.peer);
      return participant
        ? [{ ...caret, name: participant.name, color: participant.color }]
        : [];
    }) ?? []
  );
}

class Session {
  participants = new Map();
  onChange = null;
  onPresence = null;
  sequence = 0;
  sentPresence = "";
  nextPresence = null;
  presenceTimer = null;
  lastSent = 0;
  sceneClient = null;

  constructor({
    connection,
    peerID,
    name,
    presenceInterval = PRESENCE_INTERVAL,
    editing = false,
    scenes = false,
  }) {
    this.connection = connection;
    this.peerID = peerID;
    this.name = cleanName(name) ?? "?";
    this.presenceInterval = presenceInterval;
    this.editing = editing;
    this.scenes = editing && scenes;
  }

  get scenesReady() {
    return this.scenes;
  }

  openScene(path) {
    if (this.scenesReady && this.hasSharedFile(path))
      this.sceneClient?.open(path);
  }

  sceneDocument(path) {
    return this.scenesReady ? this.sceneClient?.document(path) : null;
  }

  editScene(path, mutate) {
    return this.scenesReady && this.sceneClient?.edit(path, mutate);
  }

  resolveScene(path, revision, apply) {
    return this.scenesReady && this.sceneClient?.resolve(path, revision, apply);
  }

  sceneHistory(path, undo) {
    return this.scenesReady && this.sceneClient?.history(path, undo);
  }

  refreshScene(path, signal) {
    return this.scenesReady ? this.sceneClient?.refresh(path, signal) : null;
  }

  submitAgentScene(path, revision, grant, mutate) {
    return (
      this.scenesReady &&
      this.sceneClient?.submitAgent(path, revision, grant, mutate)
    );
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
  #editingPeers = new Set();
  #scenePeers = new Set();
  #publishedPaths = new Set();
  #sceneHost = null;
  #writeLeases = null;
  #textHost = null;
  #textClient = null;
  onEditLease = null;

  constructor(options) {
    super(options);
    if (!this.editing) return;
    this.#writeLeases = new SessionWriteLeases({
      now: options.leaseClock,
      respond: (peer, result) => {
        if (peer === this.peerID) this.onEditLease?.(result);
        else if (this.participants.has(peer))
          this.connection.send(result, peer);
      },
      publish: (state) => {
        for (const id of this.participants.keys())
          if (this.#editingPeers.has(id)) this.connection.send(state, id);
        this.#textClient?.locksChanged();
        this.sceneClient?.locksChanged();
        this.changed();
      },
    });
    this.#textHost = new SessionTextHost({
      read:
        options.text?.read ??
        ((path) => {
          const entry = this.shared?.files.find((file) => file.path === path);
          return entry ? decode(entry.data) : null;
        }),
      commit: options.text?.commit ?? (() => true),
      allows: (path) => this.hasSharedFile(path),
      locked: (path) => hasWriteLock(this.editingLocks, path),
      owns: (peer, request, generation, paths) =>
        this.ownsEditLease(peer, request, generation, paths),
      send: (peer, update) => {
        if (peer === this.peerID)
          queueMicrotask(() => this.#textClient.receive(update));
        else if (this.participants.has(peer))
          this.connection.send(update, peer, {
            bulk: update.type === "edit.text.chunk",
          });
      },
    });
    this.#textClient = new SessionTextClient({
      author: this.peerID,
      send: (message) =>
        queueMicrotask(() => {
          if (!this.ended) this.#textHost.receive(this.peerID, message);
        }),
      changed: () => this.changed(),
      locked: (path) => hasWriteLock(this.editingLocks, path),
    });
    this.configureScenes(options.scene);
  }

  hasSharedFile(path) {
    return this.#publishedPaths.has(path);
  }

  get editingLocks() {
    return this.#writeLeases?.projection ?? null;
  }

  configureScenes(options) {
    if (!this.scenes) return;
    this.#sceneHost = new SessionSceneHost({
      ...options,
      allows: (path) => this.hasSharedFile(path),
      locked: (path) => hasWriteLock(this.editingLocks, path),
      owns: (peer, request, generation, paths) =>
        this.ownsEditLease(peer, request, generation, paths),
      send: (peer, message) => {
        if (peer === this.peerID)
          queueMicrotask(() => this.sceneClient?.receive(message));
        else if (this.#scenePeers.has(peer) && this.participants.has(peer))
          this.connection.send(message, peer, {
            bulk: message.type === "edit.scene.chunk",
          });
      },
    });
    this.sceneClient = new SessionSceneClient({
      author: this.peerID,
      commit: () => true,
      locked: (path) => hasWriteLock(this.editingLocks, path),
      changed: () => this.changed(),
      send: (message) =>
        queueMicrotask(() => this.#sceneHost?.receive(this.peerID, message)),
    });
  }

  get pendingText() {
    return [
      ...(this.#textClient?.pendingText ?? []),
      ...(this.sceneClient?.pendingText ?? []),
    ];
  }

  openText(path) {
    if (this.hasSharedFile(path)) this.#textClient?.open(path);
  }

  setTextCaret(path, range) {
    this.#textClient?.setCaret(path, range);
  }

  textCarets(path) {
    return namedCarets(path, this.#textClient, this.participants);
  }

  textDocument(path) {
    return this.#textClient?.document(path) ?? null;
  }

  editText(path, changes, rendered) {
    return this.#textClient?.edit(path, changes, rendered) ?? false;
  }

  textHistory(path, undo) {
    return this.#textClient?.history(path, undo) ?? false;
  }

  rememberTextResolution(path, value) {
    this.#textClient?.rememberResolution(path, value);
  }

  resolveText(path, revision, value) {
    return this.#textClient?.resolve(path, revision, value) ?? false;
  }

  refreshText(path, signal) {
    return this.#textClient?.refresh(path, signal);
  }

  submitAgentText(path, revision, text, grant) {
    return this.#textClient?.submitAgent(path, revision, text, grant);
  }

  ownsEditLease(peer, request, generation, paths) {
    return this.#writeLeases?.owns(peer, request, generation, paths) ?? false;
  }

  editLease(message) {
    if (!this.ended) this.#writeLeases?.receive(this.peerID, message);
  }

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
        if (this.editing && message.editing === 1) {
          this.#editingPeers.add(source);
          if (this.scenes && message.scenes === 1) this.#scenePeers.add(source);
        }
        this.changed();
      }
      return;
    }
    if (message.type === "presence") {
      const presence = this.acceptPresence(source, message);
      if (presence) this.forward(source, presence);
    } else if (
      this.participants.has(source) &&
      this.#editingPeers.has(source)
    ) {
      this.#writeLeases?.receive(source, message);
      this.#textHost?.receive(source, message);
      if (this.#scenePeers.has(source))
        this.#sceneHost?.receive(source, message);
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
    if (this.#editingPeers.has(id)) {
      const confirmation = { type: "admit", id, editing: 1 };
      if (this.#scenePeers.has(id)) confirmation.scenes = 1;
      this.connection.send(confirmation, id);
      this.connection.send(this.editingLocks, id);
    } else this.connection.send({ type: "admit", id }, id);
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
    this.#editingPeers.delete(id);
    this.#scenePeers.delete(id);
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
    this.#editingPeers.delete(id);
    this.#scenePeers.delete(id);
    if (admitted) {
      this.#writeLeases?.disconnect(id);
      this.#textHost?.disconnect(id);
      this.#sceneHost?.disconnect(id);
      this.#textClient?.pruneCarets(this.participants);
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
      this.#publishedPaths = paths;
      this.#textHost?.forgetUnshared();
      this.#textClient?.forgetPaths(removed);
      this.#sceneHost?.forgetUnshared();
      this.sceneClient?.forgetPaths(removed);
      this.#writeLeases?.revokePaths(removed);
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
    this.#writeLeases?.close();
    this.#textClient?.close();
    this.#textHost = null;
    this.#sceneHost = null;
    this.sceneClient?.close();
    this.#editingPeers.clear();
    this.#scenePeers.clear();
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
  editingLocks = null;
  onEditLease = null;
  #editingConfirmed = false;
  #scenesConfirmed = false;
  #textClient;

  constructor(options) {
    super(options);
    this.#textClient = new SessionTextClient({
      author: this.peerID,
      send: (message) => this.connection.send(message),
      changed: () => this.changed(),
      locked: (path) => hasWriteLock(this.editingLocks, path),
    });
    if (this.scenes)
      this.sceneClient = new SessionSceneClient({
        author: this.peerID,
        send: (message) => this.connection.send(message),
        changed: () => this.changed(),
        locked: (path) => hasWriteLock(this.editingLocks, path),
        commit: options.sceneCommit ?? (() => true),
      });
  }

  get scenesReady() {
    return this.editingReady && this.#scenesConfirmed;
  }

  get pendingText() {
    return [
      ...(this.#textClient?.pendingText ?? []),
      ...(this.sceneClient?.pendingText ?? []),
    ];
  }

  hasSharedFile(path) {
    return this.files.some((entry) => entry.path === path);
  }

  openText(path) {
    if (this.editingReady && this.hasSharedFile(path))
      this.#textClient.open(path);
  }

  setTextCaret(path, range) {
    if (this.editingReady) this.#textClient.setCaret(path, range);
  }

  textCarets(path) {
    return this.editingReady
      ? namedCarets(path, this.#textClient, this.participants)
      : [];
  }

  textDocument(path) {
    return this.#textClient.document(path);
  }

  editText(path, changes, rendered) {
    return this.editingReady && this.#textClient.edit(path, changes, rendered);
  }

  textHistory(path, undo) {
    return this.editingReady && this.#textClient.history(path, undo);
  }

  rememberTextResolution(path, value) {
    this.#textClient?.rememberResolution(path, value);
  }

  resolveText(path, revision, value) {
    return this.editingReady && this.#textClient.resolve(path, revision, value);
  }

  refreshText(path, signal) {
    return this.editingReady ? this.#textClient.refresh(path, signal) : null;
  }

  submitAgentText(path, revision, text, grant) {
    return this.editingReady
      ? this.#textClient.submitAgent(path, revision, text, grant)
      : false;
  }

  get editingReady() {
    return (
      this.state === "live" &&
      this.#editingConfirmed &&
      this.editingLocks !== null
    );
  }

  editLease(message) {
    if (this.editingReady) this.connection.send(message);
  }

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
      const hello = { type: "hello", name: this.name };
      if (this.editing) hello.editing = 1;
      if (this.scenes) hello.scenes = 1;
      this.connection.send(hello);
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
    if (message.type === "edit.locks") {
      // The projection may overtake admission or the initial project snapshot.
      if (
        !this.editing ||
        (this.editingLocks?.revision ?? -1) >= message.revision
      )
        return;
      const locks = readEditLocks(message);
      if (locks) {
        this.editingLocks = locks;
        this.#textClient.locksChanged();
        this.sceneClient?.locksChanged();
        this.changed();
      }
      return;
    }
    if (message.type === "edit.lease") {
      if (this.editingReady) this.onEditLease?.(message);
      return;
    }
    if (message.type.startsWith("edit.text.")) {
      if (this.editingReady) this.#textClient.receive(message);
      return;
    }
    if (message.type.startsWith("edit.scene.")) {
      if (this.scenesReady) this.sceneClient?.receive(message);
      return;
    }

    // The relay does not keep order: project data implies admission.
    if (
      this.state === "waiting" &&
      !["decline", "remove"].includes(message.type)
    )
      this.state = "receiving";
    switch (message.type) {
      case "admit":
        this.#editingConfirmed = this.editing && message.editing === 1;
        this.#scenesConfirmed = this.scenes && message.scenes === 1;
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
        const paths = new Set(files.map((entry) => entry.path));
        const removed = this.files
          .filter((entry) => !paths.has(entry.path))
          .map((entry) => entry.path);
        this.#textClient.forgetPaths(removed);
        this.sceneClient?.forgetPaths(removed);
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
    this.#textClient.pruneCarets(next);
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
    this.editingLocks = null;
    this.#editingConfirmed = false;
    this.#textClient.close();
    this.sceneClient?.close();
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

export function lockedPath(state, path) {
  const key = path.toLowerCase();
  return (
    state?.leases.find(({ paths }) =>
      paths.some((entry) => {
        const current = entry.toLowerCase();
        return (
          current === key ||
          key.startsWith(current + "/") ||
          current.startsWith(key + "/")
        );
      }),
    ) ?? null
  );
}

const hasWriteLock = (state, path) => lockedPath(state, path) !== null;
