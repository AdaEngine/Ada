import React, { useId, useLayoutEffect, useRef, useState } from "react";
import { currentLanguage, t } from "../localization.js";
import { parseSceneValue } from "../scene-codec.js";

const integerText = /^[+-]?\d+$/;
const decimalText = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i;
const directions = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 };

export function isNumeric(value) {
  return typeof value === "number" || typeof value === "bigint";
}

export function typedValue(draft, integer) {
  const text = draft.trim().replace("−", "-");
  if (integerText.test(text)) {
    const parsed = parseSceneValue(text);
    return isNumeric(parsed) ? parsed : undefined;
  }
  const decimal = currentLanguage() === "ru" ? text.replace(",", ".") : text;
  if (integer || !decimalText.test(decimal)) return undefined;
  const value = Number(decimal);
  return Number.isFinite(value) ? value : undefined;
}

function adjustedValue(value, steps, step, integer, bounds) {
  if (!steps) return value;
  if (integer) {
    if (typeof value !== "bigint" && !Number.isSafeInteger(value)) return value;
    const result = BigInt(value) + BigInt(steps);
    return parseSceneValue(String(result));
  }
  const result = value + steps * step;
  if (!Number.isFinite(result)) return value;
  return bounds ? Math.max(bounds[0], Math.min(bounds[1], result)) : result;
}

function display(value) {
  if (typeof value === "bigint") return String(value);
  const text = String(Number(value.toPrecision(10)));
  return currentLanguage() === "ru" ? text.replace(".", ",") : text;
}

