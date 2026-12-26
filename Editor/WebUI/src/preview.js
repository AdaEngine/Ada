import { t, LocalizedError } from "./localization.js";

const cancelled = () =>
  new DOMException(t("Scene update cancelled"), "AbortError");

export function previewConfig(config, repository) {
  if (!repository) return config;
  const runtime = repository.runtime;
  if (!runtime?.enabled || !runtime.previewURL)
    throw new LocalizedError("Browser Studio is not enabled on this server.");
  return runtime;
}

function startupProgress(data, activeRevision) {
  const { revision, phase, completed, total } = data;
  if (
    !activeRevision ||
    revision !== activeRevision ||
    !["engine", "graphics", "resources", "frame"].includes(phase)
  )
    return;
  const counted = total !== undefined || completed !== undefined;
  if (
    counted &&
    (!["engine", "resources"].includes(phase) ||
      !Number.isSafeInteger(completed) ||
      !Number.isSafeInteger(total) ||
      completed < 0 ||
      total < 1 ||
      completed > total)
  )
    return;
  return counted ? { phase, completed, total } : { phase };
}

/** One AdaEngine instance per open project; snapshots replace its scene, not its renderer. */
export class Preview {
  frame = null;
  host = null;
  epoch = 0;
  sequence = 0;
  pending = new Map();
  ready = false;
  hasFrame = false;
  startup = null;
  startupRevision = null;
  queue = Promise.resolve();
  key = "";
  requestedKey = "";
  loading = null;
  cancelMount = null;
  editorRevision = null;
  measuringFrameRate = false;

  constructor(
    changed,
    debugFrameRate = typeof __STUDIO_DEBUG_FPS__ !== "undefined" &&
      __STUDIO_DEBUG_FPS__,
    testSession = false,
  ) {
    this.changed = changed;
    this.debugFrameRate = debugFrameRate;
    this.testSession = testSession;
    this.receive = (event) => {
      if (
        event.source !== this.frame?.contentWindow ||
        event.origin !== this.origin ||
        event.data?.protocol !== "ada-studio-preview-v1"
      )
        return;
      if (event.data.event === "startup-progress") {
        const progress = startupProgress(event.data, this.startupRevision);
        if (!progress) return;
        this.startup = progress;
        this.onStartup?.(this.startup);
        return;
      }
      if (event.data.event === "startup-error") {
        this.clearStartup();
        const error = event.data.message
          ? new Error(String(event.data.message).slice(0, 2000))
          : new LocalizedError("Player startup failed");
        for (const entry of this.pending.values()) entry.reject(error);
        this.pending.clear();
        this.ready = false;
        this.startupError = error;
        this.changed("error");
        return;
      }
      if (event.data.event === "editor") {
        if (this.ready && event.data.revision === this.editorRevision)
          this.onEditorEvent?.(event.data.type, event.data.value);
        return;
      }
      if (event.data.event === "runtime-diagnostics") {
        if (
          event.data.revision === this.editorRevision &&
          Array.isArray(event.data.diagnostics)
        )
          this.onDiagnostics?.(
            event.data.diagnostics
              .slice(-30)
              .map((value) => String(value).slice(0, 2000)),
          );
        return;
      }
      if (event.data.event === "frame-rate") {
        const { fps, frameTime, revision } = event.data;
        if (
          this.ready &&
          this.measuringFrameRate &&
          revision === this.editorRevision &&
          (fps === null || (Number.isSafeInteger(fps) && fps >= 0))
        ) {
          this.onFrameRate?.(fps);
          this.onFrameTiming?.({
            fps,
            frameTime:
              Number.isFinite(frameTime) && frameTime > 0 ? frameTime : null,
          });
        }
        return;
      }
      const entry = this.pending.get(event.data.id);
      if (!entry) return;
      this.pending.delete(event.data.id);
      event.data.error
        ? entry.reject(new Error(event.data.error))
        : entry.resolve(event.data.value);
    };
    window.addEventListener("message", this.receive);
  }

  dispose() {
    this.stop();
    window.removeEventListener("message", this.receive);
  }

  clearStartup() {
    this.startupRevision = null;
    if (!this.startup) return;
    this.startup = null;
    this.onStartup?.(null);
  }

  stop() {
    ++this.epoch;
    this.clearStartup();
    ++this.sequence;
    this.cancelMount?.();
    this.cancelMount = null;
    this.frame?.remove();
    this.frame = null;
    this.ready = false;
    this.measuringFrameRate = false;
    this.onFrameRate?.(null);
    this.onFrameTiming?.(null);
    this.editorRevision = null;
    this.hasFrame = false;
    this.key = "";
    this.requestedKey = "";
    this.loading = null;
    this.startupError = null;
    for (const entry of this.pending.values()) entry.reject(cancelled());
    this.pending.clear();
    this.queue = Promise.resolve();
    this.changed("idle");
  }

