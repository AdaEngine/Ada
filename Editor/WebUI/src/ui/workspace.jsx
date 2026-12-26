import React from "react";
import { studio } from "./state.js";
import { useRef, useEffect, useId, useState } from "react";
import { Icon, Mark, Button, act, entityIcon } from "./controls.jsx";
import { Assistant } from "./assistant.jsx";
import { Inspector, SceneConflict } from "./inspector.jsx";
import { Code, Assets } from "./code-assets.jsx";
import { Dock } from "./dock.jsx";
import { AddObjectMenu } from "./authoring-menus.jsx";
import { FilePreview } from "./file-preview.jsx";
import { clampDockHeight } from "../project-files.js";
import { ProjectOverview } from "./project-overview.jsx";
import { ViewportInput } from "./viewport-input.jsx";
import { FollowBanner } from "./session.jsx";
import { ScenePanelGrip } from "./scene-panel-grip.jsx";
import { DrawingSurface, DrawingBar } from "./drawing-overlay.jsx";
import { metadata, scenePath } from "../documents.js";
import { t } from "../localization.js";
import { StartupWorld } from "./startup-world.jsx";
import { GuidedPlaytest, TeamFocus } from "./agent-work.jsx";
import { ViewportViewMenu, ViewportStatistics } from "./viewport-view.jsx";
import "../agent-stage.css";

function DebugFrameRate({ preview }) {
  const [fps, setFPS] = useState(null);
  useEffect(() => {
    preview.onFrameRate = setFPS;
    return () => {
      preview.onFrameRate = null;
    };
  }, [preview]);
  return <span className="stage-frame-rate">{fps ?? "—"} FPS</span>;
}

