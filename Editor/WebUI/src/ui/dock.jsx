import React, { useState } from "react";
import { t } from "../localization.js";
import { clampDockHeight } from "../project-files.js";
import { studio } from "./state.js";
import { Button, Icon } from "./controls.jsx";
import { ProjectBrowser, ProjectToolbar } from "./project-browser.jsx";
import { RuntimeConsole } from "./runtime-console.jsx";

const tabs = [
  ["project", "folder", () => t("Project")],
  ["console", "terminal", () => t("Console")],
];

/** The bottom dock: project files and the runtime console. */
export function Dock({ active }) {
  const s = studio,
    [search, setSearch] = useState("");
  const { tab, height } = s.dock;
  const resize = (value) =>
    s.setDock({ height: clampDockHeight(value, innerHeight) });
  const drag = (event) => {
    event.preventDefault();
    const handle = event.currentTarget;
    const start = event.clientY;
    const initial = handle.parentElement.offsetHeight;
    handle.setPointerCapture(event.pointerId);
    const move = (next) => resize(initial + start - next.clientY);
    handle.addEventListener("pointermove", move);
    handle.addEventListener(
      "lostpointercapture",
      () => handle.removeEventListener("pointermove", move),
      { once: true },
    );
  };
  return (
    <section className="project-dock panel" aria-label={t("Project dock")}>
      <div
        className="dock-resize"
        role="separator"
        aria-orientation="horizontal"
        aria-label={t("Dock height")}
        aria-valuenow={height}
        tabIndex={0}
        onPointerDown={drag}
        onKeyDown={(event) => {
          const step = { ArrowUp: 24, ArrowDown: -24 }[event.key];
          if (!step) return;
          event.preventDefault();
          resize(height + step);
        }}
      />
      <div className="dock-header">
        <div
          role="tablist"
          aria-label={t("Project dock")}
          onKeyDown={(event) => {
            const step = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
            if (!step) return;
            event.preventDefault();
            const next =
              tabs[
                (tabs.findIndex(([id]) => id === tab) + step + tabs.length) %
                  tabs.length
              ][0];
            s.setDock({ tab: next });
            document.getElementById(`dock-tab-${next}`)?.focus();
          }}
        >
          {tabs.map(([id, icon, label]) => (
            <button
              key={id}
              role="tab"
              id={`dock-tab-${id}`}
              aria-selected={tab === id}
              aria-controls={`dock-panel-${id}`}
              tabIndex={tab === id ? 0 : -1}
              onClick={() => s.setDock({ tab: id })}
            >
              <Icon name={icon} size={15} />
              {label()}
            </button>
          ))}
        </div>
        {tab === "project" && (
          <ProjectToolbar search={search} onSearch={setSearch} />
        )}
        <Button
          icon="close"
          className="dock-close"
          label={t("Hide dock")}
          onClick={() => s.setDock({ open: false })}
        />
      </div>
      <ProjectBrowser search={search} hidden={tab !== "project"} />
      <RuntimeConsole embedded hidden={tab !== "console"} active={active} />
    </section>
  );
}
