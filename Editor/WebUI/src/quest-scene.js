import { attachPack, resource } from "./quest-store.js";
import { adventureLighting } from "./playground-starter.js";
import { storeModels, equipPlayer, dressCluster } from "./quest-models.js";
import {
  file,
  scene,
  scenePath,
  metadata,
  transform,
  textFile,
} from "./documents.js";
import { encode } from "./platform.js";
import { soundtrack } from "./quest-audio.js";
import { questHud } from "./quest-hud.js";

const palettes = {
  // zenith, horizon, base, architecture, highlights, reward
  forest: ["0b1033", "6754a0", "102537", "113551", "285963", "ffcf53"],
  ice: ["3962b5", "c9edff", "6296c4", "90cde3", "e2ffff", "ff964b"],
  roofs: ["563894", "ff997d", "34274e", "4c517c", "eca689", "65e8ff"],
  lava: ["401d48", "eb5934", "ff440c", "362537", "784452", "ffde69"],
  ruins: ["45648b", "ffcf90", "97694a", "b58455", "e7c288", "9bffdf"],
  station: ["060d34", "423879", "242544", "3e4671", "8f8ccc", "31fae2"],
};
const rgb = (hex) =>
  [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
function color(hex) {
  const [red, green, blue] = rgb(hex);
  return { red, green, blue, alpha: 1 };
}
export function composeAdventure(snapshot, recipe, assets, pack) {
  const { mode, world, count, route, language, key, checkpoint, silent } =
    recipe;
  const [sky, horizon, base, dark, light, gold] = palettes[world];
  const park = mode === "parkour",
    chase = mode === "escape",
    ice = world === "ice";
  const forest = world === "forest",
    city = world === "roofs",
    space = world === "station";
  const lava = world === "lava";
  const skyNight = forest || space || lava;
  const labels = assets.labels[language];
  const meta = metadata(snapshot);
  const level = scene(snapshot);
  const camera = level.entities.find((e) => e.components["playground.camera"]);
  const player = level.entities.find((e) => e.components["playground.player"]);
  const sun = level.entities.find(
    (e) => e.components["AdaScene.DirectionalLightComponent"],
  );
  const parent = level.entities.find((e) => e.id === sun.parent);
  level.entities = level.entities.filter(
    (e) => [camera, player, sun, parent].includes(e) || e.parent === player.id,
  );
  const env = camera.components["AdaRender.Environment3D"];
  Object.assign(env.skybox, {
    zenithColor: color(sky),
    horizonColor: color(horizon),
    groundColor: color(base),
  });
  env.skybox.starfield.isEnabled = skyNight;
  env.skybox.starfield.density = 0.07;
  env.skybox.starfield.size = 0.75;
  env.screenSpaceReflection = { isEnabled: false };
  env.postProcess = {
    bloom: { isEnabled: true, intensity: 0.24, threshold: 0.9 },
    vignette: { intensity: 0.27, radius: 0.78, smoothness: 0.45 },
    colorGrading: { contrast: 1.08, saturation: 1.18 },
  };
  const keyLight = sun.components["AdaScene.DirectionalLightComponent"];
  // Generated adventures replace the test floor and retain their original lighting budget.
  env.shadows = { ...adventureLighting.shadows };
  keyLight.shadowDistance = adventureLighting.shadowDistance;
  keyLight.intensity = skyNight ? 1.45 : 2.6;
  keyLight.radiance = ice || forest ? [0.8, 0.87, 1] : [1, 0.88, 0.76];
  camera.components["AdaTransform.Transform"] = transform(
    [0, 2.52, -4.6],
    [1, 1, 1],
    [0.1445, 0, 0, 0.9895],
  );
  Object.assign(player.components["playground.player"], {
    speed: 3.65,
    runSpeed: 5.7,
  });
  meta.inputActions.push({
    name: "Restart",
    deadZone: 0.2,
    bindings: [{ key: { _0: "r" } }],
  });
  const add = (name, parent, components = {}) => {
    const entity = {
      name,
      parent,
      id: crypto.randomUUID(),
      enabled: true,
      components,
    };
    level.entities.push(entity);
    return entity.id;
  };
  function group(name, parent, pos = [0, 0, 0], other = {}) {
    return add(name, parent, {
      "AdaTransform.Transform": transform(pos),
      ...other,
    });
  }
  function mesh(
    name,
    parent,
    position,
    scale,
    hex,
    round = false,
    components = {},
    angle = 0,
  ) {
    return add(name, parent, {
      "AdaTransform.Transform": transform(position, scale, [
        0,
        0,
        Math.sin(angle / 2),
        Math.cos(angle / 2),
      ]),
      "AdaScene.Mesh3DComponent": {
        mesh: round ? "Sphere" : "Cube",
        size: 1,
        color: color(hex),
        roughness: 0.88,
        castShadows: false,
      },
      ...components,
    });
  }
  const model = storeModels(pack, add);
  const clothes = equipPlayer(snapshot, level, pack.byRole.player);
  const lamp = (parent, position, hex, range) =>
    group("Glow", parent, position, {
      "AdaScene.PointLightComponent": {
        intensity: range === 3 ? 3.5 : 10,
        range,
        radiance: rgb(hex),
        castShadows: false,
      },
    });
  const path = group("Route", null),
    scenery = group("Horizon", parent.id),
    fx = group("Effects", null);
  const offset = (i) =>
    route === "curve"
      ? Math.sin(i * 1.12) * (park ? 0.98 : 2.6)
      : route === "zigzag"
        ? (i % 2 ? 1 : -1) * (park ? 0.68 : 2.5)
        : 0;
  const end = park
    ? count * 3.6
    : chase
      ? Math.max(14, count * 3.5)
      : count * 2.85 + 1.6;
  const goalX = offset(count);
  const height = (i) => 0.28 * Math.min(i, count - i);
  if (!park && space && pack.byRole.deck) {
    for (let i = 0; i < 8; i++)
      model(
        "deck",
        path,
        [0, -0.4, -5 + ((i + 0.5) * (end + 12)) / 8],
        [12, 0.4, (end + 12) / 8],
      );
  } else if (!park && ice && pack.byRole.ground) {
    for (let i = 0; i < 5; i++)
      model(
        "ground",
        path,
        [0, -1, -5 + ((i + 0.5) * (end + 12)) / 5],
        [14, 1, (end + 12) / 5],
      );
  } else if (!park)
    mesh("Causeway", parent.id, [0, -0.25, end / 2], [19, 0.5, end + 15], base);
  else mesh("Depths", parent.id, [0, -3.45, end / 2], [90, 0.6, 100], base);
  if (park && ice)
    model("ground", scenery, [0, -4, end / 2], [18, 1, end + 20]);
  if (park && space)
    model("deck", scenery, [0, -4, end / 2], [15, 1, end + 18]);
  for (let i = 0; park && i <= count; i++) {
    const x = i === 0 ? 0 : offset(i),
      y = height(i),
      z = i * 3.6;
    const save = checkpoint && i === Math.floor(count / 2);
    mesh(
      save ? "Checkpoint" : "Landing " + i,
      path,
      [x, y - 1.6, z],
      [3.3, 3.2, 2.55],
      save ? "168cfc" : dark,
      false,
      {
        "quest.surface": { order: i },
      },
    );
    for (const sign of [-1, 1]) {
      mesh(
        "Rim",
        path,
        [x, y - 0.12, z + sign * 1.28],
        [3.25, 0.09, 0.04],
        save ? "7bfaff" : gold,
      );
      mesh(
        "Edge",
        path,
        [x + sign * 1.53, y + 0.006, z],
        [0.06, 0.012, 2.4],
        save ? "ffffff" : light,
      );
      if (i < count)
        mesh(
          "Chevron",
          path,
          [x + sign * 0.15, y + 0.015, z + 0.4],
          [0.38, 0.025, 0.09],
          gold,
          false,
          {
            "AdaTransform.Transform": transform(
              [x + sign * 0.15, y + 0.015, z + 0.4],
              [0.38, 0.025, 0.09],
              [0, sign * 0.32, 0, 0.94742],
            ),
          },
        );
    }
    if (lava) model("platform", path, [x, y - 0.42, z], [3.36, 0.43, 2.6]);
    if (save) model("checkpoint_lights", path, [x - 1.42, y, z], 0.78);
    if (save) lamp(path, [x, y + 1, z], "32aaff", 4);
  }
  // Alternate near silhouettes with a distant skyline. The route stays clear of props.
  for (const side of [-1, 1]) {
    for (let i = 0; i < 12; i++) {
      const z = -3 + ((end + 14) * i) / 11;
      const h = 2 + 2.6 * (1 + Math.sin(i * 8 + side));
      const x = side * (6.5 + (i % 3) * 1.75 + 0.65 * Math.sin(i * 3 + side));
      const cluster = group(
        forest
          ? "Grove"
          : ice
            ? "Berg"
            : city
              ? "Tower"
              : space
                ? "Rib"
                : lava
                  ? "Basalt"
                  : "Pillar",
        scenery,
        [x, park ? -3 : 0, z],
      );
      if (dressCluster(model, world, cluster, side, i, h)) continue;
      if (forest) {
        mesh("Trunk", cluster, [0, 1.8, 0], [0.55, 4, 0.55], "483547");
        for (let j = 0; j < 3; j++)
          mesh(
            "Canopy",
            cluster,
            [0, 2.6 + h * 0.22 + j * 1.17, 0],
            [3.8 - j, 2.8 - j * 0.4, 3.4 - j],
            j === 1 ? light : dark,
            true,
          );
        mesh("Moss", cluster, [-side, 0.3, 0], [2.5, 1.4, 1.8], light, true);
        for (let j = 0; j < 3; j++) {
          const sign = j % 2 ? 1 : -1;
          mesh(
            "Fern",
            cluster,
            [-side * (2.1 + j / 4), 0.32, j * 0.32],
            [0.3, 1.1, 0.18],
            j === 2 ? "358882" : "386881",
            true,
            {},
            sign * 0.6,
          );
          mesh(
            "Pollen",
            cluster,
            [-side * (2.6 + j / 3), 0.76 + h * 0.21 * j, j - 1],
            [0.08, 0.08, 0.08],
            gold,
            true,
          );
        }
      } else if (space) {
        mesh("Strut", cluster, [0, 3, 0], [1, 9, 1], dark);
        mesh(
          "Beacon",
          cluster,
          [-side * 0.54, 3, 0],
          [0.1, 5, 0.24],
          i % 2 ? light : gold,
        );
        if (side === 1)
          mesh("Truss", cluster, [-x, 7.4, 0], [2 * x + 1, 0.6, 0.9], dark);
      } else if (city) {
        mesh("Block", cluster, [0, h * 0.65, 0], [3, h * 1.8 + 1, 3], dark);
        mesh(
          "Roof",
          cluster,
          [0, h * 1.55 + 0.54, 0],
          [3.15, 0.15, 3.15],
          light,
        );
        for (const y of [0.2, 0.7, 1.2])
          mesh(
            "Facade",
            cluster,
            [0, h * y, -1.51],
            [2.6, 0.18, 0.05],
            y === 0.7 ? "f1cd91" : base,
          );
        for (let n = 0; n < 3; n++)
          mesh(
            "Windows",
            cluster,
            [-side * 1.51, h + n * 0.5, 0],
            [0.04, 0.17, 2.3],
            n === 1 ? gold : light,
          );
      } else if (ice || lava) {
        mesh(
          "Ridge",
          cluster,
          [0, h * 0.39, 0],
          [2.8, h + 2, 3],
          i % 2 ? light : dark,
          false,
          {},
          side * 0.28,
        );
        mesh(
          "Shard",
          cluster,
          [-side * 1.5, h * 0.22, 0],
          [1.2, h, 1.4],
          ice ? "d9faff" : "492436",
          false,
          {},
          -side * 0.23,
        );
      } else {
        mesh("Column", cluster, [0, h / 2, 0], [1.4, h, 1.4], dark);
        for (const y of [0.23, h])
          mesh("Capital", cluster, [0, y, 0], [2, 0.5, 2], light);
      }
    }
  }
  if (!space && !city && !lava && !chase)
    mesh(
      "Orb",
      scenery,
      [-9, 10, end + 24],
      [6, 6, 6],
      forest ? "fff1ce" : gold,
      true,
    );
  for (let i = -6; i <= 6; i++) {
    const h = 4 + 3 * Math.cos(i * 13.8);
    const distant = [i * 4.4, -3.3, end + 11 + (i % 3)];
    if (
      forest &&
      model(i % 2 ? "tree" : "tall_tree", scenery, distant, h + 4, i)
    )
      continue;
    if (ice && model("tree", scenery, distant, h + 3, i)) continue;
    if (
      city &&
      model(
        "roof_" + ((Math.abs(i) % 3) + 1),
        scenery,
        distant,
        [5, 6 + h, 4],
        Math.PI,
      )
    )
      continue;
    if (lava && model("volcanic_rock", scenery, distant, [6, 3 + h, 5], i))
      continue;
    if (!space && !chase)
      mesh(
        "Distant ridge",
        scenery,
        [i * 5, -3, end + 12 + (i % 3)],
        [8, 2 * h, 6],
        i % 2 ? dark : base,
        !city,
      );
  }
  if (space || forest || lava || ice) {
    for (const side of [-1, 1]) {
      for (let i = 0; i < 14; i++) {
        const x = side * (park ? 3.5 : 4.7) + 0.4 * Math.cos(i);
        const z = ((i - 1) * end) / 11;
        if (space) {
          mesh("Strip", path, [x, 0.02, z], [0.19, 0.04, 0.85], gold);
          if (
            !model(
              "railing",
              scenery,
              [x + side, 0, z],
              [end / 11, 0.85, 0.75],
              (side * Math.PI) / 2,
            )
          )
            mesh("Rail", scenery, [x + side, 0.35, z], [0.4, 0.7, 2.9], dark);
        } else if (lava) {
          mesh(
            "Magma",
            scenery,
            [x, -2.85, z],
            [2, 0.36, 1.35],
            "ff9b23",
            true,
          );
          if (i % 4 === 0) lamp(scenery, [x, -1.2, z], "ff5413", 6);
        } else if (!pack.byRole.forest_floor && !pack.byRole.snow_bank) {
          mesh(
            "Bank",
            scenery,
            [x, park ? -2.8 : 0, z],
            [2.5, 0.65 + 0.36 * Math.sin(i), 2.6],
            i % 2 ? dark : light,
            true,
          );
        }
      }
    }
  }
  if (!park) {
    for (let i = 0; i < count * 2; i++) {
      const z = ((i + 0.5) * end) / (count * 2);
      mesh(
        "Waystone",
        path,
        [offset(i * 0.5), 0.012, z],
        [0.26, 0.02, 0.52],
        light,
      );
    }
  }
  const items = group("Treasures", null);
  for (let i = 1; i <= (chase && key ? 1 : !chase && !park ? count : 0); i++) {
    const pickup = group(
      key ? "Access key" : ice ? "Battery" : "Wisp",
      items,
      [offset(i), 0.96, key ? end * 0.48 : i * 2.85],
      { "quest.item": { order: i } },
    );
    const supplied = key
      ? model("key", pickup, [0, -0.3, 0], 0.57)
      : model("flying_insect_base", pickup, [0, -0.12, 0], 0.23, 0, "fly");
    if (!supplied) {
      mesh(
        "Core",
        pickup,
        [0, 0, 0],
        ice ? [0.38, 0.62, 0.38] : [0.4, 0.4, 0.4],
        gold,
        !ice && !key,
      );
      if (key)
        mesh("Tooth", pickup, [0.36, -0.12, 0], [0.52, 0.14, 0.15], gold);
      else if (ice)
        mesh("Contact", pickup, [0, 0.34, 0], [0.22, 0.09, 0.22], "ffffff");
      else
        for (const sign of [-1, 1])
          mesh(
            "Wing",
            pickup,
            [sign * 0.22, 0.12, 0],
            [0.28, 0.14, 0.18],
            "fffbd7",
            true,
            {},
            sign * 0.6,
          );
    }
    if (i <= 4) lamp(pickup, [0, 0.2, 0], gold, 3);
  }
  const goal = group("Destination", path, [goalX, 0, end], {
    "quest.exit": {},
  });
  if (park) {
    if (city) {
      if (!model("helipad", goal, [0, -0.49, 0], [2.5, 0.52, 2.5])) {
        for (const x of [-0.46, 0.46])
          mesh("Helipad", goal, [x, 0.02, 0], [0.24, 0.04, 1.6], gold);
        mesh("Crossbar", goal, [0, 0.02, 0], [1, 0.04, 0.24], gold);
      }
    } else if (!model("finish_flag", goal, [0, 0, 0], 2.35)) {
      mesh("Pole", goal, [0, 1.25, 0], [0.07, 2.5, 0.07], "ffffff");
      mesh("Flag", goal, [-0.48, 2.13, 0], [0.96, 0.64, 0.09], gold);
    }
  } else if (chase) {
    if (space) {
      model("exit_lights", path, [goalX - 1.55, 0, end], 2);
      if (!model("escape_craft", goal, [0, 0, 1.25], 3.75)) {
        mesh(
          "Escape capsule",
          goal,
          [0, 2.1, 2.1],
          [3.1, 4.7, 2.8],
          "d9ecff",
          true,
        );
      }
    } else if (model("animated_gate", goal, [0, 0, 0], 3.65, Math.PI, "open")) {
      for (const sign of [-1, 1])
        model("columns", path, [goalX + sign * 2.15, 0, end], 4.6);
      mesh("Crown", path, [goalX, 4, end], [4.3, 0.65, 1.1], dark);
      for (const sign of [-1, 1])
        lamp(path, [goalX + sign * 1.9, 1.75, end - 1.1], gold, 3.8);
    } else {
      for (const x of [-1.6, 1.6])
        mesh("Jamb", goal, [x, 2, 0], [0.56, 4, 1], light);
      mesh("Lintel", goal, [0, 4, 0], [4.3, 0.7, 1], gold);
    }
    const enemy = group(
      space ? "Sentinel drone" : "Guardian",
      null,
      [-3.4, 0, -1.4],
      { "quest.enemy": {} },
    );
    if (
      !model(
        space ? "chaser" : "guardian_body",
        enemy,
        [0, space ? 1 : 0, 0],
        space ? 0.98 : 3.1,
      )
    ) {
      mesh(
        "Hull",
        enemy,
        [0, 1.35, 0],
        [1.65, space ? 0.65 : 2.6, 1.3],
        dark,
        space,
      );
      for (const sign of [-1, 1])
        mesh(
          "Arm",
          enemy,
          [sign * 1.05, 1.42, 0],
          [0.53, space ? 0.23 : 1.55, 0.71],
          light,
        );
      mesh("Eye", enemy, [0, 1.48, 0.67], [0.96, 0.14, 0.18], "ff4031");
      if (!space) {
        mesh("Mask", enemy, [0, 2.7, 0], [1.24, 1.05, 1.23], light);
        for (const x of [-0.31, 0.31])
          mesh("Ember", enemy, [x, 2.78, 0.63], [0.32, 0.12, 0.12], "ff4020");
      }
    }
    lamp(enemy, [0, 1.5, 1], "ff2b21", 5);
  } else if (ice) {
    model("launch_base", path, [goalX, -0.65, end], 0.72);
    if (!model("rocket", goal, [0, 0, 0], 4.6)) {
      mesh("Fuselage", goal, [0, 1.75, 0], [1.6, 3.7, 1.6], "f6f7ff", true);
      mesh("Porthole", goal, [0, 2, -0.77], [0.74, 0.74, 0.16], dark, true);
      for (const sign of [-1, 1])
        mesh(
          "Fin",
          goal,
          [sign * 0.68, 0.68, 0],
          [0.36, 1.4, 0.76],
          gold,
          false,
          {},
          sign * 0.4,
        );
    }
  } else if (!model("beacon_tower", goal, [0, 0, 0], 4.6)) {
    mesh("Beacon", goal, [0, 1.7, 0], [1.6, 3.4, 1.6], dark);
    for (let i = 0; i < 4; i++)
      mesh("Lantern band", goal, [0, 0.32 + i, 0], [1.66, 0.08, 1.66], light);
    for (const x of [-0.65, 0.65])
      mesh("Frame", goal, [x, 3.87, 0], [0.13, 1.25, 0.13], gold);
    mesh("Lantern", goal, [0, 3.8, 0], [1, 1, 1], light, true);
    mesh("Crown", goal, [0, 4.52, 0], [1.85, 0.24, 1.85], dark);
  }
  for (let i = 0; i < 12; i++)
    mesh(
      "Spark",
      fx,
      [0, -12, 0],
      [0.12, 0.12, 0.12],
      i % 2 ? gold : "fff9db",
      true,
      { "quest.effect": { index: i } },
    );
  mesh("Signal", fx, [0, -15, 0], [0.5, 10, 0.5], gold, false, {
    "quest.effect": { index: 12 },
  });
  const objective = mode === "collect" && ice ? labels.battery : labels[mode];
  const hud = questHud(
    labels[world],
    "#" + gold,
    world,
    {
      goal: key ? labels.key : objective,
      progress: chase ? (key ? labels.locked : labels.open) : "0 / " + count,
      fill: 0,
      finished: false,
      unlocked: false,
      won: false,
      pulse: false,
    },
    pack.byRole,
  );
  group("Objective", null, [0, 0, 0], hud.components);
  const write = (path, text) => snapshot.files.push(textFile(path, text));
  write("Assets/UI/Quest.ui", JSON.stringify(hud.document, null, 2));
  if (!silent) {
    const sounds = group("Soundtrack", null);
    const channels = [
      "Score",
      "Jump",
      "Land",
      "Reward",
      "Victory",
      "Fall",
      "Gate",
    ];
    const { score, contact, interaction, resolution, gate_sound, jump, fall } =
      pack.byRole;
    const reused = {
      Score: score,
      Jump: jump,
      Fall: fall,
      Land: contact,
      Reward: interaction,
      Victory: resolution,
      Gate: gate_sound,
    };
    const needed = channels.filter(
      (name) =>
        !reused[name] &&
        name !== "Gate" &&
        (name !== "Fall" || park || chase) &&
        (name !== "Reward" || key || checkpoint || (!chase && !park)),
    );
    const generated = soundtrack(world, needed);
    channels.forEach((name, index) => {
      const existing = reused[name];
      if (!existing && !generated[name]) return;
      if (!existing)
        snapshot.files.push({
          path: "Assets/Audio/" + name + ".wav",
          data: generated[name],
        });
      group(name, sounds, [0, 0, 0], {
        "AdaAudio.AudioSource": {
          source: existing
            ? resource(existing)
            : "@res://Audio/" + name + ".wav",
          loops: index === 0,
          autoplay: index === 0,
          volume: index === 0 ? 0.44 : 0.7,
        },
        "quest.cue": { index },
      });
    });
  }
  const config = {
    openingGate: !!pack.byRole.animated_gate,
    idle: "Idle_Loop",
    walk: "Walk_Loop",
    run: "Jog_Fwd_Loop",
    jump: "Jump_Loop",
    airborne: "Jump_Loop",
    land: "",
    avatarScale: 1,
    ...clothes,
    world,
    mode,
    count,
    objective,
    key: labels.key,
    open: labels.open,
    locked: labels.locked,
    danger: labels.danger,
    safe: labels.safe,
    won: labels.won,
    lost: labels.lost,
    retry: labels.retry,
    limit: end + 2,
    needsKey: key,
    midpoint: checkpoint ? Math.floor(count / 2) : -1,
  };
  const source = Object.entries(config)
    .map(([k, v]) => "    static var " + k + " = " + JSON.stringify(v) + ";")
    .join("\n");
  snapshot.files = snapshot.files.filter(
    (f) => f.path !== "Sources/ThirdPerson.ada",
  );
  write(
    "Sources/Adventure.ada",
    "class QuestSettings {\n" + source + "\n}\n\n" + assets.adventure,
  );
  write("Sources/Feedback.ada", assets.feedback);
  write(
    "Docs/Adventure.txt",
    "Playground third-person adventure. See Docs/Store.json.txt for Ada Asset Store credits, reused media and unresolved roles.\n" +
      JSON.stringify(recipe, null, 2),
  );
  file(snapshot, ".ada/project.json").data = encode(
    JSON.stringify(meta, null, 2),
  );
  file(snapshot, scenePath(snapshot)).data = encode(
    JSON.stringify(level, null, 2),
  );
  const audioFiles = {
    score: "Score",
    jump: "Jump",
    fall: "Fall",
    contact: "Land",
    resolution: "Victory",
    interaction: "Reward",
  };
  // Credit only material actually synthesized by the branches above.
  const geometry = new Set([
    "battery",
    "flying_insect_base",
    "beacon_tower",
    "key",
    "rocket",
    "animated_gate",
    "guardian_body",
    "chaser",
    "escape_craft",
    "helipad",
    "finish_flag",
    "tree",
    "tall_tree",
    "columns",
    "ice_crystal",
    "volcanic_rock",
    "roof_1",
    "roof_2",
    "roof_3",
    "railing",
  ]);
  if (park) geometry.add("platform");
  else {
    geometry.add("ground");
    geometry.add("deck");
  }
  if (!forest) geometry.delete("tree");
  pack.retained = pack.byRole.player ? [] : ["player"];
  pack.fallbacks = [];
  for (const role of pack.gaps) {
    if (audioFiles[role]) {
      const path = "Assets/Audio/" + audioFiles[role] + ".wav";
      if (file(snapshot, path)) pack.fallbacks.push({ role, path });
    } else if (geometry.has(role))
      pack.fallbacks.push({ role, path: scenePath(snapshot) });
    else if (
      role.startsWith("fx_") ||
      (role.startsWith("hud_") && !["hud_trophy", "hud_return"].includes(role))
    )
      pack.fallbacks.push({ role, path: "Assets/UI/Quest.ui" });
  }
  return attachPack(snapshot, pack);
}
