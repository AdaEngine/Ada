import React, { useEffect, useState } from "react";
import { t } from "../localization.js";
import { assetChoices, canPlace, objectPresets } from "../authoring-menu.js";
import { displayName } from "../project-files.js";
import { studio } from "./state.js";
import { Icon } from "./controls.jsx";
import { Menu, MenuItem } from "./menu.jsx";
import { fileIcon } from "./file-preview.jsx";

/** A second menu step: pick the project file an action needs. */
function AssetList({ paths, onPick, onBack }) {
  return (
    <>
      <MenuItem icon="arrow" onSelect={onBack}>
        {t("Back")}
      </MenuItem>
      <p className="menu-title" role="presentation">
        {t("Project assets")}
      </p>
      <div className="menu-scroll" role="group">
        {paths.map((path) => (
          <MenuItem
            key={path}
            icon={fileIcon(path)}
            title={path}
            onSelect={() => onPick(path)}
          >
            {displayName(path)}
          </MenuItem>
        ))}
      </div>
      {!paths.length && (
        <p className="menu-empty">
          {t("No suitable files. Upload one first.")}
        </p>
      )}
    </>
  );
}

function ObjectItems({ close }) {
  const s = studio,
    [asset, setAsset] = useState(null);
  const run = (action) => {
    close();
    s.action(action);
  };
  if (asset)
    return (
      <AssetList
        paths={
          asset.preset
            ? assetChoices(s.snapshot, asset.preset.asset)
            : s.snapshot.files
                .map((f) => f.path)
                .filter((path) => canPlace(path, s.dimension))
                .sort()
        }
        onBack={() => setAsset(null)}
        onPick={(path) =>
          run(() =>
            asset.preset ? s.addEntity(asset.preset, path) : s.placeAsset(path),
          )
        }
      />
    );
  return (
    <>
      <p className="menu-title" role="presentation">
        {t("Add object")}
      </p>
      {objectPresets(s.dimension).map((preset) => (
        <MenuItem
          key={preset.id}
          icon={preset.icon}
          data-preset={preset.id}
          onSelect={() =>
            preset.asset ? setAsset({ preset }) : run(() => s.addEntity(preset))
          }
        >
          {preset.name()}
        </MenuItem>
      ))}
      <hr />
      <MenuItem icon="folder" onSelect={() => setAsset({})}>
        {t("From project asset…")}
      </MenuItem>
    </>
  );
}

export function AddObjectMenu() {
  return (
    <Menu label={t("Add object")} icon="plus" align="end">
      {(close) => <ObjectItems close={close} />}
    </Menu>
  );
}

const shortName = (typeName) => typeName.split(".").at(-1);

function ComponentList({ entityID, close, labelFor }) {
  const s = studio,
    [choices, setChoices] = useState(null),
    [failure, setFailure] = useState(""),
    [search, setSearch] = useState(""),
    [needs, setNeeds] = useState(null);
  useEffect(() => {
    let current = true;
    s.listComponents(entityID).then(
      (value) => current && setChoices(value),
      (error) => current && setFailure(error.message),
    );
    return () => {
      current = false;
    };
  }, [entityID]);
  const add = (choice, asset) => {
    close();
    s.action(() => s.addComponent(entityID, choice.schema, asset));
  };
  if (needs)
    return (
      <AssetList
        paths={assetChoices(s.snapshot, needs.typeName)}
        onBack={() => setNeeds(null)}
        onPick={(path) => add(needs, path)}
      />
    );
  const query = search.trim().toLowerCase();
  const shown = (choices ?? []).filter((choice) =>
    `${labelFor(choice.typeName)} ${choice.typeName}`
      .toLowerCase()
      .includes(query),
  );
  const group = (title, entries) =>
    entries.length > 0 && (
      <>
        <p className="menu-title" role="presentation">
          {title}
        </p>
        {entries.map((choice) => (
          <MenuItem
            key={choice.typeName}
            icon={choice.group === "script" ? "code" : "cube"}
            title={choice.typeName}
            data-component={choice.typeName}
            disabled={choice.present}
            onSelect={() =>
              choice.schema.requiresAsset ? setNeeds(choice) : add(choice)
            }
          >
            {labelFor(choice.typeName)}
          </MenuItem>
        ))}
      </>
    );
  return (
    <>
      <input
        type="search"
        autoFocus
        aria-label={t("Search components")}
        placeholder={t("Search components")}
        value={search}
        onChange={(event) => setSearch(event.target.value)}
      />
      <div className="menu-scroll" role="group">
        {group(
          t("Engine"),
          shown.filter((c) => c.group === "engine" && !c.present),
        )}
        {group(
          t("Project scripts"),
          shown.filter((c) => c.group === "script" && !c.present),
        )}
        {group(
          t("Already added"),
          shown.filter((c) => c.present),
        )}
      </div>
      {failure && (
        <p className="field-error" role="alert">
          {failure}
        </p>
      )}
      {!choices && !failure && <p className="menu-empty">{t("Loading…")}</p>}
      {choices && !shown.length && (
        <p className="menu-empty">{t("No components found")}</p>
      )}
    </>
  );
}

export function AddComponentMenu({ entityID, labelFor }) {
  return (
    <Menu
      label={t("Add component")}
      className="add-component"
      popup="dialog"
      width={20}
      icon="plus"
      trigger={<span>{t("Add component")}</span>}
    >
      {(close) => (
        <ComponentList entityID={entityID} close={close} labelFor={labelFor} />
      )}
    </Menu>
  );
}

export function ComponentActions({ entityID, typeName, name }) {
  const s = studio;
  const fixed = shortName(typeName) === "Transform";
  return (
    <Menu
      label={t("Component actions: {0}", name)}
      className="component-actions"
      icon="more"
      align="end"
      width={13}
    >
      {(close) => (
        <>
          <MenuItem
            icon="reset"
            onSelect={() => {
              close();
              s.action(() => s.resetComponent(entityID, typeName));
            }}
          >
            {t("Reset")}
          </MenuItem>
          <MenuItem
            icon="trash"
            className="menu-item danger"
            disabled={fixed}
            title={fixed ? t("Transform cannot be removed") : undefined}
            onSelect={() => {
              close();
              s.action(() => s.removeComponent(entityID, typeName));
            }}
          >
            {t("Remove")}
          </MenuItem>
        </>
      )}
    </Menu>
  );
}
