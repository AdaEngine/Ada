const storageKey = "studio:viewport-view";

export function viewportViewOptions(value = {}) {
  return {
    mode: value?.mode === "wireframe" ? "wireframe" : "solid",
    gizmos: value?.gizmos !== false,
    grid: value?.grid !== false,
    fps: value?.fps === true,
    statistics: value?.statistics === true,
  };
}

export function readViewportView() {
  try {
    return viewportViewOptions(
      JSON.parse(globalThis.localStorage?.getItem(storageKey) || "{}"),
    );
  } catch {
    return viewportViewOptions();
  }
}

export function saveViewportView(value) {
  try {
    globalThis.localStorage?.setItem(storageKey, JSON.stringify(value));
  } catch {
    // The session preference still works without browser storage.
  }
}
