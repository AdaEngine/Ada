import React, { useEffect, useSyncExternalStore } from "react";
import { createRoot } from "react-dom/client";
import { studio } from "./ui/state.js";
import { Icon, Mark, Button, act } from "./ui/controls.jsx";
import { Games, LibraryRail } from "./ui/playground.jsx";
import { Home } from "./ui/home.jsx";
import { Workspace } from "./ui/workspace.jsx";
import {
  MobileProjectNavigation,
  ProjectSections,
} from "./ui/project-navigation.jsx";
import {
  Settings,
  ProjectSettings,
  History,
  LeaveProject,
} from "./ui/dialogs.jsx";
import { AnnotationLayer } from "./ui/annotations.jsx";
import { t, languagePreference, resolveLanguage } from "./localization.js";
import { installNavigation } from "./navigation.js";
import { CloudPanel } from "./ui/cloud-panel.jsx";
import { JoinButton, SessionButton, SessionLayer } from "./ui/session.jsx";
import { SceneSelect } from "./ui/scene-select.jsx";
import { CreditsChip } from "./ui/credits-chip.jsx";
import { OpenRepository, RepositoryControls } from "./ui/repository.jsx";
import { finishGitHubAuthorization } from "./repository-auth.js";
import "./style.css";
import "./numeric-field.css";
import "./prototype-textures.css";
import "./playground.css";
import "./repository.css";
import "./scene-layout.css";
import "./project-navigation.css";
import "./workspace-tools.css";
function App() {
  useSyncExternalStore(studio.subscribe, studio.getVersion);
  const s = studio;
  const library = !s.document || s.projectBrowser;
  // A session guest sees the host's scene and changes nothing.
  const guest = s.document?.readOnly === true;
  const repository = !library && s.repository.current;
  useEffect(() => {
    document.title = library
      ? "Ada Playground"
      : `${s.snapshot.title} — Ada Studio`;
    document.documentElement.lang = resolveLanguage(
      languagePreference(),
      navigator.languages,
    );
  });
  useEffect(() => {
    const refreshLanguage = (event) => {
      if (
        event.type !== "storage" ||
        event.key === "AdaEditor.language" ||
        event.key === null
      )
        studio.emit();
    };
    window.addEventListener("languagechange", refreshLanguage);
    window.addEventListener("storage", refreshLanguage);
    return () => {
      window.removeEventListener("languagechange", refreshLanguage);
      window.removeEventListener("storage", refreshLanguage);
    };
  }, []);
  useEffect(() => {
    const navigation = installNavigation(studio);
    void navigation.start();
    return () => navigation.stop();
  }, []);
  return (
    <div
      className={`app playground-app ${library ? "library-mode" : "project-mode"} ${repository ? "repository-project" : ""} ${s.annotationMode ? "annotating" : ""}`}
    >
      <aside className="rail">
        <button
          className="brand"
          aria-label={t("Ada Playground home")}
          onClick={act(() => s.browseLibrary("games"))}
        >
          <Mark />
        </button>
        {library ? <LibraryRail /> : <ProjectSections studio={s} />}
      </aside>
      <div className="main">
        <header className="topbar">
          {!library && <MobileProjectNavigation studio={s} />}
          {library ? (
            <div className="library-wordmark">
              <strong>Ada Playground</strong>
              <span>{t("Create. Share. Play.")}</span>
            </div>
          ) : (
            <>
              <div className="breadcrumbs">
                <button
                  className="projects-link"
                  disabled={s.leaving}
                  onClick={act(() => s.browseProjects())}
                >
                  <Icon name="folder" size={14} /> {t("My projects")}
                </button>
                <Icon name="chevron" size={12} />
                {repository ? (
                  <span
                    className="repository-title"
                    title={repository.repo.url}
                  >
                    {s.snapshot.title}
                  </span>
                ) : s.document ? (
                  <input
                    aria-label={t("Project title")}
                    key={guest ? s.snapshot.title : s.workspace.id}
                    defaultValue={s.snapshot.title}
                    readOnly={guest}
                    onBlur={(e) => s.action(() => s.rename(e.target.value))}
                    onKeyDown={(e) => {
                      if (e.key === "Enter") e.target.blur();
                    }}
                  />
                ) : (
                  <span>{t("Your workspace")}</span>
                )}
                {guest && (
                  <span className="save-state">
                    {s.collab?.canEditSharedText ||
                    s.collab?.canEditSharedScenes
                      ? t("The host saves shared edits")
                      : t("View only")}
                  </span>
                )}
                {s.document && !library && !repository && !guest && (
                  <span
                    className={`save-state ${s.status}`}
                    title={
                      s.status === "saved"
                        ? t("All changes saved")
                        : s.status === "offline"
                          ? t(
                              "The cloud is unavailable. You can save a local copy before leaving.",
                            )
                          : t("Saving")
                    }
                  >
                    <i />
                    {s.status === "saved"
                      ? t("Saved")
                      : s.status === "signedout"
                        ? t("Sign in to save")
                        : s.status === "offline"
                          ? t("Offline")
                          : t("Saving…")}
                  </span>
                )}
                {s.document && !s.projectBrowser && <SceneSelect />}
              </div>
              {s.document && !s.projectBrowser && (
                <span className="workspace-section-name">
                  {
                    {
                      overview: t("Project overview"),
                      editor: t("Scene"),
                      assets: t("Assets"),
                      code: t("Code"),
                      assistant: t("Assistant"),
                      preview: t("Game"),
                    }[s.view]
                  }
                </span>
              )}
            </>
          )}
          <div className="header-actions">
            {s.document && !library && (
              <>
                {!repository && !guest && <CreditsChip />}
                <SessionButton />
                {!s.projectBrowser && !guest && (
                  <Button
                    icon="annotate"
                    label={t("Annotate")}
                    className={repository ? "repository-annotate" : ""}
                    active={s.annotationMode}
                    title={t("Annotate")}
                    data-annotation-ui
                    onClick={() => s.toggleAnnotations()}
                  >
                    <span>{t("Annotate")}</span>
                  </Button>
                )}
                <Button
                  className="primary"
                  icon={s.playing ? "stop" : "play"}
                  onClick={act(() => (s.playing ? s.stop() : s.play()))}
                >
                  {s.playing ? t("Stop") : t("Run")}
                </Button>
                {!repository && !guest && (
                  <Button
                    icon="history"
                    label={t("Version history")}
                    onClick={act(() => s.showHistory())}
                  />
                )}
                {!guest && (
                  <Button
                    icon="download"
                    label={t("Download project")}
                    onClick={act(() => s.export())}
                  />
                )}
              </>
            )}
            {library && <JoinButton />}
            <Button
              icon="settings"
              className={repository ? "repository-settings" : ""}
              label={t("Settings")}
              onClick={() => {
                s.settings = true;
                s.emit();
              }}
            />
            {repository && <RepositoryControls studio={s} />}
          </div>
        </header>
        {s.document && <Workspace hidden={s.projectBrowser} />}
        {library && (
          <div className="library-content">
            {s.libraryView === "games" ? (
              <Games selectedId={s.route?.id} />
            ) : ["account", "publications", "legal"].includes(s.libraryView) ? (
              <CloudPanel route={s.route || { href: location.pathname }} />
            ) : (
              <Home section={s.libraryView} />
            )}
          </div>
        )}
      </div>
      {s.repository.openForm && (
        <OpenRepository
          controller={s.repository}
          request={s.repository.openForm}
        />
      )}
      {s.document && s.projectSettings && <ProjectSettings />}
      {s.settings && <Settings />}
      {s.history && <History />}
      {s.leavePrompt && <LeaveProject />}
      <AnnotationLayer />
      <SessionLayer />
      {s.error && (
        <div className="toast" role="alert">
          <span>{s.error}</span>
          <Button
            icon="close"
            label={t("Dismiss message")}
            onClick={() => {
              s.error = "";
              s.emit();
            }}
          />
        </div>
      )}
    </div>
  );
}
if (!finishGitHubAuthorization())
  createRoot(document.getElementById("root")).render(<App />);
