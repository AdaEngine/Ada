import { GitHubRepository } from "./github-repository.js";
import { LocalizedError } from "./localization.js";

const endpoint = "/v1/auth/github/repository";
const callbackType = "ada-playground-github-authorization";
const nonce = () =>
  btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");

async function authorizationRequest(path, body) {
  const response = await fetch(endpoint + path, {
    method: body ? "POST" : "GET",
    credentials: "omit",
    cache: "no-store",
    redirect: "error",
    referrerPolicy: "no-referrer",
    ...(body
      ? {
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(body),
        }
      : {}),
  }).catch(() => null);
  if (!response?.ok)
    throw new LocalizedError("GitHub authorization is unavailable. Try again");
  return response.json();
}

export class GitHubAuthorization {
  #session = null;

  access = () => (this.#session?.expires > Date.now() ? this.#session : null);

  async connect(win = window) {
    const popup = win.open(
      "about:blank",
      "_blank",
      "popup,width=580,height=720",
    );
    if (!popup)
      throw new LocalizedError("Allow the GitHub sign-in popup and try again");
    const state = nonce();
    const verifier = nonce();
    try {
      const config = await authorizationRequest("");
      const redirect = new URL(config.redirectURI);
      if (
        redirect.origin !== win.location.origin ||
        redirect.pathname !== "/projects" ||
        redirect.search ||
        redirect.hash ||
        !/^[a-zA-Z0-9_]+$/.test(config.clientID || "")
      )
        throw new LocalizedError(
          "GitHub authorization is unavailable. Try again",
        );
      const digest = new Uint8Array(
        await crypto.subtle.digest(
          "SHA-256",
          new TextEncoder().encode(verifier),
        ),
      );
      const challenge = btoa(String.fromCharCode(...digest))
        .replace(/\+/g, "-")
        .replace(/\//g, "_")
        .replace(/=+$/, "");
      const params = new URLSearchParams({
        client_id: config.clientID,
        redirect_uri: redirect.href,
        state,
        code_challenge: challenge,
        code_challenge_method: "S256",
        scope: "offline_access",
        prompt: "select_account",
      });
      const code = await new Promise((resolve, reject) => {
        const finish = (error, code) => {
          win.removeEventListener("message", receive);
          win.clearTimeout(timeout);
          win.clearInterval(poll);
          if (error) reject(error);
          else resolve(code);
        };
        const receive = (event) => {
          if (
            event.origin !== redirect.origin ||
            event.source !== popup ||
            event.data?.type !== callbackType
          )
            return;
          const { state: returnedState, code } = event.data;
          if (
            returnedState !== state ||
            typeof code !== "string" ||
            !/^[A-Za-z0-9_.-]{1,256}$/.test(code)
          )
            finish(
              new LocalizedError(
                "GitHub authorization was cancelled or expired",
              ),
            );
          else finish(null, code);
        };
        const failure = () =>
          finish(
            new LocalizedError("GitHub authorization was cancelled or expired"),
          );
        const timeout = win.setTimeout(failure, 10 * 60 * 1000);
        const poll = win.setInterval(() => {
          if (popup.closed) failure();
        }, 500);
        win.addEventListener("message", receive);
        popup.location.replace(
          `https://github.com/login/oauth/authorize?${params}`,
        );
      });
      const value = await authorizationRequest("/exchange", { code, verifier });
      if (
        typeof value.token !== "string" ||
        !value.token ||
        !Number.isSafeInteger(value.expiresIn) ||
        value.expiresIn <= 0 ||
        value.expiresIn > 28_800
      )
        throw new LocalizedError(
          "GitHub authorization is unavailable. Try again",
        );
      const access = {
        token: value.token,
        expires: Date.now() + value.expiresIn * 1000,
      };
      const user = await new GitHubRepository({ access: () => access }).api(
        "/user",
      );
      if (!Number.isSafeInteger(user.id))
        throw new LocalizedError(
          "GitHub authorization is unavailable. Try again",
        );
      this.#session = { ...access, identity: String(user.id) };
    } finally {
      popup.close();
    }
  }
}

export function finishGitHubAuthorization(win = window) {
  const url = new URL(win.location.href);
  if (
    url.pathname !== "/projects" ||
    !url.searchParams.has("state") ||
    !(url.searchParams.has("code") || url.searchParams.has("error"))
  )
    return false;
  win.history.replaceState({}, "", "/projects");
  if (!win.opener) return false;
  win.opener.postMessage(
    {
      type: callbackType,
      state: url.searchParams.get("state"),
      code: url.searchParams.get("code"),
    },
    url.origin,
  );
  return true;
}