  load(snapshot, config, editMode = false, cameras) {
    const key = JSON.stringify({ files: snapshot.files, editMode });
    if (this.loading && this.requestedKey === key) return this.loading;
    const epoch = this.epoch,
      sequence = ++this.sequence;
    this.clearStartup();
    this.requestedKey = key;
    const active = () => {
      if (epoch !== this.epoch || sequence !== this.sequence) throw cancelled();
    };
    const work = async () => {
      active();
      if (this.startupError) throw this.startupError;
      if (this.ready && this.key === key) return;
      this.ready = false;
      this.measuringFrameRate = false;
      this.onFrameRate?.(null);
      this.onFrameTiming?.(null);
      this.changed("loading");
      if (!this.frame) await this.mount(config);
      active();
      if (this.startupError) throw this.startupError;
      const revision = crypto.randomUUID();
      const debugFrameRate = this.debugFrameRate && !editMode;
      if (!this.hasFrame) this.startupRevision = revision;
      await this.message("load", {
        formatVersion: 1,
        title: snapshot.title,
        files: snapshot.files,
        editMode,
        revision,
        ...(cameras && { cameras }),
        ...(this.testSession && {
          testSession: true,
          fixedTicks: this.testSession.fixedTicks,
          testSuite: this.testSession.suite,
        }),
        ...(debugFrameRate ? { debugFrameRate } : {}),
      });
      if (epoch !== this.epoch) throw cancelled();
      this.hasFrame = true;
      this.key = key;
      this.editorRevision = revision;
      active();
      this.measuringFrameRate = debugFrameRate;
      this.ready = true;
      this.changed("ready");
    };
    const result = this.queue.catch(() => {}).then(work);
    this.queue = result;
    this.loading = result;
    const clear = () => {
      if (this.loading === result) {
        this.clearStartup();
        this.loading = null;
      }
    };
    result.then(clear, clear);
    return result;
  }

  async measureEditorFrames(enabled, revision) {
    if (
      !this.ready ||
      revision !== this.editorRevision ||
      enabled === this.measuringFrameRate
    )
      return;
    this.measuringFrameRate = enabled;
    if (!enabled) this.onFrameTiming?.(null);
    try {
      await this.message("view-telemetry", { enabled, revision });
    } catch {
      // Older fixed Players can still display editor overlays.
    }
  }

  async mount(config) {
    if (!navigator.gpu)
      throw new LocalizedError(
        "A WebGPU browser is required for the scene. Panels and code remain available.",
      );
    if (!this.host)
      throw new LocalizedError("The scene viewport is not ready yet.");
    const url = new URL(config.previewURL);
    const local = (host) => ["localhost", "127.0.0.1", "[::1]"].includes(host);
    const loopback =
      location.protocol === "http:" &&
      url.protocol === "http:" &&
      local(location.hostname) &&
      local(url.hostname);
    if (
      (url.protocol !== "https:" && !loopback) ||
      url.hostname === location.hostname ||
      url.username ||
      url.password
    )
      throw new LocalizedError("The scene requires a separate secure host.");
    this.origin = url.origin;
    url.hash = new URLSearchParams({ studioParent: location.origin });
    const frame = document.createElement("iframe");
    this.frame = frame;
    frame.title = t("AdaEngine — scene and game preview");
    if (this.testSession) {
      frame.tabIndex = -1;
      Object.assign(frame.style, {
        width: "100%",
        height: "100%",
        border: "0",
      });
    }
    frame.setAttribute(
      "sandbox",
      "allow-scripts allow-same-origin allow-pointer-lock",
    );
    frame.allow = "autoplay; fullscreen";
    frame.referrerPolicy = "no-referrer";
    const mounted = new Promise((resolve, reject) => {
      const timer = setTimeout(
        () => reject(new LocalizedError("AdaPlayer did not respond")),
        30000,
      );
      this.cancelMount = () => {
        clearTimeout(timer);
        reject(cancelled());
      };
      frame.onload = () => {
        clearTimeout(timer);
        resolve();
      };
      frame.onerror = () => {
        clearTimeout(timer);
        reject(new LocalizedError("Could not open AdaPlayer"));
      };
    });
    frame.src = url;
    this.host.append(frame);
    await mounted;
    this.cancelMount = null;
  }

  message(type, payload) {
    // The iframe exists before WASM installs the tool bridge. Inspection may
    // still work after a scene error, but must never cross a project switch.
    if (type === "agent-tool" && this.loading) {
      const epoch = this.epoch;
      const inspect = () => {
        if (epoch !== this.epoch) throw cancelled();
        return this.message(type, payload);
      };
      return this.loading.then(inspect, inspect);
    }
    if (!this.frame) throw new LocalizedError("The scene has not loaded yet.");
    const id = crypto.randomUUID();
    return new Promise((resolve, reject) => {
      const timer = setTimeout(
        () => {
          this.pending.delete(id);
          reject(new LocalizedError("AdaPlayer is not responding"));
        },
        type === "load"
          ? 120000
          : payload?.name === "script-tests"
            ? 95000
            : 30000,
      );
      this.pending.set(id, {
        resolve: (value) => {
          clearTimeout(timer);
          resolve(value);
        },
        reject: (error) => {
          clearTimeout(timer);
          reject(error);
        },
      });
      this.frame.contentWindow.postMessage(
        { protocol: "ada-studio-preview-v1", id, type, payload },
        this.origin,
      );
    });
  }
}
