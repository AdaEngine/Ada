import React, { useEffect, useId, useRef, useState } from "react";
import { t } from "../localization.js";
import { Button, Icon, Mark } from "./controls.jsx";

export function ProjectSections({ studio, compact = false, onChoose }) {
  const guest = studio.document?.readOnly === true;
  const sharedCode = studio.collab?.canEditSharedText === true;
  const view = compact && studio.view === "preview" ? "editor" : studio.view;
  const destinations = [
    ["overview", "home", t("Project overview")],
    ["editor", "cube", t("Scene")],
    ["assets", "image", t("Assets")],
    ["code", "code", t("Code")],
    ["assistant", "spark", t("Assistant")],
  ];
  return (
    <>
      {compact && (
        <Button
          type="button"
          onClick={() => {
            onChoose();
            studio.action(() => studio.browseLibrary("games"));
          }}
        >
          <Mark size={16} />
          {t("Ada Playground home")}
        </Button>
      )}
      <nav className="rail-group" aria-label={t("Project sections")}>
        {destinations
          .filter(([id]) => !studio.repository.current || id !== "assistant")
          .map(([id, icon, label]) => {
            const active =
              !!studio.document && !studio.projectBrowser && view === id;
            return (
              <Button
                key={id}
                type="button"
                icon={icon}
                label={label}
                disabled={
                  !studio.document ||
                  (guest &&
                    id !== "editor" &&
                    !(sharedCode && ["code", "assistant"].includes(id)))
                }
                active={active}
                aria-current={compact && active ? "page" : undefined}
                aria-pressed={!compact && active ? true : undefined}
                onClick={() => {
                  onChoose?.();
                  studio.action(() =>
                    id === "editor" ? studio.stop() : studio.navigate(id),
                  );
                }}
              >
                {compact && label}
              </Button>
            );
          })}
      </nav>
      <div className="rail-bottom">
        {studio.document && (
          <Button
            type="button"
            icon="code"
            label={t("Project settings")}
            onClick={(event) => {
              studio.projectSettingsTrigger = event.currentTarget;
              onChoose?.();
              studio.projectSettings = true;
              studio.emit();
            }}
          >
            {compact && t("Project settings")}
          </Button>
        )}
        <Button
          type="button"
          icon="settings"
          label={t("Agent settings")}
          onClick={() => {
            onChoose?.();
            studio.settings = true;
            studio.emit();
          }}
        >
          {compact && t("Agent settings")}
        </Button>
        {!compact && (
          <div className="avatar" title={studio.account?.name || "Ada Cloud"}>
            {studio.account?.name?.slice(0, 1) || "A"}
          </div>
        )}
      </div>
    </>
  );
}

export function MobileProjectNavigation({ studio }) {
  const [expanded, setExpanded] = useState(false);
  const trigger = useRef(null);
  const id = useId();
  const label = t("Project menu");

  useEffect(() => {
    const compact = window.matchMedia("(max-width: 46.875em)");
    function reset(event) {
      if (!event.matches) setExpanded(false);
    }
    compact.addEventListener("change", reset);
    return () => compact.removeEventListener("change", reset);
  }, []);

  function dismiss() {
    trigger.current?.focus();
    setExpanded(false);
  }

  return (
    <div
      className="mobile-project-navigation"
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget))
          setExpanded(false);
      }}
      onKeyDown={(event) => {
        if (!expanded || event.key !== "Escape") return;
        event.preventDefault();
        event.stopPropagation();
        dismiss();
      }}
    >
      <button
        ref={trigger}
        type="button"
        className="icon-button mobile-project-menu-trigger"
        title={label}
        aria-label={label}
        aria-expanded={expanded}
        aria-controls={expanded ? id : undefined}
        onClick={(event) => {
          event.currentTarget.focus();
          setExpanded(!expanded);
        }}
      >
        <Icon name="menu" />
      </button>
      {expanded && (
        <>
          <div
            className="mobile-project-menu-backdrop"
            aria-hidden="true"
            onPointerDown={(event) => event.preventDefault()}
            onClick={dismiss}
          />
          <div id={id} className="panel mobile-project-menu">
            <ProjectSections studio={studio} compact onChoose={dismiss} />
          </div>
        </>
      )}
    </div>
  );
}
