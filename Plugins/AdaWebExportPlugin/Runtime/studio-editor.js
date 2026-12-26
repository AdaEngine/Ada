import * as M from "./studio-editor-math.js";
import {
  PeerOverlay,
  animate,
  approach,
  nextFrame,
  validPose,
} from "./studio-peers.js";

const NS = "http://www.w3.org/2000/svg";
const colors = ["#ff6972", "#70df8a", "#70abff"];
const edges = [
  [0, 1],
  [0, 2],
  [0, 4],
  [1, 3],
  [1, 5],
  [2, 3],
  [2, 6],
  [3, 7],
  [4, 5],
  [4, 6],
  [5, 7],
  [6, 7],
];

/** DOM handles overlay the real engine canvas. All geometry comes from the live
 * AdaEngine camera/world; this module does not render a second scene. */
export class StudioEditor {
  constructor(notify) {
    this.notify = notify;
    this.tool = "move";
    this.local = false;
    this.snapping = false;
    this.selected = null;
    this.camera = null;
    this.authoredCamera = null;
    this.frames = new Map();
    this.frameID = 0;
    this.shown = null;
    this.keys = new Set();
    this.peers = new PeerOverlay(() => this.draw());
    this.svg = document.createElementNS(NS, "svg");
    Object.assign(this.svg.style, {
      position: "fixed",
      inset: "0",
      width: "100%",
      height: "100%",
      zIndex: "5",
      touchAction: "none",
      outline: "none",
    });
    this.svg.setAttribute("tabindex", "0");
    this.svg.setAttribute("role", "application");
    this.svg.setAttribute(
      "aria-label",
      "Сцена AdaEngine. Выбор объектов и гизмо. Правая кнопка — камера, F — фокус.",
    );
    this.svg.addEventListener("contextmenu", (e) => e.preventDefault());
    this.svg.addEventListener("pointerdown", (e) => this.down(e));
    this.svg.addEventListener("pointermove", (e) => this.move(e));
    this.svg.addEventListener("pointerup", (e) => this.up(e));
    this.svg.addEventListener("pointercancel", () => this.cancel());
    this.svg.addEventListener("lostpointercapture", () => {
      if (this.drag) this.cancel();
    });
    this.svg.addEventListener("wheel", (e) => this.wheel(e), {
      passive: false,
    });
    this.svg.addEventListener("keydown", (e) => this.key(e));
    this.svg.addEventListener("keyup", (e) => {
      this.keys.delete(e.code);
    });
    window.addEventListener("blur", () => {
      this.keys.clear();
      this.cancel();
    });
    this.svg.addEventListener("dblclick", (e) => {
      if (e.button === 0) this.focus();
    });
    new ResizeObserver(() => this.redrawSoon()).observe(
      document.documentElement,
    );
    this.enabled = false;
  }
  native(payload) {
    if (typeof globalThis.__adaStudioEditor !== "function")
      throw new Error("Обновите AdaPlayer: инструменты сцены недоступны");
    const result = JSON.parse(
      globalThis.__adaStudioEditor(JSON.stringify(payload)),
    );
    if (result.error) throw new Error(result.error);
    if (
      payload.type === "camera" &&
      payload.cameraOnly &&
      !Array.isArray(result.entities)
    ) {
      this.state = { ...result, entities: this.state.entities };
      this.entitiesNeedRefresh = true;
    } else {
      this.state = result;
      this.entitiesNeedRefresh = false;
    }
    return this.state;
  }
  refreshEntities() {
    if (this.entitiesNeedRefresh) this.native({ type: "state" });
  }
  async load(editMode, revision, preset, authoredCameras = new Map()) {
    this.cancel();
    this.enabled = false;
    this.svg.remove();
    this.keys.clear();
    clearTimeout(this.agentRefresh);
    this.agentRefresh = null;
    this.agentTargets = [];
    this.lastAgentAnchor = "";
    this.peers.clear();
    this.frames = new Map();
    this.shown = null;
    this.followTarget = null;
    this.followToken = null;
    this.readOnly = false;
    this.revision = revision;
    this.is3DProject = preset === "game3d";
    this.authoredCameras = authoredCameras;
    this.gizmos = true;
    this.grid = undefined;
    this.renderMode = "solid";
    if (!editMode) return;
    this.native({ type: "state" });
    this.authoredCamera = this.pose();
    if (this.camera) this.native({ type: "camera", ...this.camera });
    else this.camera = this.pose();
    this.enabled = true;
    document.body.append(this.svg);
    this.redrawSoon();
  }
  command(options) {
    if (!this.enabled)
      throw new Error("Инструменты доступны после остановки игры");
    if (options.action === "viewportView") {
      if (options.revision !== this.revision) return { ok: false };
      if (options.gizmos === false && this.drag?.kind === "gizmo")
        this.cancel();
      this.gizmos = options.gizmos !== false;
      this.grid = options.grid !== false;
      const wireframe = this.is3DProject && this.state.wireframe === true;
      if (
        wireframe &&
        ["solid", "wireframe"].includes(options.mode) &&
        this.renderMode !== options.mode
      ) {
        this.native({ type: "renderMode", mode: options.mode });
        this.renderMode = options.mode;
      }
      this.draw();
      return {
        ok: true,
        viewportView: true,
        wireframe,
        skyboxTexture: this.state.skyboxTexture === true,
      };
    }
    if (options.action === "agentProgress") {
      if (options.revision !== this.revision) return { ok: false };
      if (
        !Array.isArray(options.targets) ||
        options.targets.length > this.state.entities.length ||
        options.targets.some((id) => typeof id !== "string")
      )
        throw new Error("Invalid agent scene targets");
      this.agentTargets = options.targets;
      this.lastAgentAnchor = "";
      clearTimeout(this.agentRefresh);
      this.agentRefresh = null;
      this.drawAgentAnchor(this.geometry(null));
      return { ok: true };
    }
    if (options.action === "agentTeam") {
      if (options.revision !== this.revision) return { ok: false };
      if (
        !Array.isArray(options.targets) ||
        options.targets.length > 2 ||
        options.targets.some(
          (item) =>
            !["code", "scene"].includes(item.role) ||
            typeof item.target !== "string",
        )
      )
        throw new Error("Invalid agent scene targets");
      this.teamTargets = options.targets;
      this.teamProjection = null;
      this.draw();
      return { ok: true };
    }
    if (options.action === "agentFocus") {
      if (options.revision !== this.revision) return { ok: false };
      if (options.role === null) {
        const previous = this.beforeTeamFocus;
        this.beforeTeamFocus = null;
        if (previous) this.setCamera(previous);
        return { ok: true };
      }
      if (this.drag) return { ok: false };
      this.refreshEntities();
      const target =
        options.role === "ada"
          ? this.agentTarget
          : this.teamTargets?.find((item) => item.role === options.role)
              ?.target;
      const entity = this.state.entities.find(
        (item) => item.id === target && item.visible,
      );
      if (!entity) return { ok: false };
      const pose = this.beforeTeamFocus || this.pose();
      this.beforeTeamFocus = pose;
      this.stopFollowing();
      this.setCamera(this.focusPose(entity, pose));
      return { ok: true };
    }
    // Session updates arrive while the viewer is working: leave their drag alone.
    if (options.action === "peers") {
      this.peers.set(options.peers);
      this.draw();
      return { ok: true };
    }
    if (options.action === "follow") return this.follow(options);
    if (options.action === "annotate") {
      const p = options.point;
      if (
        options.revision !== this.revision ||
        !p ||
        ![p.x, p.y].every((n) => Number.isFinite(n) && n >= 0 && n <= 1)
      )
        throw new Error("Invalid annotation point or stale scene");
      return {
        entityID: this.hit([p.x * innerWidth, p.y * innerHeight])?.id ?? null,
      };
    }
    if (options.action === "cancel") {
      this.cancel();
      return { ok: true };
    }
    if (options.action === "previewTransform") {
      if (this.drag || options.revision !== this.revision) return { ok: false };
      this.native({
        type: "previewTransform",
        id: options.id,
        transform: options.transform,
      });
      this.draw();
      return { ok: true };
    }
    if (this.drag) this.cancel();
    if ("selected" in options) {
      this.refreshEntities();
      this.selected =
        typeof options.selected === "string" ? options.selected : null;
    }
    if (["move", "rotate", "scale", "hand"].includes(options.tool))
      this.tool = options.tool;
    if (typeof options.local === "boolean") this.local = options.local;
    if (typeof options.snap === "boolean") this.snapping = options.snap;
    if (typeof options.readOnly === "boolean") this.readOnly = options.readOnly;
    if (options.action === "focus") this.focus();
    if (options.action === "reset") {
      this.stopFollowing();
      this.setCamera(this.authoredCamera);
    }
    this.draw();
    this.reportCamera();
    return { ok: true };
  }
  input(value) {
    if (!this.enabled || value.revision !== this.revision) return { ok: false };
    const phase = value.phase;
    if (phase === "cancel") {
      this.cancel();
      return { ok: true };
    }
    const event = {
      preventDefault() {},
      proxy: true,
      altKey: value.altKey === true,
      shiftKey: value.shiftKey === true,
      ctrlKey: value.ctrlKey === true,
      metaKey: value.metaKey === true,
    };
    if (phase === "keyDown" || phase === "keyUp") {
      if (
        typeof value.key !== "string" ||
        value.key.length > 32 ||
        typeof value.code !== "string" ||
        value.code.length > 32
      )
        throw new Error("Invalid editor key");
      event.key = value.key;
      event.code = value.code;
      if (phase === "keyDown") this.key(event);
      else this.keys.delete(value.code);
    } else if (phase === "wheel") {
      if (!Number.isFinite(value.deltaY))
        throw new Error("Invalid editor wheel");
      this.wheel({ ...event, deltaY: M.clamp(value.deltaY, -200, 200) });
    } else {
      if (
        !["down", "move", "up"].includes(phase) ||
        ![
          value.x,
          value.y,
          value.width,
          value.height,
          value.pointerId,
          value.button,
        ].every(Number.isFinite) ||
        value.width <= 0 ||
        value.height <= 0 ||
        Math.abs(value.x) > 100000 ||
        Math.abs(value.y) > 100000 ||
        ![0, 1, 2, -1].includes(value.button)
      )
        throw new Error("Invalid editor pointer");
      event.clientX = (value.x / value.width) * innerWidth;
      event.clientY = (value.y / value.height) * innerHeight;
      event.pointerId = value.pointerId;
      event.button = value.button;
      event.target =
        document.elementFromPoint(
          M.clamp(event.clientX, 0, innerWidth - 1),
          M.clamp(event.clientY, 0, innerHeight - 1),
        ) || this.svg;
      if (phase === "down") this.down(event);
      if (phase === "move") this.move(event);
      if (phase === "up") this.up(event);
    }
    return { ok: true };
  }
  pose() {
    return {
      position: this.state.camera.slice(12, 15),
      rotation: M.quaternion(this.state.camera),
      ...(this.state.zoom ? { zoom: this.state.zoom } : {}),
    };
  }
  entity() {
    return this.state?.entities.find((e) => e.id === this.selected);
  }
  /** What the canvas currently shows. The engine presents a camera change a few
   * frames after it is applied; overlays drawn from `state` would run ahead.
   * Players without frame reports keep drawing from `state`. */
  view() {
    return this.shown ?? this.state;
  }
  /** The engine scheduled a scene frame: remember what it was rendered from. */
  framePrepared() {
    const id = (this.frameID = (this.frameID ?? 0) + 1);
    (this.frames ??= new Map()).set(id, this.state);
    // Discarded frames (resize, reload) are never presented.
    if (this.frames.size > 16)
      this.frames.delete(this.frames.keys().next().value);
    return id;
  }
  /** That frame reached the screen. */
  framePresented(id) {
    const state = this.frames?.get(id);
    if (!state) return;
    for (const key of this.frames.keys())
      if (key <= id) this.frames.delete(key);
    if (state === this.shown) return;
    this.shown = state;
    this.draw();
  }
  /** Tells Studio where the camera is, at most once a frame. */
  reportCamera() {
    if (this.cameraReport) return;
    this.cameraReport = true;
    nextFrame(() => {
      this.cameraReport = false;
      if (this.enabled) this.notify("camera", this.pose());
    });
  }
  follow({ camera, token }) {
    if (camera === null) {
      this.followToken = null;
      this.followTarget = null;
      return { ok: true };
    }
    if (this.drag || token === this.interruptedFollow || !validPose(camera))
      return { ok: false };
    this.followToken = token;
    const moving =
      this.followTarget !== null && this.followTarget !== undefined;
    this.followTarget = camera;
    if (!moving)
      animate((amount) => {
        const target = this.followTarget;
        if (!target || !this.enabled) return false;
        const { moving: unfinished, ...pose } = approach(
          this.pose(),
          target,
          amount,
        );
        this.setCamera(pose);
        if (!unfinished && this.followTarget === target)
          this.followTarget = null;
        return this.followTarget !== null;
      });
    return { ok: true };
  }
  /** The viewer's own navigation wins over following. */
  stopFollowing() {
    if (this.followToken === null || this.followToken === undefined) return;
    this.interruptedFollow = this.followToken;
    this.followToken = null;
    this.followTarget = null;
    this.notify("follow-stop", {});
  }
  geometry(entity = this.entity()) {
    const { camera, projection } = this.view();
    const size = [innerWidth, innerHeight],
      vp = M.multiply(projection, M.inverse(camera)),
      inv = M.inverse(vp);
    if (!inv || !entity) return { size, vp, inv };
    const origin = entity.matrix.slice(12, 15),
      screen = M.project(origin, vp, size),
      unit = M.worldUnitsPerPixel(origin, vp, inv, size);
    const basis = [0, 1, 2].map((i) =>
      this.local || this.tool === "rotate" || this.tool === "scale"
        ? M.norm(M.direction(entity.matrix, M.axis(i)))
        : M.axis(i),
    );
    return { size, vp, inv, origin, screen, unit, basis };
  }
  redrawSoon() {
    if (this.scheduled) return;
    this.scheduled = true;
    requestAnimationFrame(() =>
      requestAnimationFrame(() => {
        this.scheduled = false;
        if (!this.enabled) return;
        try {
          this.native({ type: "state" });
          this.draw();
        } catch (error) {
          this.notify("error", { message: error.message });
        }
      }),
    );
  }
  node(name, attributes, parent = this.svg) {
    const node = document.createElementNS(NS, name);
    for (const [key, value] of Object.entries(attributes))
      node.setAttribute(key, value);
    parent.append(node);
    return node;
  }
  drawGroundGrid({ vp, size }) {
    const extent = 18;
    const paths = ["", "", ""];
    const line = (start, end, path) => {
      const segment = M.projectGroundLine(start, end, vp, size);
      if (!segment) return;
      const [[x1, y1], [x2, y2]] = segment;
      paths[path] +=
        `M${x1.toFixed(2)},${y1.toFixed(2)}L${x2.toFixed(2)},${y2.toFixed(2)}`;
    };
    for (let i = -extent; i <= extent; i++) {
      line([-extent, 0, i], [extent, 0, i], i === 0 ? 1 : 0);
      line([i, 0, -extent], [i, 0, extent], i === 0 ? 2 : 0);
    }
    const group = this.node("g", {
      "data-ground-grid": "",
      "aria-hidden": "true",
      "pointer-events": "none",
      fill: "none",
    });
    const gradient = this.node(
      "linearGradient",
      {
        id: "ground-grid-ink",
        gradientUnits: "userSpaceOnUse",
        x1: 0,
        x2: 0,
        y1: size[1] * 0.38,
        y2: size[1] * 0.8,
      },
      group,
    );
    for (const [offset, opacity] of [
      [0, 0.04],
      [1, 0.24],
    ]) {
      this.node(
        "stop",
        {
          offset,
          "stop-color": "#e2e9ff",
          "stop-opacity": opacity,
        },
        gradient,
      );
    }
    paths.forEach((d, i) =>
      this.node(
        "path",
        {
          d,
          stroke: ["url(#ground-grid-ink)", colors[0], colors[2]][i],
          "stroke-opacity": i === 0 ? 1 : 0.58,
          "stroke-width": 1,
        },
        group,
      ),
    );
  }
  drawAgentAnchor({ vp, size }) {
    let anchor = null;
    let pending = false;
    const entities = new Map(
      this.view().entities.map((entity) => [entity.id, entity]),
    );
    for (const id of this.agentTargets) {
      const entity = entities.get(id);
      if (!entity?.visible) continue;
      pending ||= entity.agentPending;
      if (
        entity.agentGeometry === false ||
        entity.agentPending ||
        !entity.matrix ||
        !entity.min ||
        !entity.max
      )
        continue;
      const [min, max] = [entity.min, entity.max];
      const upperCenter = M.point(entity.matrix, [
        (min[0] + max[0]) / 2,
        max[1],
        (min[2] + max[2]) / 2,
      ]);
      const p = M.project(upperCenter, vp, size);
      if (
        !p ||
        p[2] < 0 ||
        p[2] > 1 ||
        p[0] < 0 ||
        p[0] > size[0] ||
        p[1] < 0 ||
        p[1] > size[1]
      )
        continue;
      const pose =
        this.state.camera &&
        this.state.projection &&
        this.focusPose(entity, this.pose());
      const c = pose && M.project(pose.position, vp, size);
      const camera =
        c &&
        c[2] >= 0 &&
        c[2] <= 1 &&
        c[0] >= 0 &&
        c[0] <= size[0] &&
        c[1] >= 0 &&
        c[1] <= size[1]
          ? [c[0] / size[0], c[1] / size[1]]
          : null;
      anchor = {
        id,
        point: [p[0] / size[0], p[1] / size[1]],
        ...(camera && { camera }),
      };
      break;
    }
    this.agentTarget = anchor?.id;
    const key = JSON.stringify(anchor);
    if (key !== this.lastAgentAnchor) {
      this.lastAgentAnchor = key;
      this.notify("agent-progress", anchor);
    }
    if (pending && !this.agentRefresh) {
      const revision = this.revision;
      this.agentRefresh = setTimeout(() => {
        this.agentRefresh = null;
        if (this.enabled && revision === this.revision) this.redrawSoon();
      }, 250);
    }
  }
  cameraDescription(entity) {
    return entity?.camera || this.authoredCameras?.get(entity?.id);
  }
  drawCameras(entities, { vp, size }) {
    for (const entity of entities) {
      const camera = this.cameraDescription(entity);
      if (!camera || !entity.visible) continue;
      const group = this.node("g", {
        "data-camera-gizmo": entity.id,
        "pointer-events": "none",
        fill: "none",
        stroke: "#ffc75a",
        "stroke-width": this.selected === entity.id ? 2 : 1.5,
        opacity: camera.active === false ? 0.48 : 0.92,
      });
      for (const [start, end] of M.cameraLines(
        entity.matrix,
        camera,
        size,
        this.is3DProject,
      )) {
        const segment = M.projectCameraSegment(start, end, vp, size);
        if (!segment) continue;
        const [[x1, y1], [x2, y2]] = segment;
        this.node("line", { x1, y1, x2, y2 }, group);
      }
      const center = M.project(entity.matrix.slice(12, 15), vp, size);
      if (center && center[2] >= 0 && center[2] <= 1)
        this.node(
          "rect",
          { x: center[0] - 6, y: center[1] - 4, width: 12, height: 8, rx: 1 },
          group,
        );
    }
  }
  draw() {
    if (!this.enabled) return;
    // Keep the root/captured pointer alive while replacing only its visuals.
    this.svg.replaceChildren();
    const view = this.view();
    const gizmos = this.gizmos !== false;
    const entity =
      gizmos &&
      view.entities.find(
        (item) => item.id === this.selected && item.visible !== false,
      );
    const showGrid =
      this.is3DProject &&
      (this.grid ??
        !view.entities.some((item) => item.visible && item.pickable));
    if (
      !entity &&
      !showGrid &&
      !gizmos &&
      !this.agentTargets?.length &&
      !this.teamTargets?.length &&
      !this.peers?.size
    )
      return;
    const g = this.geometry(entity);
    if (this.agentTargets?.length) this.drawAgentAnchor(g);
    if (this.teamTargets?.length) this.drawTeamTargets(g);
    if (showGrid) this.drawGroundGrid(g);
    this.peers?.draw(this, g);
    if (gizmos) this.drawCameras(view.entities, g);
    if (!entity || !g.screen || !g.unit || g.screen[2] < 0 || g.screen[2] > 1)
      return;
    const corners = M.boxCorners(entity).map((p) => M.project(p, g.vp, g.size));
    for (const [a, b] of this.cameraDescription(entity) ? [] : edges)
      if (corners[a] && corners[b])
        this.node("line", {
          x1: corners[a][0],
          y1: corners[a][1],
          x2: corners[b][0],
          y2: corners[b][1],
          stroke: "#d1c7ff",
          "stroke-width": 1.2,
          "stroke-opacity": 0.85,
          "pointer-events": "none",
        });
    if (this.tool === "hand" || this.readOnly) return;
    const axes = view.zoom ? [0, 1] : [0, 1, 2];
    if (this.tool === "rotate") {
      for (const i of view.zoom ? [2] : axes) {
        const a = g.basis[(i + 1) % 3],
          b = g.basis[(i + 2) % 3],
          points = [];
        for (let n = 0; n <= 96; n++) {
          const angle = (n / 96) * Math.PI * 2,
            p = M.project(
              M.add(
                g.origin,
                M.mul(
                  M.add(M.mul(a, Math.cos(angle)), M.mul(b, Math.sin(angle))),
                  g.unit * 70,
                ),
              ),
              g.vp,
              g.size,
            );
          if (p) points.push(p.slice(0, 2).join(","));
        }
        const group = this.node("g", {
          "data-handle": i,
          role: "button",
          "aria-label": `Вращение ${"XYZ"[i]}`,
          style: "cursor:grab",
        });
        const path = {
          points: points.join(" "),
          fill: "none",
          "stroke-linejoin": "round",
        };
        this.node(
          "polyline",
          { ...path, stroke: "#080a10", "stroke-width": 5 },
          group,
        );
        this.node(
          "polyline",
          { ...path, stroke: colors[i], "stroke-width": 2.5 },
          group,
        );
        this.node(
          "polyline",
          { ...path, stroke: "transparent", "stroke-width": 13 },
          group,
        );
      }
    } else {
      for (const i of axes) {
        const end = M.project(
          M.add(g.origin, M.mul(g.basis[i], g.unit * 86)),
          g.vp,
          g.size,
        );
        if (!end) continue;
        const delta = M.norm(M.sub(end.slice(0, 2), g.screen.slice(0, 2))),
          start = M.add(g.screen.slice(0, 2), M.mul(delta, 13));
        const group = this.node("g", {
          "data-handle": i,
          role: "button",
          "aria-label": `${this.tool === "scale" ? "Масштаб" : "Перемещение"} ${"XYZ"[i]}`,
          style: "cursor:grab",
        });
        const line = { x1: start[0], y1: start[1], x2: end[0], y2: end[1] };
        this.node(
          "line",
          { ...line, stroke: "#080a10", "stroke-width": 6 },
          group,
        );
        this.node(
          "line",
          { ...line, stroke: colors[i], "stroke-width": 3 },
          group,
        );
        this.node(
          "line",
          { ...line, stroke: "transparent", "stroke-width": 16 },
          group,
        );
        if (this.tool === "scale")
          this.node(
            "rect",
            {
              x: end[0] - 5,
              y: end[1] - 5,
              width: 10,
              height: 10,
              fill: colors[i],
              stroke: "#080a10",
            },
            group,
          );
        else {
          const normal = [-delta[1], delta[0]],
            base = M.sub(end.slice(0, 2), M.mul(delta, 12));
          this.node(
            "polygon",
            {
              points: [
                end.slice(0, 2),
                M.add(base, M.mul(normal, 5)),
                M.sub(base, M.mul(normal, 5)),
              ]
                .map((p) => p.join(","))
                .join(" "),
              fill: colors[i],
            },
            group,
          );
        }
        const label = this.node(
          "text",
          {
            x: end[0] + 9,
            y: end[1] - 7,
            fill: colors[i],
            "font-family": "system-ui",
            "font-size": 11,
            "font-weight": 700,
            "pointer-events": "none",
          },
          group,
        );
        label.textContent = "XYZ"[i];
      }
      this.node("rect", {
        x: g.screen[0] - 6,
        y: g.screen[1] - 6,
        width: 12,
        height: 12,
        rx: 2,
        fill: "#e2d9ff",
        stroke: "#171321",
        "stroke-width": 2,
        "data-handle": "center",
        role: "button",
        "aria-label":
          this.tool === "scale"
            ? "Равномерный масштаб"
            : "Перемещение в плоскости камеры",
        style: "cursor:move",
      });
    }
  }
  down(event) {
    if (!this.enabled || this.drag) return;
    this.refreshEntities();
    event.preventDefault();
    if (!event.proxy) {
      this.svg.focus();
      this.svg.setPointerCapture(event.pointerId);
    }
    const p = [event.clientX, event.clientY],
      handle = event.target
        .closest("[data-handle]")
        ?.getAttribute("data-handle");
    if (
      this.gizmos !== false &&
      event.button === 0 &&
      !event.altKey &&
      handle != null
    ) {
      const entity = this.entity();
      const shown = this.view();
      const visible = shown.entities.find((item) => item.id === this.selected);
      if (!entity || !visible) return;
      const g = this.geometry(visible);
      if (!g.inv) return;
      const index = handle === "center" ? null : Number(handle),
        a = index === null ? null : g.basis[index],
        r = M.ray(p, g.inv, g.size);
      const normal = index === null ? M.norm(shown.camera.slice(8, 11)) : a;
      const hit = M.planePoint(r, g.origin, normal);
      this.drag = {
        kind: "gizmo",
        pointer: event.pointerId,
        p,
        g,
        index,
        a,
        normal,
        entity: structuredClone(entity),
        start: this.transform(entity),
        last: this.transform(entity),
        parameter: a ? M.axisParameter(r, g.origin, a) : null,
        plane: hit,
        angleVector: hit ? M.norm(M.sub(hit, g.origin)) : null,
        angle: 0,
      };
    } else if (
      event.button === 2 ||
      event.altKey ||
      event.button === 1 ||
      this.tool === "hand"
    ) {
      this.stopFollowing();
      this.drag = {
        kind: "camera",
        pointer: event.pointerId,
        p,
        lastP: p,
        pose: this.pose(),
        pan: event.button === 1 || !!this.state.zoom || this.tool === "hand",
        orbit: event.altKey && event.button === 0,
      };
      this.flyTime = performance.now();
      this.fly();
    } else if (event.button === 0)
      this.drag = { kind: "pick", pointer: event.pointerId, p };
  }
  transform(e) {
    return {
      position: [...e.position],
      rotation: [...e.rotation],
      scale: [...e.scale],
    };
  }
  move(event) {
    const drag = this.drag;
    if (!drag) return;
    const p = [event.clientX, event.clientY];
    if (drag.kind === "camera") {
      const delta = M.sub(p, drag.lastP);
      drag.lastP = p;
      if (drag.pan) {
        const pose = this.pose(),
          entity = this.entity(),
          center =
            entity?.matrix.slice(12, 15) ??
            M.add(pose.position, M.mul(this.state.camera.slice(8, 11), 10));
        const g = this.geometry(),
          unit = M.worldUnitsPerPixel(center, g.vp, g.inv, g.size) || 0.01;
        const offset = M.add(
          M.mul(this.state.camera.slice(0, 3), -delta[0] * unit),
          M.mul(this.state.camera.slice(4, 7), delta[1] * unit),
        );
        this.setCamera({ ...pose, position: M.add(pose.position, offset) });
      } else this.look(delta, drag.orbit);
      return;
    }
    if (drag.kind !== "gizmo") return;
    const { g, index, a, start } = drag,
      r = M.ray(p, g.inv, g.size),
      snapping = this.snapping || event.ctrlKey || event.metaKey;
    let result = structuredClone(start);
    if (this.tool === "move") {
      let delta;
      if (index === null) {
        const hit = M.planePoint(r, g.origin, drag.normal);
        if (!hit || !drag.plane) return;
        delta = M.sub(hit, drag.plane);
      } else {
        const parameter = M.axisParameter(r, g.origin, a);
        if (parameter == null || drag.parameter == null) return;
        delta = M.mul(a, parameter - drag.parameter);
      }
      if (snapping) {
        const step = this.state.zoom ? 10 : 0.5;
        delta =
          index === null
            ? delta.map((v) => M.snap(v, step))
            : M.mul(a, M.snap(M.dot(delta, a), step));
      }
      result = M.translateLocal(start, delta, drag.entity.parent);
    } else if (this.tool === "scale") {
      let amount;
      if (index === null) amount = (drag.p[1] - p[1]) / 90;
      else {
        const end = M.project(
          M.add(g.origin, M.mul(a, g.unit * 86)),
          g.vp,
          g.size,
        );
        amount =
          M.dot(
            M.sub(p, drag.p),
            M.norm(M.sub(end.slice(0, 2), g.screen.slice(0, 2))),
          ) / 90;
      }
      const factor = Math.exp(M.clamp(amount, -5, 5));
      result.scale = start.scale.map((v, i) =>
        index === null || i === index
          ? (Math.sign(v) || 1) *
            Math.max(
              0.01,
              snapping
                ? M.snap(Math.abs(v) * factor, 0.1)
                : Math.abs(v) * factor,
            )
          : v,
      );
    } else {
      const hit = M.planePoint(r, g.origin, a);
      if (!hit || !drag.angleVector) return;
      const vector = M.norm(M.sub(hit, g.origin));
      drag.angle += Math.atan2(
        M.dot(a, M.cross(drag.angleVector, vector)),
        M.dot(drag.angleVector, vector),
      );
      drag.angleVector = vector;
      const angle = snapping ? M.snap(drag.angle, Math.PI / 12) : drag.angle;
      result = M.rotateLocal(start, M.axis(index), angle);
    }
    if (
      Object.values(result)
        .flat()
        .some((n) => !Number.isFinite(n) || Math.abs(n) > 999999)
    )
      return;
    try {
      this.native({ type: "transform", id: drag.entity.id, transform: result });
      drag.last = result;
      this.draw();
    } catch (error) {
      this.cancel();
      this.notify("error", { message: error.message });
    }
  }
  up(event) {
    const drag = this.drag;
    if (!drag) return;
    this.drag = null;
    this.keys.clear();
    if (this.svg.hasPointerCapture(event.pointerId))
      this.svg.releasePointerCapture(event.pointerId);
    if (
      drag.kind === "pick" &&
      M.length(M.sub([event.clientX, event.clientY], drag.p)) < 5
    )
      this.pick(drag.p);
    if (
      drag.kind === "gizmo" &&
      JSON.stringify(drag.last) !== JSON.stringify(drag.start)
    )
      this.notify("transform", {
        id: drag.entity.id,
        transform: drag.last,
        revision: this.revision,
      });
    this.draw();
  }
  cancel() {
    const drag = this.drag;
    this.drag = null;
    this.keys.clear();
    if (drag?.kind === "gizmo" && this.enabled) {
      try {
        this.native({
          type: "transform",
          id: drag.entity.id,
          transform: drag.start,
        });
      } catch {}
    }
    if (drag && this.svg.hasPointerCapture(drag.pointer))
      this.svg.releasePointerCapture(drag.pointer);
    if (this.enabled) this.draw();
  }
  pick(p) {
    this.selected = this.hit(p)?.id ?? null;
    this.notify("select", { id: this.selected });
    this.draw();
  }
  hit(p) {
    this.refreshEntities();
    const shown = this.view();
    const g = this.geometry(null);
    if (!g.inv) return null;
    if (this.gizmos !== false) {
      const cameras = shown.entities
        .flatMap((entity) => {
          if (!entity.visible || !this.cameraDescription(entity)) return [];
          const point = M.project(entity.matrix.slice(12, 15), g.vp, g.size);
          if (!point || point[2] < 0 || point[2] > 1) return [];
          const distance = Math.hypot(point[0] - p[0], point[1] - p[1]);
          return distance <= 10 ? [{ entity, distance, depth: point[2] }] : [];
        })
        .sort(
          (a, b) =>
            a.distance - b.distance ||
            a.depth - b.depth ||
            a.entity.id.localeCompare(b.entity.id),
        );
      if (cameras.length) return cameras[0].entity;
    }
    const r = M.ray(p, g.inv, g.size);
    const hits = shown.entities
      .filter((e) => e.visible && e.pickable)
      .flatMap((e) => {
        const t = M.intersectBox(r, e.matrix, e.min, e.max);
        return t === null ? [] : [{ e, t }];
      })
      .sort((a, b) =>
        shown.zoom && a.e.sprite && b.e.sprite
          ? b.e.matrix[14] - a.e.matrix[14] || b.e.id.localeCompare(a.e.id)
          : a.t - b.t,
      );
    return hits[0]?.e;
  }
  setCamera(pose) {
    if (!pose) return;
    this.native({
      type: "camera",
      ...pose,
      cameraOnly: !this.selected && !this.drag?.orbit,
    });
    this.camera = this.pose();
    this.draw();
    this.reportCamera();
  }
  look(delta, orbit = false) {
    const pose = this.pose(),
      sign = orbit ? -1 : 1,
      yaw = M.quatAxis([0, 1, 0], sign * delta[0] * 0.004),
      pitch = M.quatAxis([1, 0, 0], sign * delta[1] * 0.004);
    let rotation = M.norm(M.quatMul(M.quatMul(yaw, pose.rotation), pitch));
    // Avoid flipping through the poles while retaining a level horizon.
    if (Math.abs(M.rotate(rotation, [0, 0, 1])[1]) > 0.995)
      rotation = M.norm(M.quatMul(yaw, pose.rotation));
    let position = pose.position;
    if (orbit) {
      const center = this.entity()?.matrix.slice(12, 15) ?? [0, 0, 0],
        distance = Math.max(0.1, M.length(M.sub(position, center)));
      position = M.sub(center, M.mul(M.rotate(rotation, [0, 0, 1]), distance));
    }
    this.setCamera({ ...pose, position, rotation });
  }
  wheel(event) {
    if (!this.enabled || this.drag?.kind === "gizmo") return;
    event.preventDefault();
    this.stopFollowing();
    const pose = this.pose(),
      amount = M.clamp(event.deltaY, -200, 200);
    if (pose.zoom)
      this.setCamera({
        ...pose,
        zoom: M.clamp(pose.zoom * Math.exp(-amount * 0.002), 0.1, 10000),
      });
    else {
      const center = this.entity()?.matrix.slice(12, 15) ?? [0, 0, 0],
        distance = Math.max(1, M.length(M.sub(pose.position, center)));
      this.setCamera({
        ...pose,
        position: M.add(
          pose.position,
          M.mul(this.state.camera.slice(8, 11), -amount * distance * 0.0015),
        ),
      });
    }
  }
  focus() {
    this.refreshEntities();
    const entity = this.entity();
    if (!entity) return;
    this.stopFollowing();
    this.setCamera(this.focusPose(entity, this.pose()));
  }
  focusPose(entity, pose) {
    const corners = M.boxCorners(entity),
      center = M.mul(corners.reduce(M.add, [0, 0, 0]), 1 / 8),
      radius = Math.max(0.5, ...corners.map((p) => M.length(M.sub(p, center))));
    if (pose.zoom) {
      const size = M.sub(entity.max, entity.min),
        world = M.length(M.direction(entity.matrix, size));
      return {
        ...pose,
        position: [center[0], center[1], pose.position[2]],
        zoom: M.clamp(
          Math.min(innerWidth, innerHeight) / (Math.max(1, world) * 2.4),
          0.1,
          10000,
        ),
      };
    } else {
      const aspect = innerWidth / innerHeight,
        fov = Math.atan(1 / Math.abs(this.state.projection[5])),
        fit =
          (radius /
            Math.sin(Math.min(fov, Math.atan(Math.tan(fov) * aspect)))) *
          1.25;
      return {
        ...pose,
        position: M.sub(
          center,
          M.mul(this.state.camera.slice(8, 11), Math.max(1, fit)),
        ),
      };
    }
  }
  drawTeamTargets({ vp, size }) {
    const points = [];
    for (const { role, target } of this.teamTargets) {
      const entity = this.view().entities.find(
        (item) =>
          item.id === target &&
          item.visible &&
          item.agentGeometry !== false &&
          !item.agentPending &&
          item.matrix &&
          item.min &&
          item.max,
      );
      if (!entity) continue;
      const [min, max] = [entity.min, entity.max];
      const world = M.point(entity.matrix, [
        (min[0] + max[0]) / 2,
        max[1],
        (min[2] + max[2]) / 2,
      ]);
      const project = (location) => {
        const p = M.project(location, vp, size);
        return p &&
          p[2] >= 0 &&
          p[2] <= 1 &&
          p[0] >= 0 &&
          p[0] <= size[0] &&
          p[1] >= 0 &&
          p[1] <= size[1]
          ? [p[0] / size[0], p[1] / size[1]]
          : null;
      };
      const point = project(world);
      if (point) {
        const pose = this.focusPose(entity, this.pose());
        points.push({ role, target, point, camera: project(pose.position) });
      }
    }
    const signature = JSON.stringify(points);
    if (signature !== this.teamProjection) {
      this.teamProjection = signature;
      this.notify("agent-team", points);
    }
  }
  key(event) {
    if (!this.enabled) return;
    if (event.key === "Escape") {
      event.preventDefault();
      const active = !!this.drag;
      this.cancel();
      if (!active) this.notify("shortcut", { key: "escape" });
      return;
    }
    if (
      (event.ctrlKey || event.metaKey) &&
      ["z", "s", "d"].includes(event.key.toLowerCase())
    ) {
      event.preventDefault();
      this.cancel();
      this.notify("shortcut", {
        key: event.key.toLowerCase(),
        shift: event.shiftKey,
      });
      return;
    }
    if (this.drag?.kind === "camera") {
      this.keys.add(event.code);
      event.preventDefault();
      return;
    }
    if (this.drag) return;
    const tool = { KeyW: "move", KeyE: "rotate", KeyR: "scale", KeyQ: "hand" }[
      event.code
    ];
    if (tool) {
      event.preventDefault();
      this.tool = tool;
      this.notify("tool", { tool });
      this.draw();
    }
    if (event.code === "KeyF") {
      event.preventDefault();
      this.focus();
    }
    if (event.code === "Delete" || event.code === "Backspace") {
      event.preventDefault();
      this.notify("shortcut", { key: "delete" });
    }
  }
  fly() {
    if (this.drag?.kind !== "camera") return;
    const now = performance.now(),
      dt = Math.min(0.05, (now - this.flyTime) / 1000);
    this.flyTime = now;
    if (!this.drag.pan && !this.drag.orbit && this.keys.size) {
      const offset = [
        +this.keys.has("KeyD") - +this.keys.has("KeyA"),
        +this.keys.has("KeyE") - +this.keys.has("KeyQ"),
        +this.keys.has("KeyW") - +this.keys.has("KeyS"),
      ];
      if (M.length(offset)) {
        const pose = this.pose(),
          speed =
            this.keys.has("ShiftLeft") || this.keys.has("ShiftRight") ? 15 : 4;
        this.setCamera({
          ...pose,
          position: M.add(
            pose.position,
            M.mul(M.rotate(pose.rotation, M.norm(offset)), dt * speed),
          ),
        });
      }
    }
    requestAnimationFrame(() => this.fly());
  }
}
