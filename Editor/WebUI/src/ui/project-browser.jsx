import React, { useRef, useState } from "react";
import { t } from "../localization.js";
import { startupScenePath, file } from "../documents.js";
import { folderContents, folderTree } from "../project-files.js";
import { studio } from "./state.js";
import { Button, Icon } from "./controls.jsx";
import { Thumbnail, fileSize } from "./file-preview.jsx";

export function ProjectToolbar({ search, onSearch }) {
  const s = studio,
    input = useRef();
  const upload = (entry) =>
    s.action(async () => {
      const path = await s.uploadAsset(entry);
      onSearch("");
      s.setDock({ folder: path.slice(0, path.lastIndexOf("/")) });
    });
  return (
    <div className="project-toolbar">
      <label className="project-search">
        <Icon name="search" size={15} />
        <input
          type="search"
          aria-label={t("Search files")}
          placeholder={t("Search files")}
          value={search}
          onChange={(event) => onSearch(event.target.value)}
        />
      </label>
      <Button
        icon="apps"
        label={t("Grid view")}
        active={s.dock.layout === "grid"}
        onClick={() => s.setDock({ layout: "grid" })}
      />
      <Button
        icon="list"
        label={t("List view")}
        active={s.dock.layout === "list"}
        onClick={() => s.setDock({ layout: "list" })}
      />
      {!s.document.readOnly && (
        <>
          <Button icon="upload" onClick={() => input.current.click()}>
            {t("Upload")}
          </Button>
          <input
            ref={input}
            hidden
            type="file"
            accept=".png,.jpg,.jpeg,.wav,.ogg,.glb,.vox"
            onChange={(event) => {
              if (event.target.files[0]) upload(event.target.files[0]);
              event.target.value = "";
            }}
          />
        </>
      )}
    </div>
  );
}

/** Folder tree and contents of the whole project snapshot. */
export function ProjectBrowser({ search = "", hidden = false }) {
  const s = studio,
    [selected, setSelected] = useState(null),
    files = s.snapshot.files,
    folders = folderTree(files);
  // A folder can disappear with Undo; show the project root instead.
  const folder = folders.some((f) => f.path === s.dock.folder)
    ? s.dock.folder
    : "";
  const contents = folderContents(files, folder, search);
  const startup = startupScenePath(s.snapshot);
  const current = selected && file(s.snapshot, selected);
  const open = (path) => s.action(() => s.openFile(path));
  const chooseFolder = (path) => {
    setSelected(null);
    s.setDock({ folder: path });
  };
  return (
    <div
      className="project-browser"
      role="tabpanel"
      id="dock-panel-project"
      aria-labelledby="dock-tab-project"
      hidden={hidden}
    >
      <nav className="project-folders" aria-label={t("Project folders")}>
        <button
          className={folder === "" ? "selected" : ""}
          aria-current={folder === "" || undefined}
          onClick={() => chooseFolder("")}
        >
          <Icon name="folder" size={14} />
          <span>{s.snapshot.title}</span>
        </button>
        {folders.map((entry) => (
          <button
            key={entry.path}
            title={entry.path}
            className={folder === entry.path ? "selected" : ""}
            aria-current={folder === entry.path || undefined}
            style={{ paddingLeft: `${1.4 + entry.depth * 0.9}rem` }}
            onClick={() => chooseFolder(entry.path)}
          >
            <Icon name="folder" size={14} />
            <span>{entry.name}</span>
          </button>
        ))}
      </nav>
      <div className="project-contents">
        <p className="project-path">
          {search.trim()
            ? t("Search results: {0}", contents.files.length)
            : folder || s.snapshot.title}
        </p>
        <div className={`project-files layout-${s.dock.layout}`}>
          {contents.folders.map((entry) => (
            <button
              key={entry.path}
              className="project-tile folder"
              title={entry.path}
              onClick={() => chooseFolder(entry.path)}
            >
              <span className="thumbnail">
                <Icon name="folder" size={30} />
              </span>
              <b>{entry.name}</b>
              <small>{t("Files: {0}", entry.count)}</small>
            </button>
          ))}
          {contents.files.map((entry) => (
            <button
              key={entry.path}
              className={`project-tile ${selected === entry.path ? "selected" : ""}`}
              title={entry.path}
              aria-pressed={selected === entry.path}
              data-file={entry.path}
              draggable={!s.document.readOnly && s.canPlace(entry.path)}
              onDragStart={(event) => {
                event.dataTransfer.setData(
                  "application/x-ada-file",
                  entry.path,
                );
                event.dataTransfer.effectAllowed = "copy";
                // Changing the page during dragstart would cancel the drag.
                setTimeout(() => {
                  s.draggingFile = entry.path;
                  s.emit();
                });
              }}
              onDragEnd={() => {
                s.draggingFile = null;
                s.emit();
              }}
              onClick={() => setSelected(entry.path)}
              onDoubleClick={() => open(entry.path)}
              onKeyDown={(event) => {
                if (event.key !== "Enter") return;
                event.preventDefault();
                setSelected(entry.path);
                open(entry.path);
              }}
            >
              <Thumbnail path={entry.path} data={entry.data} />
              <b>{entry.name}</b>
              <small>
                {entry.path === startup
                  ? t("startup scene")
                  : fileSize(entry.data)}
              </small>
            </button>
          ))}
          {!contents.folders.length && !contents.files.length && (
            <p className="project-empty">{t("No files found")}</p>
          )}
        </div>
        {current && (
          <div className="project-selection">
            <span title={selected}>{selected}</span>
            <Button icon="focus" onClick={() => open(selected)}>
              {t("Open")}
            </Button>
            {!s.document.readOnly && s.canPlace(selected) && (
              <Button
                icon="plus"
                onClick={() => s.action(() => s.placeAsset(selected))}
              >
                {t("Add to scene")}
              </Button>
            )}
            {!s.document.readOnly && (
              <Button icon="spark" onClick={() => s.useInChat(selected)}>
                {t("Use in chat")}
              </Button>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
