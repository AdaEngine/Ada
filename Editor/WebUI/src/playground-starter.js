import { LocalizedError, t } from "./localization.js";

export const starterAssetFile = "starter-3d-v4.json";

export const starterLighting = {
  shadows: { cascadeCount: 3, resolution: 1024 },
  shadowDistance: 96,
};
export const adventureLighting = {
  shadows: { cascadeCount: 1, resolution: 256 },
  shadowDistance: 16,
};

const floorSize = 104;
const color = (red, green, blue) => ({ red, green, blue, alpha: 1 });
const mesh = (scale, position, tint) => ({
  "AdaTransform.Transform": { position, scale, rotation: [0, 0, 0, 1] },
  "AdaScene.Mesh3DComponent": {
    mesh: "Cube",
    size: 1,
    color: tint,
    baseColorTexture: "@res://Textures/Kenney/Light/texture_02.png",
    textureRepeat: [13, 13],
    roughness: 0.88,
    castShadows: false,
  },
});

export async function loadStarterAssets() {
  try {
    const response = await fetch(new URL(starterAssetFile, import.meta.url));
    if (response.ok) {
      const assets = await response.json();
      const required = [
        "Assets/Characters/Mannequin.glb",
        "Assets/Textures/Kenney/Light/texture_02.png",
        "Docs/Kenney-Prototype.txt",
        "Sources/ThirdPerson.ada",
      ];
      if (
        Array.isArray(assets) &&
        required.every((path) =>
          assets.some(
            (asset) =>
              asset?.path === path &&
              typeof asset?.data === "string" &&
              asset.data.length > 0,
          ),
        )
      )
        return assets;
    }
  } catch {
    // The creation surface offers the same recoverable error for a missing or invalid bundle.
  }
  throw new LocalizedError("Could not load the 3D starter assets.");
}

export function populateThirdPersonStarter(entities, add, addSun, meta) {
  const camera = entities.find((e) => e.components["AdaRender.Camera"]);
  camera.components["playground.camera"] = { distance: 4.8 };
  const sky = camera.components["AdaRender.Environment3D"].skybox;
  camera.components["AdaRender.Environment3D"].shadows = {
    ...starterLighting.shadows,
  };
  sky.zenithColor = color(0.31, 0.49, 0.72);
  sky.horizonColor = color(0.57, 0.68, 0.77);
  sky.groundColor = color(0.34, 0.4, 0.48);
  // The editor opens from the front. The Player's AdaScript camera takes over in Play.
  const yaw = 2.64,
    pitch = 0.22;
  const sy = Math.sin(yaw / 2),
    cy = Math.cos(yaw / 2);
  const sx = Math.sin(pitch / 2),
    cx = Math.cos(pitch / 2);
  camera.components["AdaTransform.Transform"] = {
    position: [-2.9, 2.35, 5.3],
    scale: [1, 1, 1],
    rotation: [cy * sx, sy * cx, -sy * sx, cy * cx],
  };
  const player = add(t("Player"), {
    "AdaTransform.Transform": {
      position: [0, 0, 0],
      scale: [1, 1, 1],
      rotation: [0, 0, 0, 1],
    },
    "playground.player": { speed: 2, runSpeed: 4.4 },
  });
  add(
    t("Mannequin"),
    {
      "AdaTransform.Transform": {
        position: [0, 0, 0],
        scale: [1, 1, 1],
        rotation: [0, 0, 0, 1],
      },
      "AdaScene.Model3DSource": {
        source: "@res://Characters/Mannequin.glb",
        animation: "Idle_Loop",
        autoplay: true,
        repeats: true,
      },
      "playground.avatar": { useController: true },
      "AdaScene.ModelAnimationPlayback3DComponent": {
        clip: "Idle_Loop",
        speed: 1,
        repeats: true,
        isPlaying: true,
        transitionDuration: 0.18,
        synchronizePhase: false,
      },
    },
    player,
  );
  const environment = add(t("Environment"), {});
  const sunID = addSun(environment);
  const sun = entities.find((entity) => entity.id === sunID);
  sun.components["AdaScene.DirectionalLightComponent"].shadowDistance =
    starterLighting.shadowDistance;
  add(
    t("Ground"),
    mesh([floorSize, 0.25, floorSize], [0, -0.125, 0], color(0.82, 0.89, 0.96)),
    environment,
  );
  const key = (name) => ({ key: { _0: name } });
  const movement = (name, keyboard, arrow) => ({
    name,
    deadZone: 0.2,
    bindings: [key(keyboard), key(arrow)],
  });
  meta.inputActions = [
    movement("Move Forward", "w", "126"),
    movement("Move Back", "s", "125"),
    movement("Move Left", "a", "123"),
    movement("Move Right", "d", "124"),
    { name: "Sprint", deadZone: 0.2, bindings: [key("shift")] },
    { name: "Jump", deadZone: 0.2, bindings: [key(" ")] },
    { name: "Orbit", deadZone: 0.2, bindings: [{ mouseButton: { _0: 1 } }] },
  ];
}
