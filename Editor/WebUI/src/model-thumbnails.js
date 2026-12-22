import { template, file, scene, scenePath } from "./documents.js";
import { encode } from "./platform.js";
import { stringifySceneValue } from "./scene-codec.js";
import { contentKey } from "./project-files.js";

/** A private project that shows one model, never the user's scene. */
export function modelScene(path, data) {
  const snapshot = template(3, "Thumbnail", { empty: true });
  const value = scene(snapshot);
  const entityID = crypto.randomUUID();
  value.entities.push({
    id: entityID,
    name: "Model",
    enabled: true,
    parent: null,
    components: {
      "AdaTransform.Transform": {
        position: [0, 0, 0],
        scale: [1, 1, 1],
        rotation: [0, 0, 0, 1],
      },
      "AdaScene.Model3DSource": {
        source: "@res://" + path.slice("Assets/".length),
        animation: "",
        autoplay: false,
        repeats: true,
      },
    },
  });
  file(snapshot, scenePath(snapshot)).data = encode(
    stringifySceneValue(value, 2),
  );
  snapshot.files.push({ path, data });
  return { snapshot, entityID };
}

/**
 * Renders model files one at a time with a Player of its own, which is
 * released once nothing has been asked of it for a while.
 */
export class ModelThumbnails {
  cache = new Map();
  queue = Promise.resolve();
  pending = 0;
  player = null;
  playerURL = null;
  timer = null;

  constructor(
    createPlayer,
    { config = () => ({}), idle = 20_000, settle = 2000 } = {},
  ) {
    this.createPlayer = createPlayer;
    this.config = config;
    this.idle = idle;
    // A fresh engine shows a camera change late, while it still builds shaders.
    this.settle = settle;
  }

  /**
   * The picture of a model file. A request whose `signal` aborts before its
   * turn comes is dropped, unless someone else still wants the same picture.
   */
  async render(path, data, signal) {
    if (signal?.aborted) throw signal.reason;
    const config = this.config();
    const key = JSON.stringify([config.previewURL, contentKey(data)]);
    let entry = this.cache.get(key);
    if (!entry) {
      if (!path.startsWith("Assets/"))
        return Promise.reject(new Error("Models are shown from Assets"));
      entry = { interest: 0 };
      this.pending++;
      clearTimeout(this.timer);
      entry.result = this.queue.then(() => {
        if (entry.interest <= 0) throw new Error("No longer needed");
        return this.draw(path, data, config);
      });
      this.queue = entry.result
        .catch(() => {})
        .then(() => {
          if (--this.pending === 0)
            this.timer = setTimeout(() => this.release(), this.idle);
        });
      // A failure is retried the next time it is asked for.
      entry.result.catch(
        () => this.cache.get(key) === entry && this.cache.delete(key),
      );
      this.cache.set(key, entry);
      if (this.cache.size > 64)
        this.cache.delete(this.cache.keys().next().value);
    }
    entry.interest++;
    signal?.addEventListener("abort", () => entry.interest--, { once: true });
    return entry.result;
  }

  async draw(path, data, config) {
    try {
      if (this.playerURL !== config.previewURL) this.release();
      this.player ||= this.createPlayer();
      this.playerURL = config.previewURL;
      const { snapshot, entityID } = modelScene(path, data);
      await this.player.load(snapshot, config, true);
      const focus = () =>
        this.player.message("editor", {
          selected: entityID,
          action: "focus",
        });
      await focus();
      // Until the model has loaded, its size is a placeholder.
      await this.player.geometry(entityID);
      await focus();
      await new Promise((resolve) => setTimeout(resolve, this.settle));
      return await this.player.message("capture", {});
    } catch (error) {
      // A failed load leaves the Player in an unknown state.
      this.release();
      throw error;
    }
  }

  release() {
    this.player?.stop();
    this.player = null;
    this.playerURL = null;
  }
}
