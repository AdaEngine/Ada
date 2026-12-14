import React, { useState } from "react";
import { t } from "../localization.js";
import { scenePath } from "../documents.js";
import { listScenes } from "../scenes.js";
import { studio } from "./state.js";
import { Icon } from "./controls.jsx";
import { Menu, MenuItem } from "./menu.jsx";

function NewScene({ onCreate }) {
  const [name, setName] = useState(null),
    [error, setError] = useState("");
  if (name === null)
    return (
      <MenuItem icon="plus" onSelect={() => setName("")}>
        {t("New scene")}
      </MenuItem>
    );
  return (
    <form
      className="menu-form"
      onSubmit={(event) => {
        event.preventDefault();
        try {
          onCreate(name);
        } catch (failure) {
          setError(failure.message);
        }
      }}
    >
      <label>
        {t("Scene name")}
        <input
          autoFocus
          value={name}
          maxLength={64}
          aria-invalid={!!error}
          onChange={(event) => {
            setName(event.target.value);
            setError("");
          }}
        />
      </label>
      {error && (
        <p className="field-error" role="alert">
          {error}
        </p>
      )}
      <button className="button primary" disabled={!name.trim()}>
        {t("Create scene")}
      </button>
    </form>
  );
}

export function SceneSelect() {
  const s = studio;
  const guest = s.document.readOnly === true;
  const current = scenePath(s.snapshot);
  const name = current.split("/").at(-1);
  return (
    <Menu
      label={
        s.running
          ? t("Scenes are locked while the assistant is working")
          : t("Open scene: {0}", current)
      }
      className="scene-select"
      disabled={(guest && !s.collab?.canEditSharedScenes) || s.running}
      width={17}
      trigger={
        <>
          <span className="scene-select-name">{name}</span>
          <Icon name="down" size={13} />
        </>
      }
      icon="image"
    >
      {(close) => (
        <>
          <p className="menu-title" role="presentation">
            {t("Scenes")}
          </p>
          <div className="menu-scroll" role="group">
            {listScenes(s.snapshot).map((entry) => (
              <MenuItem
                key={entry.path}
                icon={entry.open ? "check" : "image"}
                hint={entry.startup ? t("startup") : ""}
                title={entry.path}
                aria-current={entry.open || undefined}
                onSelect={() => {
                  close();
                  s.action(() => s.openScene(entry.path));
                }}
              >
                {entry.name}
              </MenuItem>
            ))}
          </div>
          {!guest && (
            <>
              <hr />
              <NewScene
                onCreate={(value) => {
                  s.createScene(value);
                  close();
                }}
              />
              <MenuItem
                icon="play"
                disabled={listScenes(s.snapshot).some(
                  (e) => e.open && e.startup,
                )}
                onSelect={() => {
                  close();
                  s.action(() => s.setStartupScene());
                }}
              >
                {t("Set as startup scene")}
              </MenuItem>
            </>
          )}
        </>
      )}
    </Menu>
  );
}
