import { json } from "./platform.js";

function waitForPoll(signal) {
  return new Promise((resolve) => {
    const timer = setTimeout(finish, 1000);
    function finish() {
      clearTimeout(timer);
      signal.removeEventListener("abort", finish);
      resolve();
    }
    if (signal.aborted) finish();
    else signal.addEventListener("abort", finish, { once: true });
  });
}

export function startLocalCodexLogin({
  update,
  connect,
  request = json,
  delay = waitForPoll,
  id = crypto.randomUUID(),
}) {
  const path = `/v1/ai/local-codex/login/${id}`;
  const control = new AbortController();
  const signal = control.signal;
  const remove = () => request(path, undefined, "DELETE").catch(() => {});
  let finished = false;
  let started = false;
  const loadCatalog = async () => {
    const providers = await request(
      "/v1/ai/providers",
      undefined,
      "GET",
      signal,
    );
    if (signal.aborted) return false;
    if (
      !providers.some(
        (provider) =>
          provider.transport === "codex" &&
          provider.models.some((model) => model.tools),
      )
    )
      return false;
    connect(providers);
    update({ status: "connected" });
    return true;
  };
  const done = (async () => {
    try {
      update({ status: "starting" });
      let state = await request(path, undefined, "POST");
      started = true;
      if (signal.aborted) {
        await remove();
        return;
      }
      while (["starting", "pending", "verifying"].includes(state.status)) {
        update(state);
        await delay(signal);
        if (signal.aborted) return;
        state = await request(path, undefined, "GET", signal);
        if (signal.aborted) return;
      }
      if (state.status === "connected") {
        update({ status: "verifying" });
        if (!(await loadCatalog()) && !signal.aborted)
          throw new Error("Missing Codex catalog");
        return;
      }
      update(state);
    } catch (error) {
      if (signal.aborted) {
        if (!started) await remove();
        return;
      }
      if (error.status === 409) {
        // A previous attempt may already have connected. Fetch the catalog scoped
        // to this account before treating the conflict as a busy session.
        if ((await loadCatalog().catch(() => false)) || signal.aborted) return;
      }
      if (started || !error.status) void remove();
      const status = { 401: "signedout", 409: "busy", 503: "unavailable" }[
        error.status
      ];
      update({ status: status || "failed" });
    } finally {
      finished = true;
    }
  })();
  return {
    done,
    cancel({ leaving = false } = {}) {
      if (finished || signal.aborted) return;
      control.abort();
      if (leaving) {
        return fetch(path, {
          method: "DELETE",
          credentials: "same-origin",
          keepalive: true,
        }).catch(() => {});
      }
      return remove();
    },
  };
}
