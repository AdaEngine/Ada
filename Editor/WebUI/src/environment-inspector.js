import { validPath } from "./documents.js";
import { LocalizedError } from "./localization.js";

const rgb = (red, green, blue) => ({ red, green, blue, alpha: 1 });
const defaults = {
  skybox: {
    zenithColor: rgb(0.12, 0.28, 0.55),
    horizonColor: rgb(0.62, 0.72, 0.82),
    groundColor: rgb(0.08, 0.09, 0.11),
    intensity: 1,
    isEnabled: true,
    starfield: {
      isEnabled: false,
      density: 0.18,
      intensity: 2,
      size: 1,
      seed: 0,
    },
  },
  shadows: {
    isEnabled: true,
    cascadeCount: 1,
    splitLambda: 0.65,
    blendFraction: 0.1,
    resolution: 1024,
    filter: "pcf",
    lightAngularRadius: 0.27,
    maximumPenumbraTexels: 16,
    blockerSearchTexels: 8,
  },
};

export const environmentComponent = (name) =>
  name === "AdaRender.Environment3D" ||
  name === "AdaCorePipelines.Environment3D";

export const shadowBounds = {
  cascadeCount: [1, 3],
  resolution: [256, 4096],
  splitLambda: [0, 1],
  blendFraction: [0, 0.25],
  lightAngularRadius: [0, 10],
  maximumPenumbraTexels: [1, 32],
  blockerSearchTexels: [1, 32],
};

export function environmentGroup(component, group) {
  return {
    ...defaults[group],
    ...Object.fromEntries(
      Object.entries(component[group] ?? {}).filter(
        ([, value]) => value != null,
      ),
    ),
  };
}

export function skyboxTexturePath(texture) {
  const path = texture?.assetPath;
  return typeof path === "string" && path.startsWith("@res://")
    ? "Assets/" + path.slice(7)
    : null;
}

export function skyboxTexture(path) {
  if (!path) return null;
  const assetPath = "@res://" + path.slice(7);
  return { type: "AdaRender.Texture2D", assetPath, meta: { assetPath } };
}

export function updateEnvironmentField(component, [group, key], value) {
  let valid = false;
  if (group === "skybox") {
    if (key === "isEnabled") valid = typeof value === "boolean";
    if (key === "intensity")
      valid = Number.isFinite(value) && value >= 0 && value <= 3.4e38;
    if (["zenithColor", "horizonColor", "groundColor"].includes(key))
      valid = ["red", "green", "blue", "alpha"].every((channel) =>
        Number.isFinite(value?.[channel]),
      );
    if (key === "texture") {
      const path = skyboxTexturePath(value);
      valid =
        value === null ||
        (path && validPath(path) && /\.(png|jpe?g)$/i.test(path));
    }
  } else if (group === "shadows") {
    if (key === "isEnabled") valid = typeof value === "boolean";
    if (key === "filter") valid = value === "pcf" || value === "pcss";
    if (Object.hasOwn(shadowBounds, key)) {
      const [min, max] = shadowBounds[key];
      valid =
        Number.isFinite(value) &&
        value >= min &&
        value <= max &&
        (!["cascadeCount", "resolution"].includes(key) ||
          Number.isInteger(value));
    }
  }
  if (!valid) throw new LocalizedError("Invalid environment setting.");
  // The skybox codec requires its full procedural descriptor; the shadow codec supplies missing defaults.
  component[group] = {
    ...(group === "skybox" ? defaults.skybox : {}),
    ...component[group],
    [key]: value,
  };
}
