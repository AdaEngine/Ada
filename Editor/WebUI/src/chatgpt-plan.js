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
    this.request = async (...args) => {
      const owner = studio.account?.id;
      try {
        return await request(...args);
      } catch (error) {
        if (
          this.local &&
          error.status === 401 &&
          studio.account?.id === owner &&
          !args[3]?.aborted
        ) {
          studio.status = "signedout";
          studio.clearAssistantCredentials?.();
          studio.emit();
          throw new LocalizedError("Sign in again");
        }
        throw error;
      }
    };
  }

  get busy() {
    return this.phase !== null;
  }

  get otherProviders() {
    return this.studio.providers.filter(
      (provider) => provider.transport !== "chatgpt-plan",
    );
  }

  get local() {
    return this.studio.config?.localChatGPTPlan === true;
  }

  reset() {
    this.#operation?.abort();
    this.#operation = undefined;
    this.phase = this.error = this.status = null;
    this.firstConnection = false;
    this.#owner = undefined;
  }

  get enabled() {
    return (
      this.studio.config?.chatGPTPlan === true &&
      (!this.local || this.studio.status !== "signedout") &&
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
    if (this.local) {
      const { connectionID, status, account, registered } = value;
      const changed = connectionID !== this.connection?.connectionID;
      this.#owner = owner;
      this.status = { connectionID, status, account, registered };
      if (Array.isArray(value.alternatives))
        this.status.alternatives = value.alternatives.map(
          ({ id, account }) => ({ id, account }),
        );
      if (changed || status !== "connected") {
        if (status !== "connected") this.firstConnection = false;
        this.studio.providers = this.otherProviders;
        if (this.studio.billingMode === "chatgpt-plan")
          this.studio.modelID = "";
      }
      if (
        status !== "connected" ||
        this.studio.providers.some(
          (p) =>
            p.transport === "chatgpt-plan" &&
            p.connectionID === connectionID &&
            p.models.length,
        )
      )
        return;
      const provider = await this.request(
        endpoint + "/models",
        { accountID: owner, connectionID },
        "POST",
        signal,
      );
      signal.throwIfAborted();
      if (
        this.connection?.connectionID !== connectionID ||
        provider?.connectionID !== connectionID ||
        provider.transport !== "chatgpt-plan" ||
        provider.hosted !== true ||
        !Array.isArray(provider.models) ||
        !provider.models.some((m) => m.tools)
      )
        throw unavailable();
      this.studio.providers = [...this.otherProviders, provider];
      return;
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
        ...this.otherProviders,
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
      if (!controller.signal.aborted && this.studio.account?.id === owner) {
        if (
          this.local &&
          phase !== "authorize" &&
          error.planError === "reauthorize"
        ) {
          this.status = { status: "disconnected", registered: true };
          this.firstConnection = false;
          this.studio.providers = this.otherProviders;
        }
        this.error = error instanceof LocalizedError ? error : unavailable();
      }
    } finally {
      if (this.#operation === controller) {
        this.#operation = undefined;
        this.phase = null;
        this.studio.emit();
      }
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
    } catch (error) {
      this.status = null;
      this.studio.emit();
      throw error instanceof LocalizedError ? error : unavailable();
    }
    this.studio.emit();
    if (this.status.status !== "connected")
      throw new LocalizedError(
        "Connect your ChatGPT plan before sending a request.",
      );
    return { connectionID: this.status.connectionID, accountID: owner };
  }

  async checkTurn(expected, signal) {
    const value = await this.request(endpoint, undefined, "GET", signal);
    if (
      value?.status !== "connected" ||
      value.accountID !== expected.accountID ||
      value.connectionID !== expected.connectionID ||
      this.connection?.connectionID !== expected.connectionID
    )
      throw new LocalizedError(
        "Connect your ChatGPT plan before sending a request.",
      );
  }

  connect(win = window, newAccount = false, registration) {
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
          {
            platform: "web",
            accountID: owner,
            ...(this.local && { newAccount, registration }),
          },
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
          let result = await this.request(attempt, undefined, "GET", signal);
          signal.throwIfAborted();
          if (this.local && popup.closed)
            throw new LocalizedError(
              "ChatGPT authorization was cancelled or expired.",
            );
          if (
            !this.enabled ||
            this.studio.account.id !== owner ||
            result?.accountID !== owner
          )
            throw unavailable();
          if (this.local && result.status === "authorized") {
            result = await this.request(
              attempt,
              { accountID: owner },
              "POST",
              signal,
            );
            if (result?.accountID !== owner) throw unavailable();
          }
          if (this.local && result.status === "declined")
            throw new LocalizedError(
              "Plan usage is disabled. Reconnect to grant permission.",
            );
          if (result?.status === "complete") {
            completed = true;
            if (this.local)
              this.firstConnection = result.firstConnection === true;
            await this.#update(owner, signal);
            if (!this.local)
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
          (this.local || (this.enabled && this.studio.account.id === owner))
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
      const result = await this.request(
        endpoint,
        {
          accountID: owner,
          ...(this.local && { connectionID: this.connection?.connectionID }),
        },
        "DELETE",
        signal,
      );
      signal.throwIfAborted();
      if (this.enabled && this.studio.account.id === owner) this.status = null;
      await this.#update(owner, signal);
      if (result?.revoked === false)
        throw new LocalizedError(
          "Signed out locally. Confirm disconnection in ChatGPT settings.",
        );
    });
  }
}