export function NumericField({
  label,
  value,
  axis,
  axisIndex,
  revision,
  currentRevision,
  onPreview,
  onChange,
  bounds,
  integer = false,
}) {
  const wholeNumber = integer || typeof value === "bigint";
  const step = wholeNumber ? 1 : 0.01;
  const [draft, setDraft] = useState(null);
  const [preview, setPreview] = useState(null);
  const [pressed, setPressed] = useState(false);
  const [error, setError] = useState("");
  const gesture = useRef(null);
  const editingRevision = useRef(null);
  const button = useRef(null);
  const input = useRef(null);
  const restoreFocus = useRef(false);
  const id = useId();

  function clearGesture(restore = true) {
    const active = gesture.current;
    gesture.current = null;
    if (restore && active?.published) active.preview?.(null);
    setPressed(false);
    setPreview(null);
  }

  useLayoutEffect(
    () => () => {
      const active = gesture.current;
      if (active?.published) active.preview?.(null);
    },
    [],
  );

  function endEditing(focus) {
    editingRevision.current = null;
    restoreFocus.current = focus;
    setDraft(null);
    setError("");
  }

  useLayoutEffect(() => {
    if (gesture.current && gesture.current.revision !== revision)
      clearGesture();
    if (
      editingRevision.current !== null &&
      editingRevision.current !== revision
    )
      endEditing(false);
  }, [revision]);

  useLayoutEffect(() => {
    if (input.current) {
      input.current.focus();
      input.current.select();
    } else if (restoreFocus.current) {
      restoreFocus.current = false;
      button.current?.focus();
    }
  }, [draft !== null]);

  function openEditor() {
    const current = currentRevision();
    if (current === null) return;
    editingRevision.current = current;
    setDraft(
      currentLanguage() === "ru"
        ? String(value).replace(".", ",")
        : String(value),
    );
  }

  function commit(candidate, expected) {
    if (
      expected !== null &&
      currentRevision() === expected &&
      candidate !== value
    )
      return onChange(candidate);
    return false;
  }

  function submit(focus) {
    const expected = editingRevision.current;
    if (expected === null || expected !== currentRevision()) {
      endEditing(false);
      return;
    }
    const candidate = typedValue(draft, wholeNumber);
    const message =
      candidate === undefined
        ? wholeNumber
          ? t("Enter a whole number.")
          : t("Enter a number.")
        : bounds && (candidate < bounds[0] || candidate > bounds[1])
          ? t("Enter a number from {0} to {1}.", bounds[0], bounds[1])
          : "";
    if (message && focus) {
      setError(message);
      return;
    }
    endEditing(focus);
    if (!message) commit(candidate, expected);
  }

  function pointerDown(event) {
    if (event.button !== 0 || !event.isPrimary || gesture.current) return;
    const current = currentRevision();
    if (current === null) return;
    gesture.current = {
      id: event.pointerId,
      revision: current,
      x: event.clientX,
      y: event.clientY,
      lastX: event.clientX,
      pending: 0,
      value,
      anchor: value,
      preview: onPreview,
      steps: 0,
      mode: "pending",
    };
    event.currentTarget.setPointerCapture?.(event.pointerId);
    setPressed(true);
  }

  function pointerMove(event) {
    const drag = gesture.current;
    if (!drag || drag.id !== event.pointerId || drag.mode === "vertical")
      return;
    if (currentRevision() !== drag.revision) {
      clearGesture();
      return;
    }
    const dx = event.clientX - drag.x;
    const dy = event.clientY - drag.y;
    if (drag.mode === "pending") {
      const threshold = event.pointerType === "touch" ? 9 : 5;
      if (Math.max(Math.abs(dx), Math.abs(dy)) < threshold) return;
      if (Math.abs(dy) >= Math.abs(dx)) {
        drag.mode = "vertical";
        setPressed(false);
        return;
      }
      drag.mode = "adjust";
      drag.lastX = drag.x + Math.sign(dx) * threshold;
    }
    const delta = event.clientX - drag.lastX;
    drag.pending += delta;
    drag.lastX = event.clientX;
    const steps = Math.trunc(drag.pending / 3);
    drag.pending -= steps * 3;
    const previous = drag.value;
    drag.steps += steps;
    drag.value = adjustedValue(
      drag.anchor,
      drag.steps,
      step,
      wholeNumber,
      bounds,
    );
    if (
      bounds &&
      ((delta < 0 && drag.value <= bounds[0]) ||
        (delta > 0 && drag.value >= bounds[1]))
    ) {
      drag.pending = 0;
      drag.anchor = drag.value;
      drag.steps = 0;
    }
    if (drag.preview && drag.value !== previous) {
      drag.preview(drag.value);
      drag.published = true;
    }
    setPreview({ value: drag.value, ticks: dx % 8 });
  }

  function pointerUp(event) {
    const drag = gesture.current;
    if (!drag || drag.id !== event.pointerId) return;
    clearGesture(false);
    const committed =
      drag.mode === "adjust" && commit(drag.value, drag.revision);
    if (!committed && drag.published) drag.preview?.(null);
    if (drag.revision !== currentRevision()) return;
    if (drag.mode === "pending") openEditor();
  }

  function pointerCancel(event) {
    if (gesture.current?.id === event.pointerId) clearGesture();
  }

  const phase = preview
    ? "adjust"
    : draft !== null
      ? "edit"
      : pressed
        ? "pressed"
        : "idle";
  const hint = t("Click to type or drag to adjust");
  return (
    <div
      className="numeric-field"
      data-phase={phase}
      data-invalid={error ? "" : undefined}
    >
      {axis && (
        <span className={`numeric-axis axis-${axisIndex}`} aria-hidden="true">
          {axis}
        </span>
      )}
      {draft !== null ? (
        <input
          ref={input}
          aria-label={label}
          aria-invalid={Boolean(error)}
          aria-describedby={error ? id : undefined}
          inputMode={wholeNumber ? "numeric" : "decimal"}
          value={draft}
          onChange={(event) => {
            setDraft(event.target.value);
            setError("");
          }}
          onBlur={() => {
            if (editingRevision.current !== null) submit(false);
          }}
          onKeyDown={(event) => {
            if (
              event.nativeEvent.isComposing ||
              !["Enter", "Escape"].includes(event.key)
            )
              return;
            event.preventDefault();
            event.stopPropagation();
            if (event.key === "Escape") endEditing(true);
            else submit(true);
          }}
        />
      ) : (
        <button
          type="button"
          ref={button}
          aria-label={label}
          aria-describedby={id}
          title={`${display(value)} · ${hint}`}
          onPointerDown={pointerDown}
          onPointerMove={pointerMove}
          onPointerUp={pointerUp}
          onPointerCancel={pointerCancel}
          onLostPointerCapture={pointerCancel}
          onBlur={clearGesture}
          onClick={(event) => {
            if (event.detail === 0) openEditor();
          }}
          onKeyDown={(event) => {
            if (event.key === "Escape" && gesture.current) {
              event.stopPropagation();
              clearGesture();
            } else if (directions[event.key] && !gesture.current) {
              event.preventDefault();
              const candidate = adjustedValue(
                value,
                directions[event.key],
                step,
                wholeNumber,
                bounds,
              );
              commit(candidate, currentRevision());
            }
          }}
        >
          <span>{display(preview?.value ?? value)}</span>
        </button>
      )}
      {preview && (
        <span
          data-numeric-scale=""
          aria-hidden="true"
          className={
            bounds ? "numeric-scale bounded" : "numeric-scale relative"
          }
          style={
            bounds
              ? {
                  "--fraction": `${(100 * (preview.value - bounds[0])) / (bounds[1] - bounds[0])}%`,
                }
              : { "--ticks": `${preview.ticks}px` }
          }
        />
      )}
      {error ? (
        <span id={id} role="alert" className="numeric-error">
          {error}
        </span>
      ) : (
        <span id={id} hidden>
          {display(preview?.value ?? value)}. {hint}
        </span>
      )}
    </div>
  );
}
