import { Preview, previewConfig } from "../preview.js";
import { ModelThumbnails } from "../model-thumbnails.js";
import { studio } from "./state.js";

let thumbnails;

function createRenderer() {
  // Behind the app but inside the window: a frame outside it stops drawing.
  const host = document.createElement("div");
  host.className = "thumbnail-player";
  host.setAttribute("aria-hidden", "true");
  // Not focusable either: Tab must not land in an invisible frame.
  host.inert = true;
  const preview = new Preview(() => {}, false);
  preview.host = host;
  return new ModelThumbnails(
    () => {
      document.body.append(host);
      return {
        load: (...args) => preview.load(...args),
        message: (...args) => preview.message(...args),
        // The editor reports an anchor once the model's meshes exist.
        geometry: (entityID) =>
          new Promise((resolve) => {
            const done = () => {
              clearTimeout(timer);
              preview.onEditorEvent = null;
              resolve();
            };
            const timer = setTimeout(done, 15_000);
            preview.onEditorEvent = (type, value) => {
              if (type === "agent-progress" && value?.id === entityID) done();
            };
            preview
              .message("editor", {
                action: "agentProgress",
                targets: [entityID],
                revision: preview.editorRevision,
              })
              .catch(done);
          }),
        stop() {
          preview.stop();
          host.remove();
        },
      };
    },
    { config: () => previewConfig(studio.config, studio.repository?.current) },
  );
}

export const modelThumbnail = (path, data, signal) =>
  (thumbnails ||= createRenderer()).render(path, data, signal);
