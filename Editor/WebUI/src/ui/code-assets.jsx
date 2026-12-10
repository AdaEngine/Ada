import { t } from "../localization.js";
import React from "react";
import { studio } from "./state.js";
import { useState } from "react";
import { Icon, Button, act } from "./controls.jsx";
import { decode } from "../platform.js";
import { ProjectBrowser, ProjectToolbar } from "./project-browser.jsx";
import { file } from "../documents.js";
import { SourceEditor } from "./source-editor.jsx";

function Code({ hidden = false }) {
  const s = studio,
    text = decode(file(s.snapshot, s.activeFile)?.data || ""),
    lines = text.split("\n").length;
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
        />
      </div>
      <div className="code-body">
        <SourceEditor text={text} path={s.activeFile} />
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
