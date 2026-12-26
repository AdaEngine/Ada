import { LocalizedError, t } from "../localization.js";
import { parseSceneValue, stringifySceneValue } from "../scene-codec.js";
import React from "react";
import { studio } from "./state.js";
import { useState, useEffect, useMemo } from "react";
import { Icon, Mark, Button, act, entityIcon } from "./controls.jsx";
import { isNumeric, NumericField } from "./numeric-field.jsx";
import { AddComponentMenu, ComponentActions } from "./authoring-menus.jsx";
import { TextureField, PrototypePicker } from "./prototype-picker.jsx";
import { displayName, fileKind } from "../project-files.js";
import {
  environmentComponent,
  environmentGroup,
  shadowBounds,
  skyboxTexture,
  skyboxTexturePath,
} from "../environment-inspector.js";

const componentLabels = {
  Transform: () => t("Transform"),
  Camera: () => t("Camera"),
  Environment3D: () => t("Environment 3D"),
  Mesh3DComponent: () => t("3D mesh"),
  DirectionalLightComponent: () => t("Directional light"),
  PointLightComponent: () => t("Point light"),
  SpotLightComponent: () => t("Spot light"),
  ModelAnimationPlayback3DComponent: () => t("Model animation"),
  PhysicsBody3DComponent: () => t("Physics Body 3D"),
  Sprite: () => t("Sprite"),
  Audio: () => t("Audio"),
  Model3DSource: () => t("3D model"),
  SceneInstance: () => t("Scene instance"),
  AudioSource: () => t("Audio"),
};
const componentLabel = (typeName) => {
  const name = typeName.split(".").at(-1);
  return componentLabels[name] ? componentLabels[name]() : name;
};
export function SceneConflict({ path, shared, locked }) {
  const { fields, canApply } = shared.conflict;
  const resolve = (apply) => {
    if (!studio.collab.resolveScene(path, shared.revision, apply))
      studio.fail(
        new LocalizedError("The shared scene changed. Review it again."),
      );
  };
  return (
    <section
      className="shared-text-review panel"
      aria-label={t("Your pending edit needs review.")}
    >
      <p role="status">{t("Your pending edit needs review.")}</p>
      {fields.map(
        ({ key, entity, component, field, axis, current, proposed }) => {
          const name = Object.hasOwn(fieldLabels, field)
            ? fieldLabels[field]()
            : field;
          const heading = axis === null ? name : t("{0}, {1} axis", name, axis);
          const label =
            fields.length === 1
              ? heading || entity
              : [entity, component && componentLabel(component), heading]
                  .filter(Boolean)
                  .join(" / ");
          return (
            <div key={key}>
              {label && <h3>{label}</h3>}
              <div className="shared-text-compare">
                <label>
                  {t("Shared value")}
                  <textarea value={current ?? ""} readOnly rows={2} />
                </label>
                <label>
                  {t("Your edit")}
                  <textarea value={proposed ?? ""} readOnly rows={2} />
                </label>
              </div>
            </div>
          );
        },
      )}
      <div className="shared-text-actions">
        <Button onClick={() => resolve(false)} disabled={locked}>
          {t("Use shared value")}
        </Button>
        <Button
          className="primary"
          onClick={() => resolve(true)}
          disabled={locked || !canApply}
        >
          {t("Apply mine")}
        </Button>
      </div>
    </section>
  );
}

