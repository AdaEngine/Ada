import { transform } from "./documents.js";
import { resource } from "./quest-store.js";

// Place the footprint at the requested height even for center-pivot models.
export function storeModels(pack, add) {
  return (role, parent, position, size, yaw = 0, clip) => {
    const asset = pack.byRole[role];
    if (!asset) return false;
    const [lo, hi] = asset.bounds;
    const extent = lo.map((x, i) => hi[i] - x);
    const scale = Array.isArray(size)
      ? size.map((v, i) => v / extent[i])
      : Array(3).fill(size / extent[1]);
    const [x, y, z] = position;
    const source = { source: resource(asset) };
    if (clip && asset.clips?.includes(clip))
      Object.assign(source, { animation: clip, autoplay: true, repeats: true });
    const centerX = (lo[0] + hi[0]) * 0.5 * scale[0],
      centerZ = (lo[2] + hi[2]) * 0.5 * scale[2];
    const offset = [
      x - centerX * Math.cos(yaw) - centerZ * Math.sin(yaw),
      y - lo[1] * scale[1],
      z - centerZ * Math.cos(yaw) + centerX * Math.sin(yaw),
    ];
    const controls = {};
    if (role === "animated_gate") {
      source.autoplay = false;
      source.repeats = false;
      controls["quest.gate"] = {};
      controls["AdaScene.ModelAnimationPlayback3DComponent"] = {
        clip: "open",
        speed: 1,
        repeats: false,
        isPlaying: false,
        transitionDuration: 0,
        synchronizePhase: false,
      };
    }
    add(asset.title, parent, {
      ...controls,
      "AdaTransform.Transform": transform(offset, scale, [
        0,
        Math.sin(yaw / 2),
        0,
        Math.cos(yaw / 2),
      ]),
      "AdaScene.Model3DSource": source,
    });
    return true;
  };
}

export function equipPlayer(snapshot, level, asset) {
  if (!asset) return {};
  const avatar = level.entities.find((e) => e.components["playground.avatar"]);
  const find = (pattern) => asset.clips.find((name) => pattern.test(name));
  const idle = find(/(^|[_|])idle$/i),
    walk = find(/(^|[_|])walk(ing)?$/i);
  const run = find(/(^|[_|])(run|sprint)$/i),
    jump = find(/(^|[_|])jump$/i);
  const airborne = find(/^(fall|.*\|Jump_Idle)$/i) || jump,
    land = find(/Jump_Land$/i) || "";
  const [lo, hi] = asset.bounds;
  const size = 1.72 / (hi[1] - lo[1]);
  const pose = avatar.components["AdaTransform.Transform"];
  pose.scale = [size, size, size];
  pose.position = [0, -lo[1] * size, 0];
  avatar.name = asset.title;
  const model = avatar.components["AdaScene.Model3DSource"];
  const original = model.source.replace("@res://", "Assets/");
  Object.assign(model, { source: resource(asset), animation: idle });
  avatar.components["AdaScene.ModelAnimationPlayback3DComponent"].clip = idle;
  snapshot.files = snapshot.files.filter(
    (f) => f.path !== original && f.path !== "Docs/StarterHumanoid.txt",
  );
  return { idle, walk, run, jump, airborne, land, avatarScale: size };
}

export function dressCluster(model, world, cluster, side, i, h) {
  const angle = (side * Math.PI) / 2;
  switch (world) {
    case "forest": {
      const tree = model(
        i % 3 ? "tree" : "tall_tree",
        cluster,
        [0, 0, 0],
        3.7 + h * 0.49,
        i * 1.6,
      );
      model("foliage", cluster, [-side * 2.7, 0, 0.6], 0.5 + h * 0.05, i);
      if (i % 2 === 0)
        model(
          "forest_floor",
          cluster,
          [-side * 1.45, -0.1, -0.4],
          0.5 + h * 0.09,
          i,
        );
      if (i === 5)
        model("footbridge", cluster, [-side * 0.9, 0, 1.8], 1.6, angle);
      return tree;
    }
    case "ice": {
      if (i % 2 === 0) model("tree", cluster, [0, 0, 1], 2 + h * 0.55, i);
      model("snow_bank", cluster, [-side * 1.6, -0.14, 0.6], 1.2, i);
      return model("ice_crystal", cluster, [0, 0, -0.55], 1 + h * 0.4, i);
    }
    case "lava": {
      model("crystal", cluster, [-side * 1.6, 0.35, 0.15], 1 + h * 0.25, i);
      return model("volcanic_rock", cluster, [0, 0, 0], [4, h + 1, 3], i * 0.3);
    }
    case "roofs":
      return model(
        "roof_" + ((i % 3) + 1),
        cluster,
        [0, -1, 0],
        [4.3, 4 + h, 3.8],
        -angle,
      );
    case "ruins":
      if (i % 2) model("rubble", cluster, [-side * 1.2, -0.1, 0.6], 1.2, i);
      return model("columns", cluster, [0, 0, 0], h, angle);
    case "station":
      if (i % 3 === 0)
        model("control_console", cluster, [-side * 2.25, 0, 0], 1.25, angle);
      return false;
  }
}
