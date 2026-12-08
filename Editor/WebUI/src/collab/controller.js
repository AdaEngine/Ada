// Binds a collaboration session to Studio: Cloud calls, the guest's temporary
// document, camera presence and following.
import { GuestSession, HOST_COLOR, HostSession } from "./session.js";
import { RelayConnection } from "./relay.js";
import { cleanName, normalizeCode, sharedSnapshot } from "./protocol.js";
import { scenePath } from "../documents.js";
import { json } from "../platform.js";
import { LocalizedError, t } from "../localization.js";

function unavailable(error, notFound) {
  if (error.status === 404 && notFound)
    return new LocalizedError("No session with this code");
  if (error.status === 404 || error.status === 503)
    return new LocalizedError("Sessions are not available on this server");
  return error;
}

const endReason = (control) =>
  /expired/i.test(control.message) ? "expired" : "ended";

function relayURL(value) {
  const url = new URL(value);
  const local = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
  if (url.protocol !== "wss:" && !(url.protocol === "ws:" && local))
    throw new LocalizedError("The session requires a secure connection");
  return url.href;
}

export class Collaboration {
  role = null;
  session = null;
  document = null;
  code = null;
  expiresAt = 0;
  workspaceID = null;
  connecting = false;
  installing = false;
  panel = false;
  joinOpen = false;
  following = null;
  followToken = 0;
  waiting = 0;
  /** The editor camera, and the document whose viewport reported it. */
  camera = null;
  cameraOwner = null;
  /** Advances when a join is cancelled. */
  attempt = 0;
  incoming = null;
  opening = null;
  shownView = "";
  /** Why the last session ended, shown until dismissed. */
  notice = null;
  renderTimer = null;
  shownPeers = "";

  constructor(
    studio,
    {
      request = json,
      connect = (options) => new RelayConnection(options),
    } = {},
  ) {
    this.studio = studio;
    this.request = request;
    this.connect = connect;
  }

  /** Everyone else in the session. */
  get others() {
    if (!this.session) return [];
    return Array.from(this.session.participants, ([id, participant]) => ({
      id,
      host: false,
      ...participant,
    }));
  }

  get ownColor() {
    return this.role === "guest"
      ? (this.session?.own?.color ?? HOST_COLOR)
      : HOST_COLOR;
  }

  open(room, role) {
    return this.connect({
      url: relayURL(room.relayURL),
      ticket: room.connectionTicket,
      sessionID: room.sessionID,
      peerID: room.peerID,
      role,
    });
  }

  async host() {
    const { studio } = this;
    if (this.role || this.connecting) return;
    if (!studio.document || studio.document.readOnly)
      throw new LocalizedError("Open your project before sharing a session");
    if (!studio.account) throw new LocalizedError("Sign in to share a session");
    if (studio.repository?.busy)
      throw new LocalizedError("Wait for the repository action to finish");
    // Fails before a room exists when the project cannot be shared.
    sharedSnapshot(studio.snapshot);
    const workspaceID = studio.workspace.id;
    this.connecting = true;
    this.notice = null;
    studio.emit();
    try {
      const room = await this.request("/v1/multiplayer/sessions", {
        purpose: "editor",
      }).catch((error) => {
        throw unavailable(error, false);
      });
      if (studio.workspace?.id !== workspaceID)
        throw new LocalizedError("A different project is open");
      const connection = this.open(room, "host");
      const session = new HostSession({
        connection,
        peerID: room.peerID,
        name: studio.account.name || "Ada",
      });
      connection.onControl = (control) => {
        if (control.kind === "ended") this.finish(endReason(control));
        else session.control(control);
      };
      connection.onMessage = (source, message) =>
        session.message(source, message);
      connection.onClose = () => {
        if (this.session === session) this.finish("ended");
      };
      this.adopt(session, "host");
      this.code = room.joinCode;
      this.expiresAt = room.expiresAt;
      this.workspaceID = workspaceID;
      this.document = studio.document;
      try {
        // Taken again: the project may have changed while the room opened.
        await session.publish(sharedSnapshot(studio.snapshot));
      } catch (error) {
        this.finish(null);
        throw error;
      }
      this.updatePresence();
    } finally {
      this.connecting = false;
      studio.emit();
    }
  }

