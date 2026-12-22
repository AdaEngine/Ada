import { LocalizedError } from "./localization.js";

// Users supply the whole API base including any gateway prefix and version.
export function endpointBase(value) {
  const raw = value.trim();
  if (
    !/^https:\/\/[^/?#]+\/[^?#]+$/i.test(raw) ||
    /[\s\\?#]|^https:\/\/[^/]*@/i.test(raw)
  )
    return "";
  try {
    const url = new URL(raw);
    if (
      url.username ||
      url.password ||
      !/\/v\d+(?:[a-z]+\d*)?\/*$/i.test(url.pathname)
    )
      return "";
    return url.href.replace(/\/+$/, "");
  } catch {
    return "";
  }
}

export function endpointFailure() {
  return new LocalizedError(
    "Request failed. Choose a chat model that supports tools and try again.",
  );
}

function catalogError() {
  return new LocalizedError(
    "Invalid model list. Check the API endpoint and format.",
  );
}

export async function withDeadline(signal, ms, run) {
  const timeout = AbortSignal.timeout(ms);
  const combined = AbortSignal.any([signal, timeout]);
  try {
    combined.throwIfAborted();
    const result = await run(combined);
    combined.throwIfAborted();
    return result;
  } catch (error) {
    signal.throwIfAborted();
    if (timeout.aborted)
      throw new LocalizedError("Connection timed out. Try again.");
    if (error instanceof LocalizedError) throw error;
    throw new LocalizedError(
      "Cannot reach the endpoint. Check the URL, network and browser access (CORS).",
    );
  }
}

export async function endpointRequest(
  { base, format, key },
  path,
  signal,
  body,
) {
  if (
    !base ||
    endpointBase(base) !== base ||
    !key.trim() ||
    !["openai", "anthropic"].includes(format)
  )
    throw new LocalizedError("Check the API endpoint and key.");
  const headers =
    format === "openai"
      ? { Authorization: "Bearer " + key }
      : { "x-api-key": key, "anthropic-version": "2023-06-01" };
  if (new URL(base).hostname === "api.anthropic.com" && format === "anthropic")
    headers["anthropic-dangerous-direct-browser-access"] = "true";
  if (body) headers["Content-Type"] = "application/json";
  signal.throwIfAborted();
  const response = await fetch(base + path, {
    method: body ? "POST" : "GET",
    signal,
    headers,
    body: body ? JSON.stringify(body) : undefined,
    credentials: "omit",
    referrerPolicy: "no-referrer",
    redirect: "error",
    cache: "no-store",
  });
  if (response.ok && response.body) return response.body;
  void response.body?.cancel().catch(() => {});
  if ([401, 403].includes(response.status))
    throw new LocalizedError(
      "Access denied. Check the key and its permissions.",
    );
  if (response.status === 429)
    throw new LocalizedError("Too many requests. Try again later.");
  throw body
    ? endpointFailure()
    : new LocalizedError(
        "Cannot list models. Check the API endpoint and format.",
      );
}

export async function* readText(stream, signal, limit, failure) {
  const reader = stream.getReader();
  const decoder = new TextDecoder();
  const cancel = () => {
    void reader.cancel().catch(() => {});
  };
  signal.addEventListener("abort", cancel, { once: true });
  try {
    while (true) {
      signal.throwIfAborted();
      const { value, done } = await reader.read();
      signal.throwIfAborted();
      if (done) break;
      limit -= value.byteLength;
      if (limit < 0) throw failure();
      yield decoder.decode(value, { stream: true });
    }
    yield decoder.decode();
  } finally {
    signal.removeEventListener("abort", cancel);
    cancel();
    reader.releaseLock();
  }
}

function label(value) {
  return (
    typeof value === "string" &&
    value.length <= 256 &&
    value.trim() &&
    !/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/.test(value)
  );
}

export function discoverModels(endpoint, signal) {
  return withDeadline(signal, 15000, async (active) => {
    const models = new Map(),
      cursors = new Set();
    let path = "/models";
    for (let page = 0; page < 10; page++) {
      const body = await endpointRequest(endpoint, path, active);
      let text = "";
      for await (const part of readText(body, active, 2_000_000, catalogError))
        text += part;
      let list;
      try {
        list = JSON.parse(text);
      } catch {
        throw catalogError();
      }
      if (!Array.isArray(list?.data)) throw catalogError();
      for (const entry of list.data) {
        const id = entry?.id;
        if (!label(id) || id.trim() !== id || models.has(id)) continue;
        const title = label(entry.display_name) ? entry.display_name : id;
        if (id.includes(endpoint.key) || title.includes(endpoint.key))
          throw catalogError();
        const tools =
          entry.tools !== false &&
          entry.capabilities?.tools !== false &&
          (!Array.isArray(entry.supported_parameters) ||
            entry.supported_parameters.includes("tools"));
        models.set(id, {
          id,
          title,
          tools,
          vision: entry.vision === true || entry.capabilities?.vision === true,
        });
        if (models.size > 5000) throw catalogError();
      }
      if (!list.has_more) {
        if (!models.size)
          throw new LocalizedError(
            "No models found. Check the key and endpoint.",
          );
        if (![...models.values()].some((m) => m.tools))
          throw new LocalizedError("Choose a model that supports tools");
        return [...models.values()];
      }
      if (
        endpoint.format !== "anthropic" ||
        !label(list.last_id) ||
        cursors.has(list.last_id)
      )
        throw catalogError();
      cursors.add(list.last_id);
      path = "/models?after_id=" + encodeURIComponent(list.last_id);
    }
    throw catalogError();
  });
}
