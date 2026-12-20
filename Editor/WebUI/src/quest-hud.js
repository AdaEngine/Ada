import { resource } from "./quest-store.js";
// The HUD is a portable scene overlay. Text bindings are owned by the game.
export function questHud(title, accent, world, preview, store) {
  let serial = 0;
  const node = (type, args = {}, children = [], modifiers = []) => ({
    id: "q" + serial++,
    type,
    arguments: Object.fromEntries(
      Object.entries(args).map(([k, v]) => [
        k,
        typeof v === "object" ? v : { value: v },
      ]),
    ),
    ...(children.length ? { children } : {}),
    ...(modifiers.length ? { modifiers } : {}),
  });
  const text = (value, size, color = "#ffffff") =>
    node(
      "Text",
      { text: value },
      [],
      [node("fontSize", { value: size }), node("foregroundColor", { color })],
    );
  const frame = (width, height) => node("frame", { width, height });
  const shape = (type, w, h, color) => node(type, { color }, [], [frame(w, h)]);
  const badge = world === "forest" || world === "ice";
  const icons = {
    forest: [
      [5, 5],
      [9, 9],
      [5, 5],
    ],
    ice: [
      [5, 14],
      [5, 14],
      [5, 14],
      [2, 6],
    ],
    roofs: [
      [5, 8],
      [6, 18],
      [4, 12],
    ],
    lava: [
      [4, 5],
      [7, 15],
      [4, 9],
    ],
    station: [
      [4, 12],
      [10, 4],
      [4, 12],
    ],
    ruins: [
      [6, 18],
      [5, 7],
      [6, 18],
    ],
  };
  const bars = icons[world].map(([w, h], i) =>
    shape(
      world === "forest" ? "Circle" : "Rectangle",
      w,
      h,
      i === 1 ? "#ffffff" : accent,
    ),
  );
  const image = (item, size) =>
    node(
      "Image",
      { path: resource(item), resizable: true },
      [],
      [frame(size, size)],
    );
  const badgeAsset = Object.values(store).find(
    (x) =>
      x.role.startsWith("hud_") &&
      !["hud_trophy", "hud_return", "hud_locked", "hud_unlocked"].includes(
        x.role,
      ),
  );
  const symbol = badgeAsset
    ? image(badgeAsset, 23)
    : node("HStack", { spacing: 3 }, bars);
  const lock = (item) => (item ? image(item, 24) : symbol);
  const mark =
    store.hud_locked || store.hud_unlocked
      ? node("If", { condition: { binding: "unlocked" } }, [
          lock(store.hud_unlocked),
          lock(store.hud_locked),
        ])
      : symbol;
  const effect = Object.values(store).find((x) => x.role.startsWith("fx_"));
  const banner = node(
    "HStack",
    { spacing: 10 },
    [
      node(
        "ZStack",
        {},
        [
          node("If", { condition: { binding: "pulse" } }, [
            effect ? image(effect, 30) : shape("Circle", 30, 30, accent + "88"),
          ]),
          mark,
        ],
        [frame(30, 30)],
      ),
      node("VStack", { spacing: 3 }, [
        text(title, 13, accent),
        text({ binding: "goal" }, 17),
      ]),
      shape("Rectangle", 1, 28, "#536578"),
      text({ binding: "progress" }, 20, accent),
    ],
    [
      node("padding", { value: 12 }),
      node("background", { color: "#101b30ee" }),
      node("mask", { shape: "roundedRectangle", cornerRadius: badge ? 18 : 6 }),
    ],
  );
  const gauge = node("ZStack", { alignment: "leading" }, [
    shape("Rectangle", 200, 5, "#202a42"),
    shape("Rectangle", { binding: "fill" }, 5, accent),
  ]);
  const result = node(
    "VStack",
    { spacing: 8 },
    [
      ...(store.hud_trophy
        ? [
            node("If", { condition: { binding: "won" } }, [
              image(store.hud_trophy, 32),
            ]),
          ]
        : []),
      text(title, 15, accent),
      text({ binding: "goal" }, 34),
      shape("Rectangle", 98, 3, accent),
      node("HStack", { spacing: 8 }, [
        ...(store.hud_return ? [image(store.hud_return, 18)] : []),
        text({ binding: "progress" }, 18),
      ]),
    ],
    [
      node("padding", { value: 20 }),
      node("background", { color: "#0c152bf2" }),
      node("mask", { shape: "roundedRectangle", cornerRadius: 18 }),
    ],
  );
  const root = node(
    "VStack",
    { spacing: 6 },
    [
      node("HStack", {}, [
        node("If", { condition: { binding: "finished" } }, [
          result,
          node("VStack", { spacing: 2 }, [banner, gauge]),
        ]),
        node("Spacer"),
      ]),
      node("Spacer"),
    ],
    [
      node("padding", { value: 18 }),
      node("allowsHitTesting", { value: false }),
    ],
  );
  const fields = Object.keys(preview);
  const bindings = Object.fromEntries(
    fields.map((field) => [field, { script: "quest.hud", field }]),
  );
  return {
    document: {
      format: "ada.ui",
      schemaVersion: 1,
      inputs: fields.map((name) =>
        typeof preview[name] === "boolean"
          ? { name, type: "bool", defaultValue: false }
          : name === "fill"
            ? { name, type: "number", defaultValue: 0 }
            : { name, type: "string", defaultValue: "" },
      ),
      root,
    },
    components: {
      "quest.display": {},
      "AdaUI.UIComponent": {
        kind: "ui",
        path: "@res://UI/Quest.ui",
        behaviour: "overlay",
        scriptBindings: JSON.stringify(bindings),
      },
      "AdaScene.ScriptableComponents": {
        scripts: [{ version: 1, type: "quest.hud", payload: preview }],
      },
    },
  };
}