  async join(code, name) {
    const { studio } = this;
    if (this.role || this.connecting) return;
    const joinCode = normalizeCode(code);
    if (!joinCode) throw new LocalizedError("Enter the 8-character code");
    if (!studio.account) throw new LocalizedError("Sign in to join a session");
    if (!studio.config.enabled)
      throw new LocalizedError("Studio is not available for this account");
    if (!cleanName(name)) throw new LocalizedError("Enter your name");
    if (studio.running)
      throw new LocalizedError("Stop the assistant before switching projects");
    if (studio.repository?.busy)
      throw new LocalizedError("Wait for the repository action to finish");
    const attempt = ++this.attempt;
    this.connecting = true;
    this.notice = null;
    studio.emit();
    try {
      await studio.save();
      if (attempt !== this.attempt) return;
      const room = await this.request("/v1/multiplayer/join", {
        purpose: "editor",
        joinCode,
      }).catch((error) => {
        throw unavailable(error, true);
      });
      if (attempt !== this.attempt) return;
      const connection = this.open(room, "peer");
      const session = new GuestSession({
        connection,
        peerID: room.peerID,
        name,
      });
      connection.onControl = (control) => {
        if (control.kind === "ended") session.finish(endReason(control));
        else session.control(control);
      };
      connection.onMessage = (source, message) =>
        session.message(source, message);
      connection.onClose = () =>
        session.finish(
          session.state === "connecting" ? "unreachable" : "ended",
        );
      session.onSnapshot = (snapshot) => this.receive(snapshot);
      this.sessionID = room.sessionID;
      this.adopt(session, "guest");
    } finally {
      this.connecting = false;
      studio.emit();
    }
  }

  adopt(session, role) {
    this.session = session;
    this.role = role;
    this.following = null;
    this.waiting = 0;
    this.shownPeers = "";
    this.shownView = "";
    this.incoming = null;
    session.onChange = () => {
      if (this.session !== session) return;
      if (role === "guest" && session.over) {
        this.finish(session.state);
        return;
      }
      if (role === "host") {
        // A new request must not wait unnoticed.
        const waiting = session.pending.length;
        if (waiting > this.waiting) this.panel = true;
        this.waiting = waiting;
      }
      this.studio.emit();
    };
    session.onPresence = () => this.scheduleRender();
  }

  receive(snapshot) {
    const { studio, session } = this;
    this.incoming = snapshot;
    if (!this.document) {
      // Once per session: an earlier, cancelled one may still be saving.
      if (this.opening !== session) {
        this.opening = session;
        this.openShared(session).finally(() => {
          if (this.opening === session) this.opening = null;
        });
      }
      return;
    }
    try {
      this.document.receive(snapshot);
      if (studio.selected && !studio.entity) studio.selected = null;
      this.updatePresence();
      studio.emit();
    } catch (error) {
      studio.fail(error);
      session.finish("failed");
    }
  }

  /** Replaces whatever is open with the host's project, after saving it. */
  async openShared(session) {
    const { studio } = this;
    try {
      if (studio.running)
        throw new LocalizedError(
          "Stop the assistant before switching projects",
        );
      await studio.save();
      if (this.session !== session) return;
      this.installing = true;
      try {
        studio.installShared(this.incoming, this.sessionID);
        this.document = studio.document;
        this.joinOpen = false;
      } finally {
        this.installing = false;
      }
      this.updatePresence();
      studio.emit();
    } catch (error) {
      studio.fail(error);
      if (this.session === session) session.finish("failed");
    }
  }

  /** Closes the join dialog, giving up on a join that has not opened yet. */
  cancelJoin() {
    this.joinOpen = false;
    this.attempt++;
    if (this.role === "guest" && !this.document) this.finish(null);
    else this.studio.emit();
  }

  admit(id) {
    this.session?.admit(id);
  }
  decline(id) {
    this.session?.decline(id);
  }
  remove(id) {
    this.session?.remove(id);
  }

  /** Ends a hosted session, or leaves one as a guest. */
  stop() {
    this.attempt++;
    if (this.role) this.finish(null);
  }

  finish(notice) {
    const { studio, session, role, document } = this;
    if (!role) return;
    // Cleared first: ending notifies listeners again.
    this.role = null;
    this.session = null;
    this.document = null;
    this.code = null;
    this.following = null;
    this.incoming = null;
    this.panel = false;
    this.notice = notice;
    clearTimeout(this.renderTimer);
    this.renderTimer = null;
    if (role === "host") session.end();
    else {
      session.leave();
      if (document && studio.document === document) studio.closeShared();
    }
    if (role === "host") this.clearOverlay();
    studio.emit();
  }

