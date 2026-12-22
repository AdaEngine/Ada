import React, { useEffect, useRef, useState } from "react";
import { t } from "../localization.js";
import {
  composeDrawing,
  drawingColors,
  extendStroke,
  isVisible,
  newStroke,
  renderStrokes,
} from "../drawing.js";
import { studio } from "./state.js";
import { Button } from "./controls.jsx";
import { AnnotationViewport } from "./annotations.jsx";

function drawingState() {
  studio.drawing ||= {
    tool: "pen",
    color: drawingColors[0],
    strokes: [],
    frame: null,
    error: "",
    note: "",
  };
  return studio.drawing;
}

/** Freezes the Player's current frame once per drawing. */
function useFrozenFrame(drawing) {
  const s = studio;
  useEffect(() => {
    if (!drawing || drawing.frame || !s.preview.ready) return;
    const fail = (error) => {
      if (s.drawing !== drawing) return;
      drawing.error = error.message;
      s.emit();
    };
    s.preview.message("capture", {}).then((data) => {
      const image = new Image();
      image.onload = () => {
        if (s.drawing !== drawing) return;
        drawing.frame = image;
        drawing.error = "";
        s.emit();
      };
      image.onerror = () =>
        fail(new Error(t("The preview image is unavailable")));
      image.src = data;
    }, fail);
  }, [drawing, s.preview.ready]);
}

function Canvas({ drawing }) {
  const s = studio,
    canvas = useRef(),
    current = useRef(null),
    [text, setText] = useState(null),
    dropped = useRef(false);
  const paint = () => {
    const element = canvas.current;
    if (!element) return;
    const box = element.getBoundingClientRect();
    const ratio = globalThis.devicePixelRatio || 1;
    element.width = Math.max(1, Math.round(box.width * ratio));
    element.height = Math.max(1, Math.round(box.height * ratio));
    const context = element.getContext("2d");
    context.clearRect(0, 0, element.width, element.height);
    renderStrokes(
      context,
      current.current ? [...drawing.strokes, current.current] : drawing.strokes,
      element.width,
      element.height,
    );
  };
  useEffect(paint);
  const point = (event) => {
    const box = canvas.current.getBoundingClientRect();
    return [
      Math.max(0, Math.min(1, (event.clientX - box.left) / box.width)),
      Math.max(0, Math.min(1, (event.clientY - box.top) / box.height)),
    ];
  };
  const commit = (stroke) => {
    if (stroke && isVisible(stroke) && drawing.strokes.length < 200)
      drawing.strokes.push(stroke);
    s.emit();
  };
  const finish = () => {
    const stroke = current.current;
    current.current = null;
    commit(stroke);
  };
  const finishText = (keep) => {
    setText(null);
    if (keep && text) commit(text);
  };
  return (
    <>
      <canvas
        ref={canvas}
        aria-label={t("Drawing area")}
        onPointerDown={(event) => {
          if (event.button !== 0) return;
          event.preventDefault();
          const stroke = newStroke(drawing.tool, drawing.color, point(event));
          if (drawing.tool === "text") {
            finishText(true);
            dropped.current = false;
            setText({ ...stroke, text: "" });
            return;
          }
          event.currentTarget.setPointerCapture(event.pointerId);
          current.current = stroke;
          paint();
        }}
        onPointerMove={(event) => {
          if (!current.current) return;
          current.current = extendStroke(current.current, point(event));
          paint();
        }}
        onPointerUp={finish}
        onPointerCancel={finish}
      />
      {text && (
        <input
          className="drawing-text"
          data-drawing-text
          autoFocus
          aria-label={t("Label text")}
          maxLength={80}
          value={text.text}
          style={{
            left: `${text.points[0][0] * 100}%`,
            top: `${text.points[0][1] * 100}%`,
            color: text.color,
          }}
          onChange={(event) => setText({ ...text, text: event.target.value })}
          onBlur={() => {
            if (dropped.current) dropped.current = false;
            else finishText(true);
          }}
          onKeyDown={(event) => {
            if (event.key === "Enter") finishText(true);
            if (event.key === "Escape") {
              event.stopPropagation();
              // Removing the field may blur it; that must not commit the label.
              dropped.current = true;
              finishText(false);
            }
          }}
        />
      )}
    </>
  );
}

