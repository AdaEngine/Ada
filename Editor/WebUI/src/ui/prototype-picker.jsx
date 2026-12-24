import React, { useEffect, useRef, useState } from "react";
import { file } from "../documents.js";
import { t, LocalizedError } from "../localization.js";
import {
  applyPrototype,
  colors,
  loadPrototype,
  patterns,
  previewURL,
  prototypeChoice,
  texturePath,
  validRepeat,
} from "../prototype-textures.js";
import { Button, Icon } from "./controls.jsx";
import { studio } from "./state.js";
import { typedValue } from "./numeric-field.jsx";

function colorLabel(color) {
  return {
    Light: t("Light texture"),
    Dark: t("Dark"),
    Green: t("Green"),
    Orange: t("Orange"),
    Purple: t("Purple"),
    Red: t("Red"),
  }[color];
}

export function TextureField({ mesh, trigger, disabled, open }) {
  const path = texturePath(mesh.baseColorTexture);
  const choice = prototypeChoice(mesh.baseColorTexture);
  const value = choice
    ? colorLabel(choice.color) + " " + choice.pattern
    : path?.split("/").at(-1) || t("None");
  const missing =
    mesh.baseColorTexture && (!path || !file(studio.snapshot, path));
  return (
    <div className="prototype-field">
      <button
        ref={trigger}
        className="button"
        disabled={disabled}
        onClick={open}
      >
        {t("Texture")}
        <span>
          {choice && !missing && (
            <img alt="" src={previewURL(choice.color, choice.pattern)} />
          )}
          {value}
        </span>
        <Icon name="chevron" size={14} />
      </button>
      {missing && (
        <p role="alert">
          {t("Texture missing. Choose another texture or None.")}
        </p>
      )}
    </div>
  );
}

export function PrototypePicker({ revision, currentRevision, close }) {
  const mesh = studio.entity.components["AdaScene.Mesh3DComponent"];
  const choice = prototypeChoice(mesh.baseColorTexture);
  const [color, setColor] = useState(choice?.color ?? "Light");
  const [pattern, setPattern] = useState(choice?.pattern ?? null);
  const [repeat, setRepeat] = useState(
    (validRepeat(mesh.textureRepeat) ? mesh.textureRepeat : [1, 1]).map(String),
  );
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const request = useRef(null);
  const values = repeat.map((v) => typedValue(v, false));
  const invalid = !!pattern && !validRepeat(values);
  useEffect(() => () => request.current?.abort(), []);
  function cancel() {
    request.current?.abort();
    close();
  }
  async function apply(event) {
    event.preventDefault();
    if (busy || invalid || request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setBusy(true);
    setError("");
    try {
      const asset = pattern
        ? await loadPrototype(color, pattern, fetch, controller.signal)
        : null;
      if (controller.signal.aborted) return;
      if (
        currentRevision() !== revision ||
        !studio.sceneEditable ||
        revision.document.sharedSceneWrites
      )
        throw new LocalizedError("The selected object has changed.");
      revision.document.edit((snapshot) =>
        applyPrototype(snapshot, revision.selection, asset, values),
      );
      close();
      studio.changed();
    } catch (reason) {
      if (!controller.signal.aborted) {
        setError(
          reason instanceof LocalizedError
            ? reason.message
            : t("Could not load the texture. Try again."),
        );
        setBusy(false);
      }
    } finally {
      request.current = null;
    }
  }
  return (
    <section
      className="panel inspector-panel prototype-picker"
      onKeyDown={(event) => {
        if (event.key === "Escape") {
          event.preventDefault();
          event.stopPropagation();
          cancel();
        }
      }}
    >
      <div className="panel-heading">
        <h2>{studio.entity.name}</h2>
        <span>{t("3D mesh")}</span>
      </div>
      <form className="inspector-content" onSubmit={apply} aria-busy={busy}>
        <div className="prototype-row">
          <strong>{t("Texture")}</strong>Kenney · Prototype
        </div>
        <label className="field-label prototype-row">
          {t("Color")}
          <select
            autoFocus
            disabled={busy}
            value={color}
            onChange={(e) => {
              setColor(e.target.value);
              setError("");
            }}
          >
            {colors.map((name) => (
              <option key={name} value={name}>
                {colorLabel(name)}
              </option>
            ))}
          </select>
        </label>
        <div className="prototype-grid" role="group" aria-label={t("Texture")}>
          {[null, ...patterns].map((id) => {
            const label = id ? colorLabel(color) + " " + id : t("None");
            return (
              <button
                type="button"
                key={id ?? "none"}
                title={label}
                aria-label={label}
                aria-pressed={id === pattern}
                disabled={busy}
                onClick={() => {
                  setPattern(id);
                  setError("");
                }}
              >
                {id ? (
                  <>
                    <img src={previewURL(color, id)} loading="lazy" alt="" />
                    <span>{id}</span>
                  </>
                ) : (
                  label
                )}
                {id === pattern && <Icon name="check" size={15} />}
              </button>
            );
          })}
        </div>
        <div className="prototype-row prototype-repeat">
          <span>{t("Repeat")}</span>
          {["U", "V"].map((axis, i) => (
            <label key={axis} className="field-label">
              {axis}
              <input
                inputMode="decimal"
                disabled={busy || !pattern}
                value={repeat[i]}
                aria-invalid={!!pattern && !validRepeat([values[i], 1])}
                onChange={(event) =>
                  setRepeat(
                    repeat.map((v, j) => (i === j ? event.target.value : v)),
                  )
                }
              />
            </label>
          ))}
        </div>
        {(invalid || error) && (
          <p role="alert">
            {invalid
              ? t("Repeat must be greater than 0 and at most 1024.")
              : error}
          </p>
        )}
        <div className="prototype-actions">
          <Button type="button" onClick={cancel}>
            {t("Cancel")}
          </Button>
          <Button className="primary" type="submit" disabled={busy || invalid}>
            {busy ? t("Loading…") : t("Apply")}
          </Button>
        </div>
      </form>
    </section>
  );
}