function Inspector({ readOnly = false }) {
  const s = studio,
    e = s.entity;
  const document = s.document;
  const generation = document?.contentGeneration;
  const selection = e?.id;
  const revision = useMemo(
    () => ({ document, generation, selection }),
    [document, generation, selection],
  );
  function currentRevision() {
    return s.document === document &&
      s.selected === selection &&
      document?.contentGeneration === generation &&
      !readOnly &&
      !s.running
      ? revision
      : null;
  }
  const [picker, setPicker] = useState(null);
  const trigger = React.useRef(null);
  const canTexture =
    !readOnly && !s.running && s.sceneEditable && !document?.sharedSceneWrites;
  useEffect(() => {
    if (!canTexture || picker !== revision) setPicker(null);
  }, [canTexture, picker, revision]);
  if (!e) return null;
  if (canTexture && picker === revision)
    return (
      <PrototypePicker
        revision={revision}
        currentRevision={currentRevision}
        close={() => {
          setPicker(null);
          requestAnimationFrame(() => trigger.current?.focus());
        }}
      />
    );
  return (
    <section className="panel inspector-panel">
      <div className="panel-heading">
        <h2>
          <Icon name={entityIcon(e)} size={15} />
          {e.name}
        </h2>
        <Button
          icon="close"
          label={t("Hide inspector")}
          onClick={() => {
            s.inspector = false;
            s.emit();
          }}
        />
      </div>
      <div className="inspector-content">
        <div className="object-actions">
          <Button
            icon="focus"
            label={t("Focus selected object")}
            onClick={() => s.editorCommand({ action: "focus" })}
          >
            {t("Focus")}
          </Button>
          {!readOnly && (
            <Button
              icon="plus"
              label={t("Duplicate object")}
              onClick={act(() => s.duplicateEntity())}
            >
              {t("Duplicate")}
            </Button>
          )}
        </div>
        <label className="field-label">
          {t("Name")}
          <input
            value={e.name}
            readOnly={readOnly}
            onChange={(event) =>
              s.action(() =>
                s.editScene((value) => {
                  value.entities.find((x) => x.id === e.id).name =
                    event.target.value;
                }),
              )
            }
          />
        </label>
        {Object.entries(e.components).map(([component, fields]) => (
          <div className="component" key={component}>
            <h3>
              <Icon
                name={component.includes("Transform") ? "move" : entityIcon(e)}
                size={13}
              />
              <span>{componentLabel(component)}</span>
              {!readOnly && (
                <ComponentActions
                  entityID={e.id}
                  typeName={component}
                  name={componentLabel(component)}
                />
              )}
            </h3>
            {component === "AdaScene.Mesh3DComponent" && (
              <TextureField
                mesh={fields}
                trigger={trigger}
                disabled={!canTexture}
                open={() => setPicker(revision)}
              />
            )}
            {environmentComponent(component) && (
              <EnvironmentFields
                key={e.id}
                fields={fields}
                revision={revision}
                currentRevision={currentRevision}
                readOnly={readOnly || s.running}
                onChange={(path, value) => {
                  if (!currentRevision()) return false;
                  try {
                    return s.setField(component, path, value);
                  } catch (error) {
                    s.fail(error);
                    return false;
                  }
                }}
              />
            )}
            {Object.entries(fields).map(([name, value]) =>
              environmentComponent(component) &&
              ["skybox", "shadows"].includes(name) ? null : component ===
                  "AdaScene.Mesh3DComponent" &&
                ["baseColorTexture", "textureRepeat"].includes(name) ? null : (
                <Property
                  key={`${e.id}.${name}`}
                  component={component.split(".").at(-1)}
                  name={name}
                  value={value}
                  readOnly={readOnly}
                  revision={revision}
                  currentRevision={currentRevision}
                  onPreview={
                    component === "AdaTransform.Transform" ||
                    component === "AdaEngine.Transform"
                      ? (candidate) =>
                          s.previewInspectorTransform(
                            document,
                            generation,
                            e.id,
                            {
                              ...e.components[component],
                              [name]: candidate ?? value,
                            },
                          )
                      : undefined
                  }
                  onChange={(v) => {
                    try {
                      s.setField(component, name, v);
                      return true;
                    } catch (error) {
                      s.fail(error);
                      return false;
                    }
                  }}
                />
              ),
            )}
          </div>
        ))}
        {!readOnly && (
          <AddComponentMenu entityID={e.id} labelFor={componentLabel} />
        )}
        {!readOnly && (
          <button
            className="text-button danger"
            onClick={act(() => s.removeEntity())}
          >
            <Icon name="trash" size={14} /> {t("Delete object")}
          </button>
        )}
        <small className="inspector-hint">
          {t("The selected object is included in the assistant’s context.")}
        </small>
      </div>
    </section>
  );
}
const fieldLabels = {
  name: () => t("Name"),
  enabled: () => t("Enabled"),
  isEnabled: () => t("Enabled"),
  zenithColor: () => t("Zenith color"),
  horizonColor: () => t("Horizon color"),
  groundColor: () => t("Ground color"),
  cascadeCount: () => t("Cascades"),
  splitLambda: () => t("Cascade split"),
  blendFraction: () => t("Blend fraction"),
  lightAngularRadius: () => t("Light angular radius"),
  maximumPenumbraTexels: () => t("Maximum penumbra (texels)"),
  blockerSearchTexels: () => t("Blocker search (texels)"),
  backgroundColor: () => t("Background color"),
  radiance: () => t("Light color"),
  tintColor: () => t("Tint color"),
  position: () => t("Position"),
  rotation: () => t("Rotation"),
  scale: () => t("Scale"),
  color: () => t("Color"),
  mesh: () => t("Shape"),
  size: () => t("Size"),
  metallic: () => t("Metallic"),
  roughness: () => t("Roughness"),
  intensity: () => t("Intensity"),
  isActive: () => t("Active"),
  projection: () => t("Projection"),
  renderOrder: () => t("Render order"),
  castShadows: () => t("Cast shadows"),
  receiveShadows: () => t("Receive shadows"),
  source: () => t("File"),
  volume: () => t("Volume"),
  loops: () => t("Loop"),
  autoplay: () => t("Autoplay"),
  range: () => t("Range"),
  innerConeAngle: () => t("Inner cone angle"),
  outerConeAngle: () => t("Outer cone angle"),
  clip: () => t("Clip"),
  speed: () => t("Speed"),
  repeats: () => t("Repeats"),
  isPlaying: () => t("Playing"),
  transitionDuration: () => t("Transition duration"),
  synchronizePhase: () => t("Synchronize phase"),
  mode: () => t("Body mode"),
  isTrigger: () => t("Trigger"),
  gravityScale: () => t("Gravity scale"),
  linearVelocity: () => t("Linear velocity"),
  angularVelocity: () => t("Angular velocity"),
  material: () => t("Material"),
  massProperties: () => t("Mass properties"),
  shapes: () => t("Shapes"),
};
function EnvironmentFields({
  fields,
  revision,
  currentRevision,
  readOnly,
  onChange,
}) {
  const sky = environmentGroup(fields, "skybox");
  const shadows = environmentGroup(fields, "shadows");
  const texturePath = skyboxTexturePath(sky.texture);
  const textures = studio.snapshot.files.filter(
    ({ path }) => path.startsWith("Assets/") && fileKind(path) === "image",
  );
  const canTexture =
    studio.preview.ready &&
    studio.viewportViewCapabilities?.revision ===
      studio.preview.editorRevision &&
    studio.viewportViewCapabilities?.skyboxTexture;
  const property = (group, name, value) => (
    <Property
      key={name}
      component="Environment3D"
      name={name}
      value={value}
      readOnly={readOnly}
      revision={revision}
      currentRevision={currentRevision}
      bounds={
        group === "shadows"
          ? shadowBounds[name]
          : name === "intensity"
            ? [0, 3.4e38]
            : undefined
      }
      integer={name === "cascadeCount"}
      onChange={(next) => onChange([group, name], next)}
    />
  );
  const resolutions = [
    ...new Set([256, 512, 1024, 2048, 4096, shadows.resolution]),
  ].sort((a, b) => a - b);
  return (
    <>
      <details className="environment-fields" open>
        <summary>{t("Skybox")}</summary>
        {["isEnabled", "zenithColor", "horizonColor", "groundColor"].map(
          (name) => property("skybox", name, sky[name]),
        )}
        <label className="field-label">
          {t("Texture")}
          <select
            disabled={readOnly || !canTexture}
            value={texturePath || (sky.texture ? "authored" : "")}
            onChange={(event) =>
              onChange(["skybox", "texture"], skyboxTexture(event.target.value))
            }
          >
            <option value="">{t("None")}</option>
            {sky.texture &&
              !textures.some(({ path }) => path === texturePath) && (
                <option value={texturePath || "authored"} disabled>
                  {typeof sky.texture.assetPath === "string"
                    ? displayName(sky.texture.assetPath)
                    : t("Current texture")}
                </option>
              )}
            {textures.map(({ path }) => (
              <option key={path} value={path}>
                {displayName(path)}
              </option>
            ))}
          </select>
        </label>
        {property("skybox", "intensity", sky.intensity)}
      </details>
      <details className="environment-fields" open>
        <summary>{t("Shadows")}</summary>
        {property("shadows", "isEnabled", shadows.isEnabled)}
        {property("shadows", "cascadeCount", shadows.cascadeCount)}
        <label className="field-label">
          {t("Map resolution")}
          <select
            disabled={readOnly}
            value={shadows.resolution}
            onChange={(event) =>
              onChange(["shadows", "resolution"], Number(event.target.value))
            }
          >
            {resolutions.map((size) => (
              <option
                key={size}
                value={size}
                disabled={size > 2048 && shadows.cascadeCount === 3}
              >
                {t("{0} px", size)}
              </option>
            ))}
          </select>
        </label>
        <details className="environment-fields">
          <summary>{t("Advanced")}</summary>
          {["splitLambda", "blendFraction"].map((name) =>
            property("shadows", name, shadows[name]),
          )}
          <label className="field-label">
            {t("Shadow filter")}
            <select
              disabled={readOnly}
              value={shadows.filter}
              onChange={(event) =>
                onChange(["shadows", "filter"], event.target.value)
              }
            >
              <option value="pcf">PCF</option>
              <option value="pcss">PCSS</option>
            </select>
          </label>
          {shadows.filter === "pcss" &&
            [
              "lightAngularRadius",
              "maximumPenumbraTexels",
              "blockerSearchTexels",
            ].map((name) => property("shadows", name, shadows[name]))}
        </details>
      </details>
    </>
  );
}
function Property({
  component,
  name,
  value,
  readOnly,
  revision,
  currentRevision,
  onPreview,
  onChange,
  bounds,
  integer = false,
}) {
  const [draft, setDraft] = useState(stringifySceneValue(value));
  useEffect(
    () =>
      setDraft(typeof value === "string" ? value : stringifySceneValue(value)),
    [stringifySceneValue(value)],
  );
  const label = fieldLabels[name] ? fieldLabels[name]() : name;
  if (readOnly && component !== "Environment3D")
    return (
      <label className="field-label">
        {label}
        <input
          readOnly
          value={typeof value === "string" ? value : stringifySceneValue(value)}
        />
      </label>
    );
  if (Array.isArray(value) && value.every(isNumeric))
    return (
      <div
        className="field-label numeric-vector"
        role="group"
        aria-label={label}
      >
        {label}
        <div
          className="numeric-vector-input"
          data-columns={value.length}
          style={{ "--columns": value.length }}
        >
          {value.map((number, index) => {
            const axis = ["X", "Y", "Z", "W"][index] ?? String(index + 1);
            return (
              <NumericField
                key={index}
                label={t("{0}, {1} axis", label, axis)}
                value={number}
                axis={axis}
                axisIndex={index}
                revision={revision}
                currentRevision={currentRevision}
                onPreview={
                  onPreview
                    ? (candidate) => {
                        if (candidate === null) {
                          onPreview(null);
                          return;
                        }
                        const next = [...value];
                        next[index] = candidate;
                        onPreview(next);
                      }
                    : undefined
                }
                onChange={(candidate) => {
                  const next = [...value];
                  next[index] = candidate;
                  return onChange(next);
                }}
              />
            );
          })}
        </div>
      </div>
    );
  if (isNumeric(value) && !readOnly) {
    const materialFactor =
      component === "Mesh3DComponent" &&
      ["roughness", "metallic"].includes(name);
    return (
      <div className="field-label" role="group" aria-label={label}>
        {label}
        <NumericField
          label={label}
          value={value}
          revision={revision}
          currentRevision={currentRevision}
          onChange={onChange}
          bounds={bounds ?? (materialFactor ? [0, 1] : undefined)}
          integer={
            integer || (component === "Camera" && name === "renderOrder")
          }
        />
      </div>
    );
  }
  if (value && typeof value === "object" && "red" in value) {
    const hex =
      "#" +
      ["red", "green", "blue"]
        .map((c) =>
          Math.round(Math.max(0, Math.min(1, value[c])) * 255)
            .toString(16)
            .padStart(2, "0"),
        )
        .join("");
    return (
      <label className="field-label color-field">
        {fieldLabels[name] ? fieldLabels[name]() : name}
        <span>
          <input
            type="color"
            aria-label={fieldLabels[name] ? fieldLabels[name]() : name}
            value={hex}
            disabled={readOnly}
            onChange={(e) => {
              const v = e.target.value;
              onChange({
                ...value,
                red: parseInt(v.slice(1, 3), 16) / 255,
                green: parseInt(v.slice(3, 5), 16) / 255,
                blue: parseInt(v.slice(5, 7), 16) / 255,
              });
            }}
          />
          {hex.toUpperCase()}
        </span>
      </label>
    );
  }
  if (typeof value === "boolean")
    return (
      <label className="check-field">
        {fieldLabels[name] ? fieldLabels[name]() : name}
        <input
          type="checkbox"
          role={component === "Environment3D" ? "switch" : undefined}
          disabled={readOnly}
          checked={value}
          onChange={(e) => onChange(e.target.checked)}
        />
      </label>
    );
  return (
    <label className="field-label">
      {fieldLabels[name] ? fieldLabels[name]() : name}
      <input
        value={draft}
        readOnly={readOnly}
        onChange={(e) => setDraft(e.target.value)}
        onBlur={() => {
          if (readOnly) return;
          try {
            onChange(
              typeof value === "string" ? draft : parseSceneValue(draft),
            );
          } catch {
            setDraft(stringifySceneValue(value));
          }
        }}
        onKeyDown={(e) => {
          if (e.key === "Enter") e.target.blur();
        }}
      />
    </label>
  );
}

export { Inspector };
