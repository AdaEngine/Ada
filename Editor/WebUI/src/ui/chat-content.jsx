import { storeChoice, storeStale } from "../store-replies.js";
import { t } from "../localization.js";
import React from "react";
import { resolve, failures } from "../a2ui.js";
import { studio } from "./state.js";
import { StorePicker } from "./agent-work.jsx";
import { identity } from "../chat.js";
import { Button, act } from "./controls.jsx";
export { Markdown } from "./rich-reply.jsx";
export function A2UICard({ surface }) {
  const s = studio,
    r = surface;
  if (r.storeChoice && r.status === "submitted") {
    const labels = Object.values(r.components)
      .filter(
        (c) =>
          c.component === "Toggle" &&
          (r.data.preset === "all" ||
            (r.data.preset === "custom"
              ? r.data[c.id]
              : c.id === "item" + r.data.preset)),
      )
      .map((c) => c.label);
    return (
      <section className="a2ui-card store-choice">
        <strong>{t("Sent")}</strong>
        <p>{t("Selected: {0}", labels.join(", "))}</p>
      </section>
    );
  }
  const stale = storeStale(s, r) && r.status === "ready";
  let choiceError = "";
  if (r.storeChoice && !stale && r.status === "ready") {
    try {
      storeChoice(s, r);
    } catch (error) {
      choiceError = error.message;
    }
  }
  const disabled =
    r.incomplete ||
    stale ||
    s.running ||
    r.owner !== identity(s) ||
    ["receiving", "submitting", "submitted", "cancelled", "failed"].includes(
      r.status,
    );
  if (r.storeChoice && r.status === "ready" && !stale)
    return <StorePicker studio={s} surface={r} disabled={disabled} />;
  const edit = (path, value) =>
    s.action(() => s.editSurface(r.id, r.generation, path, value));
  const render = (id, depth = 0) => {
    if (depth > 64) return null;
    const c = r.components[id];
    if (!c) return null;
    const annotation = {
      "data-annotation-component": id,
      "data-annotation-surface": r.id,
      "data-annotation-generation": r.generation,
    };
    const value = (prop) => resolve(c[prop], r.data),
      errors = failures(c, r.data),
      label = value("label");
    let control;
    switch (c.component) {
      case "Column":
      case "Row":
        return (
          <div
            key={id}
            {...annotation}
            className={"a2ui-" + c.component.toLowerCase()}
            style={{ gap: c.spacing ?? 12 }}
          >
            {c.children.map((child) => render(child, depth + 1))}
          </div>
        );
      case "Text":
        return (
          <p key={id} {...annotation}>
            {value("text")}
          </p>
        );
      case "TextField":
        control = (
          <input
            aria-label={c.placeholder || id}
            placeholder={c.placeholder || ""}
            value={value("text") ?? ""}
            onChange={(e) => edit(c.text.path, e.target.value)}
            disabled={disabled}
          />
        );
        break;
      case "Toggle":
        if (r.storeChoice && r.data.preset !== "custom") return null;
        control = (
          <label>
            <input
              type="checkbox"
              checked={value("value") ?? false}
              onChange={(e) => edit(c.value.path, e.target.checked)}
              disabled={disabled}
            />
            {label}
          </label>
        );
        break;
      case "ChoicePicker":
        control = (
          <label>
            {label}
            <select
              aria-label={label || id}
              value={value("value") ?? ""}
              onChange={(e) => edit(c.value.path, e.target.value)}
              disabled={disabled}
            >
              <option value="">{t("Choose…")}</option>
              {c.options.map((o) => (
                <option key={o.value} value={o.value}>
                  {o.label}
                </option>
              ))}
            </select>
          </label>
        );
        break;
      case "Slider":
        control = (
          <label>
            {id} · {value("value") ?? c.min}
            <input
              aria-label={id}
              type="range"
              min={c.min}
              max={c.max}
              step={c.step || "any"}
              value={value("value") ?? c.min}
              onChange={(e) => edit(c.value.path, Number(e.target.value))}
              disabled={disabled}
            />
          </label>
        );
        break;
      case "Button": {
        const event = c.action.event;
        if (event.name === "editor.color.pick") {
          const context = resolve(event.context || {}, r.data),
            color = /^#[a-f\d]{6,8}$/i.test(context.value || "")
              ? context.value.slice(0, 7)
              : "#ffffff";
          control = (
            <label className="a2ui-color">
              {value("text")}
              <input
                aria-label={value("text")}
                type="color"
                value={color}
                disabled={disabled}
                onChange={(e) => edit(context.binding, e.target.value)}
              />
            </label>
          );
        } else
          control = (
            <button
              className="button primary"
              disabled={
                disabled ||
                errors.length > 0 ||
                !!choiceError ||
                (s.session.mode === "plan" && event.name.startsWith("editor."))
              }
              onClick={act(() => s.submitSurface(r.id, r.generation, id))}
            >
              {value("text")}
            </button>
          );
        break;
      }
      default:
        return null;
    }
    return (
      <div key={id} className="a2ui-control" {...annotation}>
        {control}
        {errors.map((e, i) => (
          <small key={i} className="field-error">
            {e}
          </small>
        ))}
      </div>
    );
  };
  return (
    <section
      className={r.storeChoice ? "a2ui-card store-choice" : "a2ui-card"}
      aria-label={t("Interactive card {0}", r.id)}
    >
      <header>
        <strong>
          {r.storeChoice ? t("What should we add to the scene?") : r.id}
        </strong>
        <span>
          {
            {
              receiving: t("Receiving form…"),
              ready: t("Ready"),
              submitting: t("Sending…"),
              submitted: t("Sent"),
              failed: t("Error"),
              cancelled: t("Interrupted"),
            }[r.status]
          }
        </span>
      </header>
      {render("root")}
      {stale && (
        <p className="field-error">{t("Review this Store selection again.")}</p>
      )}
      {choiceError && r.data.preset && (
        <p className="field-error">{choiceError}</p>
      )}
      {r.error && (
        <p className="field-error" role="status">
          {r.error}
        </p>
      )}
      {r.owner !== identity(s) && (
        <p className="muted">
          {t("Select the original agent to use this card.")}
        </p>
      )}
      {(!r.storeChoice ||
        r.status === "failed" ||
        r.status === "cancelled") && (
        <footer>
          {!r.incomplete &&
            ["failed", "cancelled"].includes(r.status) &&
            r.components.root && (
              <Button
                disabled={s.running || r.owner !== identity(s)}
                onClick={act(() => s.restoreSurface(r.id, r.generation))}
              >
                {t("Restore card")}
              </Button>
            )}
          <Button
            icon="code"
            disabled={
              s.running ||
              r.owner !== identity(s) ||
              !["ready", "submitted"].includes(r.status)
            }
            onClick={act(() => s.exportSurface(r.id, r.generation))}
          >
            {t("Open .ui")}
          </Button>
          {r.lastApplication && (
            <Button
              icon="undo"
              disabled={disabled}
              onClick={act(() => s.undoSurface(r.id, r.generation))}
            >
              {t("Undo application")}
            </Button>
          )}
        </footer>
      )}
    </section>
  );
}
