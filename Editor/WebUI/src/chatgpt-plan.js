import { LocalizedError } from "./localization.js";
import { json } from "./platform.js";

const endpoint = "/v1/ai/chatgpt-plan";
const attemptID = /^[A-Za-z0-9_-]{1,128}$/;
const unavailable = () =>
  new LocalizedError("ChatGPT plan is unavailable. Try again.");
export const chatGPTUsageURL = "https://chatgpt.com/settings/usage";

export class ChatGPTPlan {
  status = null;
  phase = null;
  firstConnection = false;
  error = null;
  #operation;
  #owner;

  constructor(studio, request = json) {
    this.studio = studio;
    this.request = request;
  }

  get busy() {
    return this.phase !== null;
  }

  get enabled() {
    return (
      this.studio.config?.chatGPTPlan === true &&
      Boolean(this.studio.account?.id)
    );
  }

  get connection() {
    return this.enabled && this.#owner === this.studio.account.id
      ? this.status
      : null;
  }

  async #update(owner, signal) {
    const value = await this.request(endpoint, undefined, "GET", signal);
    signal.throwIfAborted();
    if (!this.enabled || this.studio.account.id !== owner) throw unavailable();
    if (
      value?.accountID !== owner ||
      !["disconnected", "connected", "declined", "limited"].includes(
        value?.status,
      ) ||
      (value.account !== undefined && typeof value.account !== "string") ||
      (value.status === "connected" &&
        (typeof value.connectionID !== "string" ||
          !attemptID.test(value.connectionID)))
    ) {
      throw unavailable();
    }
    if (
      value.status === "connected" &&
      value.connectionID !== this.connection?.connectionID
    ) {
      const providers = await this.request(
        "/v1/ai/providers",
        undefined,
        "GET",
        signal,
      );
      signal.throwIfAborted();
      if (
        !this.enabled ||
        this.studio.account.id !== owner ||
        !Array.isArray(providers)
      )
        throw unavailable();
      this.studio.providers = [
        ...this.studio.providers.filter(
          (provider) => provider.transport !== "chatgpt-plan",
        ),
        ...providers.filter(
          (provider) =>
            provider?.transport === "chatgpt-plan" &&
            provider.hosted === true &&
            typeof provider.id === "string" &&
            Array.isArray(provider.models),
        ),
      ];
    }
    signal.throwIfAborted();
    if (!this.enabled || this.studio.account.id !== owner) throw unavailable();
    this.#owner = owner;
    this.status = {
      status: value.status,
      account: value.account,
      connectionID: value.connectionID,
    };
  }

  async #run(phase, action) {
    if (!this.enabled || this.busy) return;
    const owner = this.studio.account.id;
    const controller = new AbortController();
    this.#operation = controller;
    this.phase = phase;
    this.error = null;
    this.studio.emit();
    try {
      await action(owner, controller.signal);
    } catch (error) {
      if (!controller.signal.aborted && this.studio.account?.id === owner)
        this.error = error instanceof LocalizedError ? error : unavailable();
    } finally {
      this.#operation = undefined;
      this.phase = null;
      this.studio.emit();
    }
  }

  refresh() {
    return this.#run("refresh", (owner, signal) => this.#update(owner, signal));
  }

  async requireConnection() {
    if (!this.enabled || this.busy) throw unavailable();
    const owner = this.studio.account.id;
    const signal = AbortSignal.timeout(30_000);
    // Admission runs on every turn, so an expired or revoked connection cannot
    // silently route through another account or a different billing mode.
    try {
      await this.#update(owner, signal);
    } catch {
      this.status = null;
      this.studio.emit();
      throw unavailable();
    }
    this.studio.emit();
    if (this.status.status !== "connected")
      throw new LocalizedError(
        "Connect your ChatGPT plan before sending a request.",
      );
    return { connectionID: this.status.connectionID, accountID: owner };
  }

  connect(win = window) {
    if (!this.enabled || this.busy) return;
    const popup = win.open(
      "about:blank",
      "_blank",
      "popup,width=580,height=720",
    );
    if (!popup) {
      this.error = new LocalizedError(
        "Allow the ChatGPT sign-in popup and try again.",
      );
      this.studio.emit();
      return;
    }
    return this.#run("authorize", async (owner, cancel) => {
      const previous = this.connection?.status;
      let attempt;
      let completed = false;
      const signal = AbortSignal.any([cancel, AbortSignal.timeout(300_000)]);
      try {
        popup.opener = null;
        const value = await this.request(
          endpoint + "/attempts",
          { platform: "web", accountID: owner },
          "POST",
          signal,
        );
        if (
          value?.accountID !== owner ||
          typeof value.id !== "string" ||
          !attemptID.test(value.id)
        )
          throw unavailable();
        attempt = endpoint + "/attempts/" + value.id;
        const url = new URL(value.authorizationURL);
        if (
          url.origin !== win.location.origin ||
          url.username ||
          url.password ||
          url.pathname !== endpoint + "/authorize" ||
          url.hash ||
          !this.enabled ||
          this.studio.account.id !== owner ||
          popup.closed
        ) {
          throw unavailable();
        }
        popup.location.replace(url.href);
        while (!signal.aborted) {
          const result = await this.request(attempt, undefined, "GET", signal);
          if (
            !this.enabled ||
            this.studio.account.id !== owner ||
            result?.accountID !== owner
          )
            throw unavailable();
          if (result?.status === "complete") {
            completed = true;
            await this.#update(owner, signal);
            this.firstConnection =
              previous !== "connected" &&
              previous !== "limited" &&
              this.status.status === "connected";
            return;
          }
          if (result?.status !== "pending")
            throw new LocalizedError(
              "ChatGPT authorization was cancelled or expired.",
            );
          await new Promise((resolve) => win.setTimeout(resolve, 750));
        }
        throw new LocalizedError(
          "ChatGPT authorization was cancelled or expired.",
        );
      } finally {
        popup.close();
        if (
          attempt &&
          !completed &&
          this.enabled &&
          this.studio.account.id === owner
        )
          await this.request(
            attempt,
            { accountID: owner },
            "DELETE",
            AbortSignal.timeout(5_000),
          ).catch(() => {});
      }
    });
  }

  dismissConfirmation() {
    this.firstConnection = false;
    this.studio.emit();
  }

  cancel() {
    if (this.phase === "authorize") this.#operation?.abort();
  }

  disconnect() {
    return this.#run("disconnect", async (owner, signal) => {
      this.firstConnection = false;
      await this.request(endpoint, { accountID: owner }, "DELETE", signal);
      signal.throwIfAborted();
      if (this.enabled && this.studio.account.id === owner) this.status = null;
      await this.#update(owner, signal);
    });
  }
}
