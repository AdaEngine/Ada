import React, { useLayoutEffect, useRef, useState } from "react";
import { t } from "../localization.js";

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

export function ScenePanelGrip({
  panelId,
  workspaceID,
  heightPreference,
  hasInspector,
}) {
  const grip = useRef(null);
  const drag = useRef(null);
  const [range, setRange] = useState({ min: 0, max: 0, value: 0 });

  useLayoutEffect(() => {
    const panel = grip.current.parentElement;
    const sidebar = panel.parentElement;
    const list = panel.querySelector(".entity-list");

    function measure() {
      const available = sidebar.clientHeight;
      const rem = parseFloat(
        window.getComputedStyle(document.documentElement).fontSize,
      );
      const gap = parseFloat(window.getComputedStyle(sidebar).rowGap) || 0;
      const inspectorRoom = hasInspector
        ? Math.min(12 * rem, 0.42 * available) + gap
        : 0;
      const max = Math.max(0, Math.floor(available - inspectorRoom));
      const chrome = panel.offsetHeight - list.offsetHeight;
      const min = Math.min(max, chrome + Math.round(2.75 * rem));
      const preferred = heightPreference.current;
      panel.style.setProperty("--objects-height-limit", `${max}px`);
      panel.style.setProperty("--objects-min-height", `${min}px`);
      if (preferred?.workspaceID === workspaceID) {
        panel.style.setProperty(
          "--objects-height",
          `${clamp(preferred.height, min, max)}px`,
        );
      } else {
        panel.style.removeProperty("--objects-height");
      }
      const value = clamp(panel.offsetHeight, min, max);
      setRange((previous) =>
        previous.min === min && previous.max === max && previous.value === value
          ? previous
          : { min, max, value },
      );
    }

    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(sidebar);
    observer.observe(panel);
    return () => observer.disconnect();
  }, [workspaceID, heightPreference, hasInspector]);

  function resize(height) {
    const next = clamp(height, range.min, range.max);
    const panel = grip.current.parentElement;
    if (next === panel.offsetHeight) return;
    heightPreference.current = { workspaceID, height: next };
    panel.style.setProperty("--objects-height", `${next}px`);
    setRange({ ...range, value: next });
  }

  function startDrag(event) {
    if (event.button !== 0 || drag.current) return;
    const element = event.currentTarget;
    drag.current = {
      id: event.pointerId,
      startY: event.clientY,
      startHeight: element.parentElement.offsetHeight,
    };
    element.focus({ preventScroll: true });
    element.setPointerCapture(event.pointerId);
    element.dataset.resizing = "true";
    event.preventDefault();
  }

  function moveDrag(event) {
    const gesture = drag.current;
    if (gesture?.id !== event.pointerId) return;
    resize(gesture.startHeight + event.clientY - gesture.startY);
  }

  function endDrag(event) {
    if (drag.current?.id !== event.pointerId) return;
    drag.current = null;
    delete event.currentTarget.dataset.resizing;
  }

  function resizeWithKey(event) {
    const height = event.currentTarget.parentElement.offsetHeight;
    const step = 24;
    const sizes = {
      ArrowUp: height - step,
      ArrowDown: height + step,
      Home: range.min,
      End: range.max,
    };
    if (!Object.hasOwn(sizes, event.key)) return;
    event.preventDefault();
    resize(sizes[event.key]);
  }

  const label = t("Resize scene objects");
  return (
    <div
      className="scene-panel-grip"
      ref={grip}
      role="separator"
      tabIndex={0}
      aria-label={label}
      title={label}
      aria-controls={panelId}
      aria-orientation="horizontal"
      aria-valuemin={range.min}
      aria-valuemax={range.max}
      aria-valuenow={range.value}
      onPointerDown={startDrag}
      onPointerMove={moveDrag}
      onPointerUp={endDrag}
      onPointerCancel={endDrag}
      onLostPointerCapture={endDrag}
      onKeyDown={resizeWithKey}
    />
  );
}
