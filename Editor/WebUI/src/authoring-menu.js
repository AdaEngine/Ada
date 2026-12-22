import { t } from "./localization.js";
import { transform } from "./documents.js";
import { fileKind, displayName } from "./project-files.js";

const types = {
  transform: "AdaTransform.Transform",
  camera: "AdaRender.Camera",
  mesh3d: "AdaScene.Mesh3DComponent",
  mesh2d: "AdaSprite.Mesh2D",
  sprite: "AdaSprite.Sprite",
  sun: "AdaScene.DirectionalLightComponent",
  point: "AdaScene.PointLightComponent",
  audio: "AdaAudio.AudioSource",
  model: "AdaScene.Model3DSource",
  tilemap: "AdaTilemap.TileMapComponent",
};

const assetFields = {
  // The sound formats the engine's audio loader and the contract list.
  [types.audio]: {
    name: "source",
    match: /\.(wav|mp3|flac)$/i,
    required: true,
  },
  [types.model]: {
    name: "source",
    match: /\.(glb|gltf|vox)$/i,
    required: true,
  },
  [types.tilemap]: { name: "map", match: /\.tilemap$/i, required: true },
};

export const assetField = (typeName) => assetFields[typeName];

export const assetChoices = (snapshot, typeName) =>
  snapshot.files
    .map((f) => f.path)
    .filter(
      (path) =>
        path.startsWith("Assets/") && assetFields[typeName].match.test(path),
    )
    .sort();

const reference = (path) => "@res://" + path.slice("Assets/".length);

function defaults(contract, typeName) {
  const schema = contract.components.find((c) => c.typeName === typeName);
  return structuredClone(schema?.defaultPayload ?? {});
}

const create = (name, components) => ({
  op: "createEntity",
  id: crypto.randomUUID(),
  name,
  components,
});

const preset = (id, icon, name, build, asset) => ({
  id,
  icon,
  name,
  build,
  asset,
});

const empty = preset(
  "empty",
  "plus",
  () => t("Empty object"),
  () => ({}),
);
const camera = (projection, position) =>
  preset(
    "camera",
    "camera",
    () => t("Camera"),
    (contract, value) => ({
      [types.transform]: transform(position),
      [types.camera]: {
        ...defaults(contract, types.camera),
        projection,
        // Adding a camera must not take over the one that already renders.
        isActive: !value.entities.some(
          (e) =>
            e.components[types.camera]?.isActive !== false &&
            e.components[types.camera],
        ),
      },
    }),
  );
const audio = preset(
  "audio",
  "music",
  () => t("Audio source"),
  (contract, _, asset) => ({
    [types.audio]: {
      ...defaults(contract, types.audio),
      source: reference(asset),
    },
  }),
  types.audio,
);
const shape = (typeName, id, mesh, name) =>
  preset(id, "cube", name, (contract) => ({
    [typeName]: { ...defaults(contract, typeName), mesh },
  }));
const light = (typeName, id, name, position, rotation) =>
  preset(id, "light", name, (contract) => ({
    [types.transform]: transform(position, [1, 1, 1], rotation),
    [typeName]: defaults(contract, typeName),
  }));

export function objectPresets(dimension) {
  if (dimension === 2)
    return [
      empty,
      preset(
        "sprite",
        "image",
        () => t("Sprite"),
        (contract) => ({
          [types.sprite]: {
            ...defaults(contract, types.sprite),
            size: { width: 80, height: 80 },
          },
        }),
      ),
      shape(types.mesh2d, "square", "Quad", () => t("Square")),
      shape(types.mesh2d, "circle", "Circle", () => t("Circle")),
      camera("orthographic", [0, 0, 0]),
      audio,
    ];
  return [
    empty,
    shape(types.mesh3d, "cube", "Cube", () => t("Cube")),
    shape(types.mesh3d, "sphere", "Sphere", () => t("Sphere")),
    shape(types.mesh3d, "plane", "Plane", () => t("Plane")),
    light(
      types.sun,
      "directional-light",
      () => t("Directional light"),
      [0, 6, -4],
      [0.25, 0.2, 0, 0.94736],
    ),
    light(types.point, "point-light", () => t("Point light"), [0, 3, 0]),
    camera("perspective", [0, 3, -9]),
    audio,
  ];
}

/** `value` is the open scene; `asset` the file a preset asked for. */
export function objectOperation(item, contract, value, asset) {
  return create(item.name(), {
    [types.transform]: transform(),
    ...item.build(contract, value, asset),
  });
}

export function canPlace(path, dimension) {
  if (!path.startsWith("Assets/")) return false;
  if (assetFields[types.audio].match.test(path)) return true;
  if (fileKind(path) === "audio") return false;
  if (dimension === 2)
    return (
      fileKind(path) === "image" || assetFields[types.tilemap].match.test(path)
    );
  return assetFields[types.model].match.test(path);
}

export function placeOperation(path, contract) {
  const typeName =
    fileKind(path) === "image"
      ? types.sprite
      : Object.keys(assetFields).find((key) =>
          assetFields[key].match.test(path),
        );
  const field =
    typeName === types.sprite ? "texture" : assetFields[typeName].name;
  return create(displayName(path).replace(/\.[^.]+$/, ""), {
    [types.transform]: transform(),
    [typeName]: {
      ...defaults(contract, typeName),
      [field]: reference(path),
    },
  });
}

export function componentChoices(contract, scripts, entity) {
  const choice = (schema, group) => ({
    typeName: schema.typeName ?? schema.name,
    group,
    schema,
    present: Object.hasOwn(entity.components, schema.typeName ?? schema.name),
  });
  return [
    ...contract.components.map((schema) => choice(schema, "engine")),
    ...scripts.map((schema) => choice(schema, "script")),
  ];
}

/** The component plus any component it depends on that is still missing. */
export function addComponentOperations(
  entity,
  schema,
  contract,
  asset,
  sceneValue,
) {
  const typeName = schema.typeName ?? schema.name;
  const add = (name, payload) => ({
    op: "addComponent",
    entityID: entity.id,
    typeName: name,
    payload,
  });
  const required = (schema.requiredComponents ?? []).filter(
    // Renderable components insert Visibility themselves.
    (name) =>
      name !== "AdaRender.Visibility" &&
      !Object.hasOwn(entity.components, name),
  );
  // A camera that is not the first must not take over the one that renders.
  const another = sceneValue?.entities.some(
    (e) =>
      e.id !== entity.id &&
      e.components[types.camera] &&
      e.components[types.camera].isActive !== false,
  );
  const initial = (name, value) =>
    name === types.camera && another ? { ...value, isActive: false } : value;
  const payload = structuredClone(schema.defaultPayload ?? {});
  const field = assetFields[typeName];
  if (field && asset) payload[field.name] = reference(asset);
  return [
    ...required.map((name) =>
      add(name, initial(name, defaults(contract, name))),
    ),
    add(typeName, initial(typeName, payload)),
  ];
}

export function resetOperation(entity, typeName, schema) {
  const payload = structuredClone(schema.defaultPayload ?? {});
  const field = assetFields[typeName];
  if (field) payload[field.name] = entity.components[typeName][field.name];
  return { op: "setComponent", entityID: entity.id, typeName, payload };
}
