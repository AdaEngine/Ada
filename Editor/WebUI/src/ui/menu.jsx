import React, { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Button, Icon } from "./controls.jsx";
import { menuPlacement } from "./menu-placement.js";

const items = (popup) => [
  ...popup.querySelectorAll('[role="menuitem"]:not(:disabled)'),
];

/**
 * A themed dropdown: a button that opens a menu (or a small dialog), with
 * arrow-key navigation, outside dismissal and focus return.
 */
export function Menu({
  label,
  trigger,
  icon,
  popup = "menu",
  align = "start",
  width = 16,
  className = "",
  disabled = false,
  children,
}) {
  const [open, setOpen] = useState(false),
    [place, setPlace] = useState(null),
    button = useRef(),
    surface = useRef();
  const close = (restore = true) => {
    setOpen(false);
    setPlace(null);
    if (restore) button.current?.querySelector("button")?.focus();
  };
  useLayoutEffect(() => {
    if (!open) return;
    setPlace(
      menuPlacement(
        button.current.getBoundingClientRect(),
        surface.current.offsetWidth,
        align,
        { width: innerWidth, height: innerHeight },
      ),
    );
  }, [open]);
  useEffect(() => {
    if (!open || !place) return;
    const popupElement = surface.current;
    if (!popupElement.contains(document.activeElement))
      (
        popupElement.querySelector("[autofocus], input") ??
        items(popupElement)[0] ??
        popupElement
      ).focus();
  }, [open, !!place]);
  // A second step replaces the focused item; keep the keyboard inside.
  useEffect(() => {
    if (!open || !place) return;
    const popupElement = surface.current;
    const observer = new MutationObserver(() => {
      if (popupElement.contains(document.activeElement)) return;
      if (document.activeElement && document.activeElement !== document.body)
        return;
      (
        popupElement.querySelector("[autofocus], input") ??
        items(popupElement)[0] ??
        popupElement
      ).focus();
    });
    observer.observe(popupElement, { childList: true, subtree: true });
    return () => observer.disconnect();
  }, [open, !!place]);
  useEffect(() => {
    if (!open) return;
    const outside = (event) => {
      if (
        !surface.current?.contains(event.target) &&
        !button.current?.contains(event.target)
      )
        close(false);
    };
    document.addEventListener("pointerdown", outside, true);
    return () => document.removeEventListener("pointerdown", outside, true);
  }, [open]);
  const keyDown = (event) => {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      close();
      return;
    }
    const inField =
      document.activeElement !== surface.current &&
      !document.activeElement?.matches('[role="menuitem"]');
    if (event.key === "Tab" && popup === "menu" && !inField) return close();
    if (event.key === "Tab") {
      // A dialog, or a form inside a menu, keeps Tab inside until it is closed.
      const fields = [
        ...surface.current.querySelectorAll(
          'a[href], button, input, select, textarea, [tabindex="0"]',
        ),
      ].filter((element) => !element.disabled);
      if (!fields.length) return event.preventDefault();
      if (
        document.activeElement === surface.current ||
        !surface.current.contains(document.activeElement)
      ) {
        event.preventDefault();
        return (event.shiftKey ? fields.at(-1) : fields[0]).focus();
      }
      const edge = event.shiftKey ? fields[0] : fields.at(-1);
      if (fields.length && document.activeElement === edge) {
        event.preventDefault();
        (event.shiftKey ? fields.at(-1) : fields[0]).focus();
      }
      return;
    }
    const list = items(surface.current);
    const index = list.indexOf(document.activeElement);
    const next = {
      ArrowDown: index + 1,
      ArrowUp: index < 0 ? -1 : index - 1,
      Home: 0,
      End: -1,
    }[event.key];
    if (next === undefined || !list.length) return;
    // Home and End keep their meaning inside a text field.
    if (event.target.tagName === "INPUT" && ["Home", "End"].includes(event.key))
      return;
    event.preventDefault();
    list.at(next % list.length).focus();
  };
  return (
    <span className={`menu-anchor ${className}`} ref={button}>
      <Button
        type="button"
        icon={icon}
        label={label}
        active={open}
        disabled={disabled}
        aria-haspopup={popup}
        aria-expanded={open}
        onClick={() => (open ? close() : setOpen(true))}
      >
        {trigger}
      </Button>
      {open &&
        createPortal(
          <div
            ref={surface}
            className="menu-popup"
            role={popup}
            aria-label={label}
            tabIndex={-1}
            data-annotation-ui
            style={{
              width: `${width}rem`,
              ...(place ?? { left: 0, top: 0, visibility: "hidden" }),
            }}
            onKeyDown={keyDown}
          >
            {children(close)}
          </div>,
          document.body,
        )}
    </span>
  );
}

export function MenuItem({ icon, hint, children, onSelect, ...props }) {
  return (
    <button
      type="button"
      role="menuitem"
      className="menu-item"
      onClick={onSelect}
      {...props}
    >
      {icon && <Icon name={icon} size={15} />}
      <span>{children}</span>
      {hint && <small>{hint}</small>}
    </button>
  );
}