function Workspace({ hidden = false }) {
  const s = studio,
    host = useRef(),
    objectsHeight = useRef(null),
    surface = useRef(),
    agentBadge = useRef(),
    [placeAgentAnchor, setPlaceAgentAnchor] = useState(false),
    [mobile, setMobile] = useState(false),
    [help, setHelp] = useState(false),
    [assistantCollapsed, setAssistantCollapsed] = useState(false);
  const viewport = ["editor", "preview"].includes(s.view);
  const docked = viewport && s.dock.open && !s.viewportExpanded;
  const dockTab = (tab) => s.dock.open && s.dock.tab === tab;
  const guest = s.document.readOnly === true;
  const openScene = s.collab?.canEditSharedScenes
    ? scenePath(s.snapshot)
    : null;
  const sharedScene = s.collab?.sharedScene(openScene);
  const needsSharedScene = openScene && !sharedScene;
  const sceneLock = s.collab?.sceneLock(openScene);
  const sceneEditable = s.sceneEditable ?? !guest;
  const showConflict =
    !!sharedScene?.conflict && viewport && !s.viewportExpanded;
  const showFrameRate =
    s.preview.debugFrameRate && s.playing && s.runtime === "ready";
  const starterControls = s.view === "preview" && s.isThirdPersonStarter;
  const canSprint =
    starterControls &&
    metadata(s.snapshot).inputActions?.some(
      (action) => action.name === "Sprint",
    );
  useEffect(() => {
    if (needsSharedScene && viewport && !hidden)
      s.collab.openSharedScene(openScene);
  }, [needsSharedScene, openScene, viewport, hidden]);
  useEffect(() => {
    s.preview.host = host.current;
    return () => {
      s.preview.stop();
      s.preview.host = null;
    };
  }, []);
  useEffect(() => {
    if (!viewport || hidden) return;
    const timer = setTimeout(
      () =>
        s.syncViewport().catch((error) => {
          // Diagnostics belong to the viewport; newer revisions supersede queued loads.
          if (error.name !== "AbortError") s.emit();
        }),
      s.document.contentGeneration ? 250 : 0,
    );
    return () => clearTimeout(timer);
  }, [s.document, s.document.contentGeneration, s.view, s.playing, hidden]);
  useEffect(() => {
    if (viewport && !hidden && !s.playing) s.editorCommand();
  }, [sceneEditable, viewport, hidden, s.document]);
  useEffect(() => {
    if (s.composerFocus) setAssistantCollapsed(false);
  }, [s.composerFocus]);
  const showAssistant =
    (!guest || (s.collab?.canEditSharedText && s.view === "assistant")) &&
    !s.repository.current &&
    ((!s.viewportExpanded && s.assistant && s.view === "editor") ||
      s.view === "assistant");
  const showObjects = !s.viewportExpanded && viewport && s.panel === "objects";
  const showInspector =
    (!guest || s.collab?.canEditSharedScenes) &&
    !s.viewportExpanded &&
    s.inspector &&
    s.selected &&
    s.view === "editor";
  const showAgent = !hidden && s.agentSceneWorking && s.runtime !== "error";
  const agentAnchor = showAgent ? s.agentSceneAnchor : null;
  useEffect(() => {
    if (!agentAnchor || !surface.current || !agentBadge.current) {
      setPlaceAgentAnchor(false);
      return;
    }
    const area = surface.current.getBoundingClientRect();
    const halfWidth = agentBadge.current.offsetWidth / 2 + 5;
    const badgeHeight = agentBadge.current.offsetHeight + 20;
    const x = area.left + agentAnchor[0] * area.width;
    const y = area.top + agentAnchor[1] * area.height;
    setPlaceAgentAnchor(
      [
        [x - halfWidth, y - badgeHeight],
        [x + halfWidth, y - badgeHeight],
        [x, y],
      ].every(([left, top]) =>
        surface.current.contains(document.elementFromPoint(left, top)),
      ),
    );
  });
  return (
    <main
      hidden={hidden}
      style={
        docked
          ? {
              "--dock-height": `${clampDockHeight(s.dock.height, innerHeight)}px`,
            }
          : undefined
      }
      className={`workspace section-${s.view} ${docked ? "has-dock" : ""} ${showAssistant ? "has-assistant" : ""} ${assistantCollapsed ? "assistant-collapsed" : ""} ${showObjects || showInspector ? "has-scene-sidebar" : ""} ${s.viewportExpanded && viewport ? "viewport-expanded" : ""}`}
    >
      <div className="scene-center" hidden={!viewport}>
        <div className="scene-viewport">
          <div
            aria-hidden={!viewport}
            style={{ pointerEvents: viewport ? "auto" : "none" }}
            className={`stage ${mobile ? "mobile-preview" : ""}`}
          >
            <div className="stage-surface" ref={surface}>
              <div ref={host} className="player-host visible" />
              {!hidden && viewport && <GuidedPlaytest studio={s} />}
              {!hidden && viewport && (
                <TeamFocus studio={s} surface={surface} />
              )}
              {!hidden && viewport && <DrawingSurface />}
              {!hidden &&
                s.view === "editor" &&
                s.runtime === "ready" &&
                !s.playing && <ViewportInput />}
              {s.draggingFile && s.view === "editor" && !s.playing && (
                // The Player is a separate frame, so the drop needs a cover.
                <div
                  className="asset-drop"
                  onDragOver={(event) => event.preventDefault()}
                  onDrop={(event) => {
                    event.preventDefault();
                    const path = event.dataTransfer.getData(
                      "application/x-ada-file",
                    );
                    s.draggingFile = null;
                    s.emit();
                    if (path) s.action(() => s.placeAsset(path));
                  }}
                >
                  {t("Drop to add to the scene")}
                </div>
              )}
              {viewport && s.runtime === "error" && (
                <div
                  className={
                    s.preview.hasFrame
                      ? "runtime-loading runtime-recovery"
                      : "runtime-loading startup-error"
                  }
                >
                  <h3>{t("Could not update the scene")}</h3>
                  <p>{s.viewportError}</p>
                  <button
                    className="button"
                    onClick={act(() => s.retryViewport())}
                  >
                    {t("Retry loading")}
                  </button>
                </div>
              )}
              {viewport &&
                !hidden &&
                s.runtime !== "error" &&
                !s.preview.hasFrame && <StartupWorld preview={s.preview} />}
              {showAgent &&
                (agentAnchor || s.agentScene?.follow) &&
                !s.teamFocusCurrent && (
                  <label className="team-focus-control">
                    <select
                      aria-label={t("Scene camera")}
                      value={s.agentScene?.follow ? "ada" : ""}
                      onChange={(event) =>
                        s.followAda(event.target.value === "ada")
                      }
                    >
                      <option value="">{t("My view")}</option>
                      <option value="ada">{t("Follow Ada")}</option>
                    </select>
                  </label>
                )}
              {showAgent &&
                agentAnchor &&
                s.agentScene?.camera &&
                surface.current && (
                  <i
                    className="team-focus-ray"
                    aria-hidden="true"
                    style={(() => {
                      const [x, y] = s.agentScene.camera;
                      const dx =
                        (agentAnchor[0] - x) * surface.current.clientWidth;
                      const dy =
                        (agentAnchor[1] - y) * surface.current.clientHeight;
                      return {
                        left: x * 100 + "%",
                        top: y * 100 + "%",
                        width: Math.hypot(dx, dy),
                        transform: `rotate(${Math.atan2(dy, dx)}rad)`,
                      };
                    })()}
                  />
                )}
              {showAgent && (
                <div
                  ref={agentBadge}
                  role="status"
                  className={`stage-badge agent-stage-badge ${agentAnchor && placeAgentAnchor ? "agent-stage-anchored" : ""}`}
                  style={
                    agentAnchor && placeAgentAnchor
                      ? {
                          left: `${agentAnchor[0] * 100}%`,
                          top: `${agentAnchor[1] * 100}%`,
                        }
                      : undefined
                  }
                >
                  <span className="live-dot" aria-hidden="true" />
                  {t("Ada AI · Working")}
                </div>
              )}
            </div>
          </div>
          {viewport && !hidden && <DrawingBar />}
          {viewport && <FollowBanner />}
          {viewport &&
            !hidden &&
            !s.playing &&
            (s.viewportView.fps || s.viewportView.statistics) && (
              <ViewportStatistics studio={s} surface={surface} />
            )}
          {viewport && !showAgent && (
            <div
              className={`stage-badge${showFrameRate ? " debug-stage-badge" : ""}`}
            >
              <span
                className={s.runtime === "ready" ? "live-dot" : "muted-dot"}
              />
              <span className="stage-runtime-state">
                {s.runtime === "loading"
                  ? t("AdaEngine · Updating scene…")
                  : s.runtime === "error"
                    ? t("AdaEngine · Scene error")
                    : s.runtime === "idle"
                      ? t("AdaEngine · Starting…")
                      : s.playing
                        ? t("AdaEngine · Game running")
                        : t("AdaEngine · Scene editor")}
              </span>
              {showFrameRate && <DebugFrameRate preview={s.preview} />}
            </div>
          )}
          {viewport && (
            <>
              <div className="viewport-controls">
                <Button
                  icon="monitor"
                  label={t("Desktop view")}
                  active={!mobile}
                  onClick={() => setMobile(false)}
                />
                <Button
                  icon="phone"
                  label={t("Mobile view")}
                  active={mobile}
                  onClick={() => setMobile(true)}
                />
                {!hidden && !s.playing && <ViewportViewMenu studio={s} />}
              </div>
              <div className="viewport-toolbar">
                <Button
                  icon="folder"
                  label={
                    dockTab("project")
                      ? t("Hide project files")
                      : t("Show project files")
                  }
                  active={dockTab("project")}
                  onClick={() => s.toggleDock("project")}
                >
                  {t("Project")}
                </Button>
                <Button
                  icon="terminal"
                  label={
                    dockTab("console") ? t("Hide console") : t("Show console")
                  }
                  active={dockTab("console")}
                  onClick={() => s.toggleDock("console")}
                >
                  {t("Console")}
                </Button>
                <Button
                  icon={s.viewportExpanded ? "close" : "focus"}
                  label={
                    s.viewportExpanded
                      ? t("Return to panels (Esc)")
                      : t("Expand scene")
                  }
                  active={s.viewportExpanded}
                  onClick={() => {
                    setMobile(false);
                    s.viewportExpanded = !s.viewportExpanded;
                    s.emit();
                  }}
                />
                {!s.playing && sceneEditable && (
                  <>
                    {[
                      ["hand", "camera", t("Camera / pan (Q)")],
                      ["move", "move", t("Move (W)")],
                      ["rotate", "rotate", t("Rotate (E)")],
                      ["scale", "scale", t("Scale (R)")],
                    ].map(([tool, icon, label]) => (
                      <Button
                        key={tool}
                        icon={icon}
                        label={label}
                        active={s.tool === tool}
                        onClick={() => {
                          s.tool = tool;
                          s.emit();
                          s.editorCommand();
                        }}
                      />
                    ))}
                    <span className="divider" />
                    <Button
                      icon="cube"
                      label={t("Local movement axes")}
                      active={s.localAxes}
                      disabled={s.tool !== "move"}
                      onClick={() => {
                        s.localAxes = !s.localAxes;
                        s.emit();
                        s.editorCommand();
                      }}
                    />
                    <Button
                      icon="snap"
                      label={t("Snap: 0.5 / 10 in 2D, 15°, scale 0.1 (Ctrl)")}
                      active={s.snapTransforms}
                      onClick={() => {
                        s.snapTransforms = !s.snapTransforms;
                        s.emit();
                        s.editorCommand();
                      }}
                    />
                    <Button
                      icon="focus"
                      label={t("Focus selection (F)")}
                      disabled={!s.selected}
                      onClick={() => s.editorCommand({ action: "focus" })}
                    />
                    <Button
                      icon="reset"
                      label={t("Reset to game camera")}
                      onClick={() => s.editorCommand({ action: "reset" })}
                    />
                    <span className="divider" />
                  </>
                )}
                {!sceneEditable && !s.playing && (
                  <>
                    <Button
                      icon="focus"
                      label={t("Focus selection (F)")}
                      disabled={!s.selected}
                      onClick={() => s.editorCommand({ action: "focus" })}
                    />
                    <Button
                      icon="reset"
                      label={t("Reset to game camera")}
                      onClick={() => s.editorCommand({ action: "reset" })}
                    />
                  </>
                )}
                {(!guest || sharedScene) && (
                  <>
                    <Button
                      icon="undo"
                      label={t("Undo edit")}
                      disabled={
                        !sceneEditable ||
                        !(sharedScene?.undo ?? s.document.undoStack.length)
                      }
                      onClick={() => s.undo()}
                    />
                    <Button
                      icon="redo"
                      label={t("Redo edit")}
                      disabled={
                        !sceneEditable ||
                        !(sharedScene?.redo ?? s.document.redoStack.length)
                      }
                      onClick={() => s.redo()}
                    />
                  </>
                )}
                <Button
                  icon="help"
                  label={t("Scene controls")}
                  active={help}
                  onClick={() => setHelp(!help)}
                />
              </div>
              {help && (
                <aside className="viewport-help panel">
                  <div className="panel-heading">
                    <h2>{t("Scene controls")}</h2>
                    <Button
                      icon="close"
                      label={t("Close scene help")}
                      onClick={() => setHelp(false)}
                    />
                  </div>
                  <dl>
                    <dt>{t("Selection")}</dt>
                    <dd>{t("Click an object")}</dd>
                    <dt>{t("Gizmos")}</dt>
                    <dd>{t("W · move, E · rotate, R · scale")}</dd>
                    <dt>{t("Free camera")}</dt>
                    <dd>
                      {t("Right mouse + drag, WASD / QE, Shift for speed")}
                    </dd>
                    <dt>{t("Orbit selection")}</dt>
                    <dd>{t("Alt + left drag")}</dd>
                    <dt>{t("Pan")}</dt>
                    <dd>{t("Middle drag or Q + drag")}</dd>
                    <dt>{t("Zoom")}</dt>
                    <dd>{t("Mouse wheel")}</dd>
                    <dt>{t("Focus")}</dt>
                    <dd>{t("F or double-click")}</dd>
                    <dt>{t("Snapping")}</dt>
                    <dd>{t("Ctrl while dragging a gizmo")}</dd>
                    <dt>{t("Cancel gesture")}</dt>
                    <dd>Esc</dd>
                    <dt>{t("Duplicate / delete")}</dt>
                    <dd>Ctrl D / Delete</dd>
                    <dt>{t("Code")}</dt>
                    <dd>{t("Ctrl F · search, Tab · indent, Ctrl Z · undo")}</dd>
                  </dl>
                </aside>
              )}
            </>
          )}
          {viewport && (
            <div className="viewport-caption">
              {s.view === "preview"
                ? starterControls
                  ? canSprint
                    ? t(
                        "WASD / arrows — walk · Shift — run · Space — jump · Drag — orbit",
                      )
                    : t("WASD / arrows — move · Space — jump · Drag — orbit")
                  : t("Playing your current version")
                : t("Right mouse + WASD — camera · Wheel — zoom · F — focus")}
              <kbd>
                {s.view === "preview" ? "WebGPU" : t("W / E / R — gizmos")}
              </kbd>
            </div>
          )}
        </div>
        {docked && <Dock key={s.workspace.id} active={!hidden} />}
      </div>
      {!viewport && <div className="section-cover" aria-hidden="true" />}
      {(showObjects || showInspector) && (
        <aside
          className={`scene-sidebar ${showInspector || showConflict ? "has-inspector" : ""}`}
          aria-label={t("Scene panels")}
        >
          {showObjects && (
            <Objects
              heightPreference={objectsHeight}
              hasInspector={!!showInspector}
            />
          )}
          {sceneLock && (
            <p className="shared-text-notice" role="status">
              {sceneLock.name
                ? t(
                    "{0}’s agent is editing this file. You can edit other files.",
                    sceneLock.name,
                  )
                : t("An agent is editing this file. You can edit other files.")}
            </p>
          )}
          {sharedScene && !sharedScene.ready && !sceneLock && (
            <p className="shared-text-notice" role="status">
              {sharedScene.unavailable
                ? t("The shared scene could not be edited.")
                : t("Syncing shared file…")}
            </p>
          )}
          {showConflict && (
            <SceneConflict
              path={openScene}
              shared={sharedScene}
              locked={!!sceneLock}
            />
          )}
          {showInspector && <Inspector readOnly={!sceneEditable} />}
        </aside>
      )}
      {showAssistant && (
        <Assistant
          collapsed={assistantCollapsed}
          onToggle={() => setAssistantCollapsed(!assistantCollapsed)}
        />
      )}
      {s.view === "assets" && <Assets />}
      {s.view === "overview" && <ProjectOverview />}
      <Code key={s.workspace.id} hidden={s.view !== "code"} />
      <FilePreview />
    </main>
  );
}
function Objects({ heightPreference, hasInspector }) {
  const s = studio,
    panelId = useId(),
    [search, setSearch] = useState(""),
    [collapsed, setCollapsed] = useState(false);
  const entities = (s.scene?.entities ?? []).filter((e) =>
    e.name.toLowerCase().includes(search.toLowerCase()),
  );
  return (
    <section
      id={panelId}
      className={`panel objects-panel ${collapsed ? "collapsed" : ""}`}
    >
      <div className="panel-heading">
        <h2>{t("Scene objects")}</h2>
        <Button
          icon={collapsed ? "plus" : "minus"}
          label={collapsed ? t("Expand objects") : t("Collapse objects")}
          onClick={() => setCollapsed(!collapsed)}
        />
      </div>
      {!collapsed && (
        <>
          <div className="object-search">
            <div>
              <Icon name="search" size={15} />
              <input
                aria-label={t("Search objects")}
                placeholder={t("Find in scene")}
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
            {(s.sceneEditable ?? !s.document.readOnly) && <AddObjectMenu />}
          </div>
          <div className="tree-heading">
            <Icon name="down" size={11} /> {t("Objects")}{" "}
            <span>{entities.length}</span>
          </div>
          <div className="entity-list">
            {entities.map((e) => (
              <button
                key={e.id}
                data-annotation-entity={e.id}
                className={`entity-row ${s.selected === e.id ? "selected" : ""}`}
                onClick={() => s.select(e.id)}
                onDoubleClick={() =>
                  s.editorCommand({ action: "focus", selected: e.id })
                }
                style={{
                  paddingLeft:
                    10 + Math.min(6, hierarchyDepth(e, s.scene.entities)) * 12,
                }}
              >
                <SceneObjectIcon entity={e} />
                <span>{e.name}</span>
                {s.selected === e.id && <span className="selection-dot" />}
              </button>
            ))}
          </div>
          <div className="panel-footnote">
            <Icon name={s.repository.current ? "file" : "cloud"} size={13} />{" "}
            {s.document.readOnly
              ? s.collab?.canEditSharedScenes || s.collab?.canEditSharedText
                ? t("The host saves shared edits")
                : t("This session is view only")
              : s.repository.current
                ? t("Changes are saved in this browser")
                : t("Changes are saved automatically")}
          </div>
          <ScenePanelGrip
            panelId={panelId}
            workspaceID={s.workspace.id}
            heightPreference={heightPreference}
            hasInspector={hasInspector}
          />
        </>
      )}
    </section>
  );
}

function SceneObjectIcon({ entity }) {
  const icon = entityIcon(entity);
  const components = entity.components;
  let kind = icon;

  if (icon === "cube") {
    if (components["playground.player"]) {
      kind = "character";
    } else if (
      components["AdaScene.Model3DSource"] ||
      components["AdaScene.Mesh3DComponent"] ||
      components["AdaSprite.Mesh2D"] ||
      components["AdaSprite.Sprite"] ||
      components["AdaTilemap.TileMapComponent"]
    ) {
      kind = "geometry";
    }
  }

  return <Icon name={icon} size={15} data-entity-icon={kind} />;
}

function hierarchyDepth(entity, entities) {
  let depth = 0,
    parent = entity.parent;
  const visited = new Set([entity.id]);
  while (parent && !visited.has(parent)) {
    visited.add(parent);
    depth++;
    parent = entities.find((e) => e.id === parent)?.parent;
  }
  return depth;
}

export { Workspace };
