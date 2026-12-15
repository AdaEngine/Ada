import test from "node:test";
import assert from "node:assert/strict";
import { AgentWriteLease } from "../src/collab/agent-write-lease.js";
import { sharedSnapshot } from "../src/collab/protocol.js";
import { GuestSession, HostSession } from "../src/collab/session.js";
import { template } from "../src/documents.js";

const PLAYER = "Sources/Player.ada";
const LEVEL = "Sources/Level.ada";

function hosted(context, leaseClock) {
  const host = new HostSession({
    connection: { send() {}, close() {} },
    peerID: "host",
    name: "Host",
    editing: true,
    leaseClock,
  });
  const leases = new AgentWriteLease(host);
  context.after(() => {
    leases.close();
    host.end();
  });
  return { host, leases };
}

function routed(context) {
  const sent = [];
  const session = {
    editLease(message) {
      sent.push(message);
    },
  };
  const leases = new AgentWriteLease(session);
  context.after(() => leases.close());
  function respond(state, generation, reason) {
    session.onEditLease?.({
      type: "edit.lease",
      request: sent[0].request,
      state,
      generation,
      reason,
    });
  }
  return { leases, sent, respond };
}

test("leases cover the complete operation and release on success and failure", async (context) => {
  const { host, leases } = hosted(context);
  const paths = [PLAYER, LEVEL];
  const response = await leases.run(paths, {}, (lease) => {
    lease.assertHeld();
    assert.equal(
      host.ownsEditLease("host", lease.request, lease.generation, paths),
      true,
    );
    assert.equal(
      host.ownsEditLease("host", lease.request, lease.generation, [PLAYER]),
      false,
    );
    return "applied";
  });
  assert.equal(response, "applied");
  assert.deepEqual(host.editingLocks.leases, []);

  await assert.rejects(
    leases.run(paths, {}, () => {
      throw new Error("validation failed");
    }),
    /validation failed/,
  );
  assert.deepEqual(host.editingLocks.leases, []);
});

test("canceling an overlapping waiter does not cancel the holder or block an unrelated file", async (context) => {
  const { host, leases } = hosted(context);
  let finish;
  const held = leases.run(
    [PLAYER],
    {},
    () =>
      new Promise((resolve) => {
        finish = resolve;
      }),
  );
  const canceled = new AbortController();
  const waiting = [];
  const queued = leases.run(
    [PLAYER],
    {
      signal: canceled.signal,
      onWaiting: (value) => waiting.push(value),
    },
    () => assert.fail("a canceled request must never receive the lease"),
  );
  const rejected = assert.rejects(queued, { name: "AbortError" });

  assert.equal(await leases.run([LEVEL], {}, () => "available"), "available");
  assert.deepEqual(waiting, [true]);
  canceled.abort();
  await rejected;
  assert.deepEqual(waiting, [true, false]);
  assert.deepEqual(host.editingLocks.leases, [
    { peer: "host", paths: [PLAYER] },
  ]);

  finish();
  await held;
  assert.deepEqual(host.editingLocks.leases, []);
});

test("a terminal reply fences a late grant and a late queue reply never hides a current grant", async (context) => {
  const { leases, sent, respond } = routed(context);
  const pending = leases.run([PLAYER], {}, () =>
    assert.fail("a released request must not run"),
  );
  respond("released", 1, "expired");
  respond("granted", 1);
  await assert.rejects(pending, /expired/i);
  assert.deepEqual(sent.at(-1), {
    type: "edit.release",
    request: sent[0].request,
  });

  const other = routed(context);
  let finish;
  const waiting = [];
  const active = other.leases.run(
    [LEVEL],
    {
      onWaiting: (value) => waiting.push(value),
    },
    () =>
      new Promise((resolve) => {
        finish = resolve;
      }),
  );
  other.respond("granted", 2);
  other.respond("queued");
  await new Promise(setImmediate);
  assert.deepEqual(waiting, []);
  finish("applied");
  assert.equal(await active, "applied");
});

test("an expired lease rejects pending work and fences its late commit", async (context) => {
  let now = 0;
  const { host, leases } = hosted(context, () => now);
  let active;
  let finish;
  const write = leases.run([PLAYER], {}, (lease) => {
    active = lease;
    return new Promise((resolve) => {
      finish = resolve;
    });
  });
  await new Promise(setImmediate);
  assert.ok(active);
  const expired = assert.rejects(write, /expired/i);
  now = 20_001;
  host.editLease({
    type: "edit.renew",
    request: active.request,
    generation: active.generation,
  });
  await expired;
  assert.throws(active.assertHeld, /expired/i);
  finish();
  assert.deepEqual(host.editingLocks.leases, []);
});

test("renewal starts before the initial authority window ends and session close stops it", async (context) => {
  context.mock.timers.enable({ apis: ["setInterval", "setTimeout"] });
  const { leases, sent, respond } = routed(context);
  let active;
  const write = leases.run([PLAYER], {}, (lease) => {
    active = lease;
    return new Promise(() => {});
  });
  respond("granted", 1);
  await new Promise(setImmediate);
  assert.ok(active);

  context.mock.timers.tick(12_000);
  assert.deepEqual(sent.at(-1), {
    type: "edit.renew",
    request: sent[0].request,
    generation: 1,
  });
  const closed = assert.rejects(write, /session ended/i);
  leases.close();
  await closed;
  assert.throws(active.assertHeld, /session ended/i);
  assert.deepEqual(sent.at(-1), {
    type: "edit.release",
    request: sent[0].request,
    generation: 1,
  });
  const messages = sent.length;
  context.mock.timers.tick(100_000);
  assert.equal(sent.length, messages);
});

test(
  "an admitted guest leases through the host and releases with its own generation",
  { timeout: 2_000 },
  async (context) => {
    const author = "host";
    const editor = "guest";
    const host = new HostSession({
      connection: {
        send(message) {
          queueMicrotask(() => guest.message(author, message));
        },
        close() {},
      },
      peerID: author,
      name: "Host",
      editing: true,
    });
    const guest = new GuestSession({
      connection: {
        send(message) {
          queueMicrotask(() => host.message(editor, message));
        },
        close() {},
      },
      peerID: editor,
      name: "Guest",
      editing: true,
    });
    const leases = new AgentWriteLease(guest);
    context.after(() => {
      leases.close();
      guest.leave();
      host.end();
    });
    await host.publish(sharedSnapshot(template(3)));
    const ready = new Promise((resolve) => {
      guest.onChange = () => {
        if (guest.editingReady) resolve();
      };
    });
    guest.control({ kind: "ready", peerID: author });
    await new Promise(setImmediate);
    host.admit(editor);
    await ready;

    await leases.run([PLAYER], {}, (lease) => {
      lease.assertHeld();
      assert.equal(
        host.ownsEditLease(editor, lease.request, lease.generation, [PLAYER]),
        true,
      );
      assert.equal(
        host.ownsEditLease(author, lease.request, lease.generation, [PLAYER]),
        false,
      );
    });
    await new Promise(setImmediate);
    assert.deepEqual(host.editingLocks.leases, []);
    assert.deepEqual(guest.editingLocks.leases, []);
  },
);
