// Envelope of the Cloud multiplayer relay. The relay routes by target and never
// reads the payload. It disconnects a sender above 1 MiB per second, so every
// frame this side sends is charged to one budget.
import { decodeMessage, encodeMessage } from "./protocol.js";
import { base64, bytes, encoder } from "../platform.js";

// Well below the relay limit: the network may deliver a stalled second at once.
const RATE = 512 * 1024;
const BURST = 192 * 1024;
const BUFFERED_LIMIT = 512 * 1024;
/** Milliseconds between poses of one sender to one recipient. Slower while
 * project data waits, so that cameras cannot starve a transfer. */
const POSE_INTERVAL = 66;
const POSE_INTERVAL_WITH_DATA = 200;

export class RelayConnection {
  onControl = null;
  onMessage = null;
  onClose = null;
  /** Session control messages: first in line. */
  urgent = [];
  /** Only the newest pose per sender and recipient is worth sending. */
  poses = new Map();
  posedAt = new Map();
  /** Project data, in order. */
  queue = [];
  tokens = BURST;
  closed = false;
  timer = null;

  constructor({
    url,
    ticket,
    sessionID,
    peerID,
    role,
    WebSocket = globalThis.WebSocket,
  }) {
    this.role = role;
    this.refilled = Date.now();
    this.socket = new WebSocket(url);
    this.socket.binaryType = "arraybuffer";
    this.socket.onopen = () => {
      this.socket.send(
        JSON.stringify({ kind: "hello", ticket, sessionID, peerID, role }),
      );
    };
    this.socket.onmessage = ({ data }) => this.receive(data);
    this.socket.onclose = () => this.finish();
  }

  receive(data) {
    if (this.closed) return;
    try {
      if (typeof data === "string") {
        this.onControl?.(JSON.parse(data));
        return;
      }
      const packet = JSON.parse(new TextDecoder().decode(data));
      const message = decodeMessage(bytes(packet.payload));
      if (message && typeof packet.source === "string")
        this.onMessage?.(packet.source, message);
    } catch {
      this.close();
    }
  }

  /** `to` is used by the host; a guest can only reach the host. */
  send(message, to, { bulk = false } = {}) {
    if (this.closed) return;
    const entry = { message, to };
    // Project data is encoded when its turn comes. Encoding a large project in
    // one go would block the page and release the frames together.
    if (bulk) this.queue.push(entry);
    else if (message.type === "presence")
      this.poses.set(`${to}|${message.from ?? ""}`, entry);
    else this.urgent.push(entry);
    this.pump();
  }

  /** Project messages still waiting. */
  backlog() {
    return this.queue.length;
  }

  frame(entry) {
    return (entry.frame ??= encoder.encode(
      JSON.stringify({
        ...(this.role === "host"
          ? { target: "peer", peerID: entry.to }
          : { target: "host" }),
        payload: base64(encodeMessage(entry.message)),
      }),
    ));
  }

  /** Forgets queued data for a participant who left. */
  discard(to) {
    const others = (entry) => entry.to !== to;
    this.urgent = this.urgent.filter(others);
    this.queue = this.queue.filter(others);
    for (const [key, entry] of this.poses)
      if (entry.to === to) this.poses.delete(key);
    for (const key of this.posedAt.keys())
      if (key.startsWith(`${to}|`)) this.posedAt.delete(key);
  }

  /** Sends one frame if the budget allows it. */
  transmit(entry) {
    const frame = this.frame(entry);
    if (this.tokens < Math.min(frame.byteLength, BURST)) return false;
    this.tokens -= frame.byteLength;
    this.socket.send(frame);
    return true;
  }

  pump() {
    if (this.closed) return;
    const now = Date.now();
    this.tokens = Math.min(
      BURST,
      this.tokens + ((now - this.refilled) / 1000) * RATE,
    );
    this.refilled = now;
    const open = () => (this.socket.bufferedAmount ?? 0) < BUFFERED_LIMIT;
    while (this.urgent.length && this.transmit(this.urgent[0]))
      this.urgent.shift();
    let blocked = this.urgent.length > 0;
    const interval = this.queue.length
      ? POSE_INTERVAL_WITH_DATA
      : POSE_INTERVAL;
    for (const [key, entry] of this.poses) {
      if (blocked) break;
      if (now - (this.posedAt.get(key) ?? -Infinity) < interval) continue;
      if (!open() || !this.transmit(entry)) {
        blocked = true;
        break;
      }
      this.poses.delete(key);
      this.posedAt.set(key, now);
    }
    if (!blocked)
      while (this.queue.length && open() && this.transmit(this.queue[0]))
        this.queue.shift();
    if (
      this.timer === null &&
      (this.urgent.length || this.poses.size || this.queue.length)
    )
      this.timer = setTimeout(() => {
        this.timer = null;
        this.pump();
      }, 50);
  }

  finish() {
    if (this.closed) return;
    this.closed = true;
    clearTimeout(this.timer);
    this.urgent = [];
    this.poses.clear();
    this.queue = [];
    this.onClose?.();
  }

  close() {
    if (this.closed) return;
    // A parting "remove" is a few hundred bytes: send it whatever the budget.
    for (const entry of this.urgent) this.socket.send(this.frame(entry));
    this.finish();
    this.socket.close();
  }
}
