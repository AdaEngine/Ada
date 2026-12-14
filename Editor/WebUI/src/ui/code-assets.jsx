import { LocalizedError, t } from "../localization.js";
import React, { useEffect } from "react";
import { studio } from "./state.js";
import { useState } from "react";
import { Icon, Button, act } from "./controls.jsx";
import { decode } from "../platform.js";
import { ProjectBrowser, ProjectToolbar } from "./project-browser.jsx";
import { file } from "../documents.js";
import { SourceEditor } from "./source-editor.jsx";

function TextRecovery({ path, shared, locked }) {
  const [resolution, setResolution] = useState(shared.conflict.proposed);
  const resolve = (text) => {
    if (!studio.collab.resolveText(path, shared.revision, text))
      studio.fail(
        new LocalizedError("The shared text changed. Review it again."),
      );
  };
  return (
    <section
      className="shared-text-review"
      aria-label={t("Review shared edit")}
    >
      <p role="status">{t("Your pending edit needs review.")}</p>
      <div className="shared-text-compare">
        <label>
          {t("Shared text")}
          <textarea value={shared.text} readOnly rows={4} />
        </label>
        <label>
          {t("Your edit")}
          <textarea
            value={resolution}
            onChange={(event) => {
              const value = event.target.value;
              setResolution(value);
              studio.collab.rememberTextResolution(path, value);
            }}
            rows={4}
          />
        </label>
      </div>
      <div className="shared-text-actions">
        <Button onClick={() => resolve(null)} disabled={locked}>
          {t("Keep shared text")}
        </Button>
        <Button onClick={() => resolve(resolution)} disabled={locked}>
          {t("Apply resolution")}
        </Button>
      </div>
    </section>
  );
}

function Code({ hidden = false }) {
  const s = studio;
  const path = s.activeFile;
  const sessionText = s.collab?.sharesText(path);
  const shared = s.collab?.sharedText(path);
  const needsSharedText = sessionText && !shared;
  const lock = s.collab?.textLock(path);
  const text = shared?.text ?? decode(file(s.snapshot, path)?.data || "");
  const lines = text.split("\n").length;
  useEffect(() => {
    if (!hidden && needsSharedText) s.collab.openSharedText(path);
  }, [hidden, path, needsSharedText]);
  return (
    <section className="code-panel panel" hidden={hidden}>
      <div className="file-tabs">
        {s.codeFiles.map((f) => (
          <button
            className={s.activeFile === f.path ? "active" : ""}
            key={f.path}
            onClick={() => {
              s.activeFile = f.path;
              s.emit();
            }}
          >
            <Icon name="code" size={14} />
            {f.path.split("/").at(-1)}
          </button>
        ))}
        <span />
        <Button
          icon="play"
          label={t("Validate in AdaPlayer")}
          onClick={act(() => s.play(true))}
          disabled={s.document.readOnly}
        />
      </div>
      {lock && (
        <p className="shared-text-notice" role="status">
          {lock.name
            ? t(
                "{0}’s agent is editing this file. You can edit other files.",
                lock.name,
              )
            : t("An agent is editing this file. You can edit other files.")}
        </p>
      )}
      {sessionText && !shared?.ready && !lock && (
        <p className="shared-text-notice" role="status">
          {shared?.unavailable
            ? t("This shared file cannot be edited.")
            : t("Syncing shared file…")}
        </p>
      )}
      {shared?.conflict && shared.conflict.reason !== "leased" && (
        <TextRecovery
          key={path}
          path={path}
          shared={shared}
          locked={Boolean(lock)}
        />
      )}
      <div className="code-body">
        <SourceEditor
          text={text}
          path={path}
          identity={shared?.identity}
          editingProjection={shared?.editingProjection}
          readOnly={
            (s.document.readOnly && !sessionText) ||
            Boolean(sessionText && (!shared?.ready || lock || shared.conflict))
          }
        />
      </div>
      <div className="code-status">
        <span>
          {s.activeFile.endsWith(".ada") ? "AdaScript" : t("Project text")}
        </span>
        <span>{s.activeFile}</span>
        <span>{t("UTF-8 · {0} lines", lines)}</span>
      </div>
    </section>
  );
}
/** The Assets section: the dock's project browser at full size. */
function Assets() {
  const s = studio;
  const [search, setSearch] = useState("");
  return (
    <section className="panel assets-panel">
      <div className="panel-heading">
        <h2>
          <Icon name="folder" size={15} />
          {t("Project assets")}
        </h2>
        <ProjectToolbar search={search} onSearch={setSearch} />
        <Button
          icon="close"
          label={t("Close assets")}
          onClick={() => s.navigate("editor")}
        />
      </div>
      <ProjectBrowser search={search} />
    </section>
  );
}

export { Code, Assets };
