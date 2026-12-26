import { LocalizedError } from "./localization.js";
export const encoder = new TextEncoder();
export function planFailure(reason) {
  switch (reason) {
    case "interrupted":
      return new LocalizedError(
        "Response interrupted. You can continue from the saved step.",
      );
    case "limit":
      return new LocalizedError(
        "The 40-step limit was reached. Continue from the saved result.",
      );
    case "repeated":
      return new LocalizedError(
        "The agent repeated a failed action. Review the last tool result before retrying.",
      );
    case "busy":
      return new LocalizedError(
        "This conversation is already running in another tab.",
      );
    case "oversized":
      return new LocalizedError("The provider response is too large");
    case "runtime":
      return new LocalizedError(
        "The local agent is unavailable. Check the Playground server and try again.",
      );
    case "declined":
      return new LocalizedError(
        "Plan usage is disabled. Reconnect to grant permission.",
      );
    case "limited":
      return new LocalizedError("This app reached a ChatGPT usage limit.");
    case "throttled":
      return new LocalizedError(
        "Too many ChatGPT requests. Wait a moment and try again.",
      );
    case "empty":
      return new LocalizedError(
        "No compatible ChatGPT models were found. Try again or change accounts.",
      );
    case "vision":
      return new LocalizedError(
        "Image attachments are unavailable for this ChatGPT plan model.",
      );
    case "reauthorize":
      return new LocalizedError(
        "Connect your ChatGPT plan before sending a request.",
      );
    default:
      return new LocalizedError("ChatGPT plan is unavailable. Try again.");
  }
}
export const decode = (base64) => new TextDecoder().decode(bytes(base64));
export function bytes(base64) {
  // Avoid materializing an array of single-character strings for large
  // scenes and assets. Keep atob's decoding and invalid-input semantics.
  const raw = atob(base64);
  const result = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) result[i] = raw.charCodeAt(i);
  return result;
}
export function base64(data) {
  let text = "";
  for (let n = 0; n < data.length; n += 32768)
    text += String.fromCharCode(...data.subarray(n, n + 32768));
  return btoa(text);
}
export const encode = (text) => base64(encoder.encode(text));
export async function api(
  path,
  body,
  method = body === undefined ? "GET" : "POST",
  signal,
) {
  if (!path.startsWith("/v1/") || path.includes("..") || path.includes("://"))
    throw new LocalizedError("Invalid API address");
  const send = () =>
    fetch(path, {
      method,
      credentials: "same-origin",
      signal,
      cache: "no-store",
      headers: { "Content-Type": "application/json" },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  let response = await send();
  if (response.status === 401) {
    const refresh = await fetch("/v1/auth/refresh", {
      method: "POST",
      credentials: "same-origin",
      signal,
    });
    if (refresh.ok) response = await send();
  }
  if (!response.ok) {
    const value = await response.json().catch(() => null);
    let error =
      value?.error?.message || value?.reason
        ? new Error(value?.error?.message || value?.reason)
        : new LocalizedError("Server error: {0}", response.status);
    if (path.startsWith("/v1/ai/chatgpt-plan") && value?.planError) {
      error = planFailure(value.planError);
      error.planError = value.planError;
    } else if (
      path === "/v1/ai/chatgpt-plan/generate" &&
      response.status === 429
    ) {
      error = new LocalizedError("This app reached a ChatGPT usage limit.");
    } else if (
      path.startsWith("/v1/ai/") &&
      !path.startsWith("/v1/ai/chatgpt-plan/")
    ) {
      if (response.status === 402)
        error = new LocalizedError(
          "Not enough AI credits for this request. Check your balance in Cloud settings.",
        );
      if (
        response.status === 403 &&
        value?.error?.message === "Active AI entitlement required"
      )
        error = new LocalizedError(
          "Cloud Pro includes 500 AI credits per month. Subscribe to use Ada AI.",
        );
    }
    error.status = response.status;
    if (response.status === 401 && path.startsWith("/v1/workspaces"))
      error.workspaceSessionExpired = true;
    throw error;
  }
  return response;
}
export async function json(path, body, method, signal) {
  const response = await api(path, body, method, signal);
  return response.status === 204 ? null : response.json();
}
export async function stream(body, signal, event) {
  const endpoint =
    body.billingMode === "chatgpt-plan"
      ? "/v1/ai/chatgpt-plan/generate"
      : "/v1/ai/generate";
  const response = await api(endpoint, body, "POST", signal),
    reader = response.body.getReader(),
    decoder = new TextDecoder();
  let pending = "";
  try {
    for (;;) {
      const { value, done } = await reader.read();
      pending += decoder.decode(value, { stream: !done });
      if (pending.length > 2 * 1024 * 1024)
        throw new LocalizedError("The provider response is too large");
      if (done && pending) pending += "\n";
      let end;
      while ((end = pending.indexOf("\n")) >= 0) {
        const line = pending.slice(0, end).trim();
        pending = pending.slice(end + 1);
        if (!line.startsWith("data:")) continue;
        const data = line.slice(5).trim();
        if (data && data !== "[DONE]") await event(JSON.parse(data));
      }
      if (done) break;
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
}
export async function recovery(action, account, project, value) {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open("ada-studio-recovery-v1", 1);
    request.onupgradeneeded = () => request.result.createObjectStore("drafts");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(
          "drafts",
          action === "load" ? "readonly" : "readwrite",
        ),
        store = tx.objectStore("drafts"),
        key = `${account}:${project}`;
      const request =
        action === "load"
          ? store.get(key)
          : action === "save"
            ? store.put(value, key)
            : store.delete(key);
      tx.oncomplete = () => resolve(request.result ?? null);
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}
export function download(name, data, type = "application/zip") {
  const url = URL.createObjectURL(new Blob([data], { type })),
    link = document.createElement("a");
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 30000);
}
export { Preview } from "./preview.js";