  dismissNotice() {
    this.notice = null;
    this.studio.emit();
  }

  /** Called on every Studio change. Must not emit unless the session ends. */
  studioChanged() {
    const { studio } = this;
    if (!this.role || this.installing) return;
    if (this.role === "host") {
      if (studio.workspace?.id !== this.workspaceID) {
        this.finish(null);
        return;
      }
      // The same project was reloaded, for example after a version restore.
      if (studio.document !== this.document) {
        this.document = studio.document;
        this.saved();
      }
    } else if (this.document && studio.document !== this.document) {
      this.finish(null);
      return;
    }
    this.updatePresence();
  }

  /** The host's project was saved. */
  saved() {
    if (this.role !== "host") return;
    try {
      this.session
        .publish(sharedSnapshot(this.studio.snapshot))
        .catch((error) => this.studio.fail(error));
    } catch (error) {
      this.studio.fail(error);
    }
  }

  cameraMoved(camera) {
    this.camera = camera;
    this.cameraOwner = this.studio.document;
    this.updatePresence();
  }

  scene() {
    try {
      return scenePath(this.studio.snapshot);
    } catch {
      return null;
    }
  }

  updatePresence() {
    const { studio } = this;
    const scene = this.role && studio.document && this.scene();
    if (!scene || !this.camera || this.cameraOwner !== studio.document) return;
    this.session.setPresence({
      scene,
      camera: this.camera,
      selected: studio.selected ?? null,
      playing: studio.playing === true,
    });
  }

  follow(id) {
    const target = this.others.find((p) => p.id === id);
    if (!target?.presence) return;
    this.following = id;
    this.followToken++;
    this.panel = false;
    this.studio.emit();
    this.scheduleRender();
  }

  stopFollowing() {
    if (!this.following) return;
    this.following = null;
    this.command({ action: "follow", camera: null });
    this.studio.emit();
  }

  /** The viewport was (re)loaded and has no overlay yet. */
  viewportReady() {
    this.shownPeers = "";
    if (this.role) this.scheduleRender();
  }

  scheduleRender() {
    if (this.renderTimer !== null) return;
    this.renderTimer = setTimeout(() => {
      this.renderTimer = null;
      this.render();
    }, 16);
  }

  render() {
    const { studio } = this;
    if (!this.role) return;
    const scene = studio.document && this.scene();
    const others = this.others;
    const peers = others
      .filter((p) => p.presence && p.presence.scene === scene)
      .map((p) => ({
        id: p.id,
        label: p.presence.playing ? t("{0} · playing", p.name) : p.name,
        color: p.color,
        ...p.presence.camera,
        selected: p.presence.selected,
        playing: p.presence.playing,
      }));
    this.showPeers(peers);
    if (this.following) {
      const target = others.find((p) => p.id === this.following);
      if (!target) this.following = null;
      else if (target.presence?.scene === scene)
        this.command({
          action: "follow",
          token: this.followToken,
          camera: target.presence.camera,
        });
    }
    // Redraw the app only when a participant row changes, not on every pose.
    const view = JSON.stringify([
      this.following,
      others.map((p) => [p.id, p.presence?.scene, p.presence?.playing]),
    ]);
    if (view === this.shownView) return;
    this.shownView = view;
    studio.emit();
  }

  /** Removes remote cameras, also while another section hides the viewport. */
  clearOverlay() {
    const { preview, playing } = this.studio;
    this.shownPeers = "";
    if (!preview?.ready || playing) return;
    for (const options of [
      { action: "follow", camera: null },
      { action: "peers", peers: [] },
    ])
      preview.message("editor", options).catch(() => {});
  }

  showPeers(peers) {
    const key = JSON.stringify(peers);
    if (key === this.shownPeers) return;
    if (this.command({ action: "peers", peers })) this.shownPeers = key;
  }

  command(options) {
    const { preview, playing, view } = this.studio;
    if (!preview?.ready || playing || view !== "editor") return false;
    preview.message("editor", options).catch(() => {
      // A reloading viewport asks again through viewportReady.
    });
    return true;
  }
}
