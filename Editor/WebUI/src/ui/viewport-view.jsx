import React, { useEffect, useId, useRef, useState } from "react";
import { t } from "../localization.js";
import { Button, Icon } from "./controls.jsx";
import "./viewport-view.css";

export function ViewportViewMenu({ studio }) {
  const [open, setOpen] = useState(false);
  const root = useRef(null);
  const trigger = useRef(null);
  const id = useId();
  const prefs = studio.viewportView;
  const support = studio.viewportViewCapabilities;
  const canOverlay =
    studio.preview.ready &&
    support?.revision === studio.preview.editorRevision &&
    support?.overlays;
  const canWireframe =
    studio.preview.ready &&
    studio.dimension === 3 &&
    support?.revision === studio.preview.editorRevision &&
    support?.wireframe;

  useEffect(() => {
    if (!open) return;
    const pointer = (event) => {
      if (!root.current?.contains(event.target)) setOpen(false);
    };
    const key = (event) => {
      if (event.key !== "Escape") return;
      event.preventDefault();
      event.stopPropagation();
      setOpen(false);
      trigger.current?.focus();
    };
    document.addEventListener("pointerdown", pointer);
    document.addEventListener("keydown", key);
    return () => {
      document.removeEventListener("pointerdown", pointer);
      document.removeEventListener("keydown", key);
    };
  }, [open]);

  const toggle = (key, label, disabled = false) => (
    <label key={key} className="viewport-view-option">
      {label}
      <input
        type="checkbox"
        role="switch"
        checked={prefs[key] && !disabled}
        disabled={disabled}
        onChange={(event) => studio.setViewportView(key, event.target.checked)}
      />
    </label>
  );
  return (
    <div
      className="viewport-view-menu"
      ref={root}
      onBlur={(event) => {
        if (
          event.relatedTarget &&
          !event.currentTarget.contains(event.relatedTarget)
        )
          setOpen(false);
      }}
    >
      <button
        type="button"
        className={`button viewport-view-trigger${open ? " active" : ""}`}
        ref={trigger}
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen(!open)}
      >
        {t("View")} <Icon name="chevron" size={13} />
      </button>
      {open && (
        <section
          className="viewport-view-options panel"
          id={id}
          aria-label={t("View")}
        >
          <strong>{t("Display")}</strong>
          <div
            className="viewport-view-modes"
            role="group"
            aria-label={t("Display")}
          >
            {[
              ["solid", t("Solid")],
              ["wireframe", t("Wireframe")],
            ].map(([mode, label]) => (
              <Button
                key={mode}
                active={mode === (canWireframe ? prefs.mode : "solid")}
                aria-pressed={mode === (canWireframe ? prefs.mode : "solid")}
                disabled={mode === "wireframe" && !canWireframe}
                onClick={() => studio.setViewportView("mode", mode)}
              >
                {label}
              </Button>
            ))}
          </div>
          {studio.dimension === 3 && studio.preview.ready && !canWireframe && (
            <small>{t("Wireframe requires a compatible 3D Player.")}</small>
          )}
          {toggle("gizmos", t("Gizmos"), !canOverlay)}
          {toggle("grid", t("Grid"), !canOverlay || studio.dimension !== 3)}
          <hr />
          {toggle("fps", t("FPS"), !canOverlay)}
          {toggle("statistics", t("Statistics"))}
        </section>
      )}
    </div>
  );
}

export function ViewportStatistics({ studio, surface }) {
  const [timing, setTiming] = useState(null);
  const [size, setSize] = useState(null);
  const { preview, viewportView } = studio;
  useEffect(() => {
    preview.onFrameTiming = setTiming;
    return () => {
      preview.onFrameTiming = null;
    };
  }, [preview]);
  useEffect(() => {
    const node = surface.current;
    if (
      !viewportView.statistics ||
      !node ||
      typeof ResizeObserver === "undefined"
    )
      return;
    const measure = () => setSize([node.clientWidth, node.clientHeight]);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    return () => observer.disconnect();
  }, [surface, viewportView.statistics]);
  const fps = timing?.fps;
  const interval = timing?.frameTime;
  return (
    <div className="viewport-statistics">
      {viewportView.fps && (
        <span className="panel">{t("{0} FPS", fps ?? "—")}</span>
      )}
      {viewportView.statistics && (
        <section className="panel">
          <strong>{t("Statistics")}</strong>
          <dl>
            <dt>{t("Viewport")}</dt>
            <dd>{size ? t("{0} × {1}", ...size) : "—"}</dd>
            <dt>{t("Objects")}</dt>
            <dd>{studio.scene.entities.length}</dd>
            <dt>{t("Frame interval")}</dt>
            <dd>{interval == null ? "—" : t("{0} ms", interval.toFixed(1))}</dd>
          </dl>
        </section>
      )}
    </div>
  );
}