/** Inside the stage: the frozen frame, or targeted picking with the cursor. */
export function DrawingSurface() {
  const s = studio;
  const drawing = s.annotationMode ? drawingState() : null;
  useFrozenFrame(drawing);
  if (!drawing) return null;
  if (drawing.tool === "cursor") return <AnnotationViewport />;
  return (
    <div className="drawing-surface" data-annotation-ui>
      {drawing.frame && <img src={drawing.frame.src} alt="" />}
      {drawing.frame && <Canvas drawing={drawing} />}
      {!drawing.frame && (
        <p role="status">
          {drawing.error || t("Capturing the current frame…")}
        </p>
      )}
    </div>
  );
}

const tools = [
  ["cursor", "focus", () => t("Select object")],
  ["pen", "pen", () => t("Pen")],
  ["rect", "square", () => t("Rectangle")],
  ["arrow", "pointer", () => t("Arrow")],
  ["text", "text", () => t("Text")],
];
const colorNames = [() => t("Red"), () => t("Yellow"), () => t("Blue")];

/** Over the viewport: drawing tools and the attach bar. */
export function DrawingBar() {
  const s = studio;
  const drawing = s.annotationMode && s.drawing;
  if (!drawing) return null;
  const change = (patch) => {
    Object.assign(drawing, patch);
    s.emit();
  };
  const attach = () =>
    s.action(() =>
      s.attachDrawing(
        composeDrawing(drawing.frame, drawing.strokes),
        drawing.note,
      ),
    );
  return (
    <>
      <div
        className="drawing-tools panel"
        role="toolbar"
        aria-label={t("Drawing tools")}
        data-annotation-ui
      >
        {tools.map(([tool, icon, label]) => (
          <Button
            key={tool}
            icon={icon}
            label={label()}
            active={drawing.tool === tool}
            onClick={() => change({ tool })}
          />
        ))}
        <span className="divider" />
        {drawingColors.map((color, index) => (
          <button
            key={color}
            type="button"
            className="drawing-color"
            style={{ "--color": color }}
            title={colorNames[index]()}
            aria-label={colorNames[index]()}
            aria-pressed={drawing.color === color}
            onClick={() => change({ color })}
          />
        ))}
        <span className="divider" />
        <Button
          icon="undo"
          label={t("Undo stroke")}
          disabled={!drawing.strokes.length}
          onClick={() => change({ strokes: drawing.strokes.slice(0, -1) })}
        />
        <Button
          icon="trash"
          label={t("Clear drawing")}
          disabled={!drawing.strokes.length}
          onClick={() => change({ strokes: [] })}
        />
        <Button
          icon="close"
          label={t("Cancel annotation")}
          onClick={() => s.cancelAnnotation()}
        />
      </div>
      {drawing.tool !== "cursor" && (
        <form
          className="drawing-attach panel"
          data-annotation-ui
          onSubmit={(event) => {
            event.preventDefault();
            if (
              drawing.frame &&
              (drawing.strokes.length || drawing.note.trim())
            )
              attach();
          }}
        >
          <input
            aria-label={t("What should change?")}
            placeholder={t("What should change?")}
            maxLength={4000}
            value={drawing.note}
            onChange={(event) => change({ note: event.target.value })}
          />
          <button
            className="button primary"
            disabled={
              !drawing.frame || !(drawing.strokes.length || drawing.note.trim())
            }
          >
            {t("Attach to chat")}
          </button>
          {!s.model?.vision && (
            <p>
              {t(
                "This model receives text context only. Choose a vision model to include the image.",
              )}
            </p>
          )}
        </form>
      )}
    </>
  );
}
