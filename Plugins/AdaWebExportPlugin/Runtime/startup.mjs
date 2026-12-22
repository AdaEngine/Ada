// Stream the original response whenever possible. Encoded Content-Length is
// the size on the wire, while a fetch body has already been decompressed.
export async function compileEngine(response, progress) {
  if (!response.ok) throw new Error(`Failed to fetch WebAssembly: HTTP ${response.status}`);
  const mime = response.headers.get("content-type")?.trim().toLowerCase();
  if (!WebAssembly.compileStreaming || mime !== "application/wasm" || !response.body) {
    return WebAssembly.compile(await response.arrayBuffer());
  }
  const total = Number(response.headers.get("content-length"));
  if (!progress || !Number.isSafeInteger(total) || total < 1 ||
      response.headers.has("content-encoding") || typeof TransformStream === "undefined") {
    return WebAssembly.compileStreaming(response);
  }
  let received = 0, last = -1;
  const stream = response.body.pipeThrough(new TransformStream({
    transform(chunk, controller) {
      controller.enqueue(chunk);
      received += chunk.byteLength;
      const percent = Math.floor(100 * received / total);
      if (percent !== last && received <= total) {
        last = percent;
        progress(received, total);
      }
    },
  }));
  return WebAssembly.compileStreaming(new Response(stream, { headers: response.headers }));
}

// Fetch concurrently, but keep the manifest's order for mounting and shader checks.
export async function fetchResources(manifest, read, progress) {
  const files = new Array(manifest.length);
  const controller = new AbortController();
  const { signal } = controller;
  let next = 0, done = 0;
  async function worker() {
    while (!signal.aborted && next < manifest.length) {
      const index = next++;
      const { url } = manifest[index];
      const response = await read(url, { signal });
      if (!response.ok) throw new Error(`Missing resource ${url}: HTTP ${response.status}`);
      files[index] = new Uint8Array(await response.arrayBuffer());
      if (!signal.aborted) progress?.(++done, manifest.length);
    }
  }
  try {
    await Promise.all(Array.from({ length: Math.min(manifest.length, 5) }, worker));
    return files;
  } catch (error) {
    controller.abort();
    throw error;
  }
}
