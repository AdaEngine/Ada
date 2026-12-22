// Other participants' editor cameras and selections, drawn on the editor
// overlay. Poses arrive at most 15 times a second and are interpolated here.
import * as M from "./studio-editor-math.js";

// View cone, in world units along the camera's own axes.
const DEPTH = 2.4;
const HALF_WIDTH = 1.5;
const HALF_HEIGHT = 0.9;
/** Opacity of the cone from its tip to its open end. */
const FADE = [
  [0, 0.42],
  [0.45, 0.18],
  [1, 0],
];
const LIGHT = M.norm([0.4, 0.85, -0.35]);
const BOX_EDGES = [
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

export const nextFrame = (callback) =>
  globalThis.requestAnimationFrame
    ? globalThis.requestAnimationFrame(callback)
    : setTimeout(() => callback(performance.now()), 16);

const vector = (value, length) =>
  Array.isArray(value) &&
  value.length === length &&
  value.every((n) => Number.isFinite(n) && Math.abs(n) < 1_000_000);

export function validPose(value) {
  return (
    vector(value?.position, 3) &&
    vector(value?.rotation, 4) &&
    M.length(value.rotation) > 0.00001 &&
    (value.zoom === undefined ||
      (Number.isFinite(value.zoom) && value.zoom > 0))
  );
}

/** Moves `from` toward `to`; returns `to` itself once the rest is invisible. */
export function approach(from, to, amount) {
  const sign = M.dot(from.rotation, to.rotation) < 0 ? -1 : 1;
  const target = M.mul(M.norm(to.rotation), sign);
  const position = M.add(
    from.position,
    M.mul(M.sub(to.position, from.position), amount),
  );
  const rotation = M.norm(
    M.add(from.rotation, M.mul(M.sub(target, from.rotation), amount)),
  );
  const zoom =
    to.zoom === undefined
      ? undefined
      : Math.exp(
          Math.log(from.zoom ?? to.zoom) +
            (Math.log(to.zoom) - Math.log(from.zoom ?? to.zoom)) * amount,
        );
  const done =
    M.length(M.sub(to.position, position)) < 0.002 &&
    M.length(M.sub(target, rotation)) < 0.002 &&
    (zoom === undefined || Math.abs(zoom / to.zoom - 1) < 0.002);
  if (done) return { ...to };
  return {
    position,
    rotation,
    ...(zoom === undefined ? {} : { zoom }),
    moving: true,
  };
}

/** Calls `step(amount)` every frame until it returns false. */
export function animate(step) {
  let previous = performance.now();
  const run = () => {
    const now = performance.now();
    const amount = 1 - Math.exp(-Math.max(1, now - previous) / 70);
    previous = now;
    if (step(amount)) nextFrame(run);
  };
  nextFrame(run);
}

/** Cuts a polygon at the viewer's near plane and projects what remains. */
function projectFace(points, vp, size) {
  const depth = (point) => M.vector(vp, point)[2];
  const kept = [];
  points.forEach((point, i) => {
    const next = points[(i + 1) % points.length];
    const from = depth(point);
    const to = depth(next);
    if (from >= 0) kept.push(point);
    if (from >= 0 !== to >= 0)
      kept.push(M.add(point, M.mul(M.sub(next, point), from / (from - to))));
  });
  const screen = kept.map((point) => M.project(point, vp, size));
  return screen.length > 2 && screen.every(Boolean) ? screen : null;
}

const polygonPoints = (screen) =>
  screen.map((p) => `${p[0].toFixed(1)},${p[1].toFixed(1)}`).join(" ");

const shade = (color, amount) =>
  `rgb(${[1, 3, 5]
    .map((i) => Math.round(parseInt(color.slice(i, i + 2), 16) * amount))
    .join(",")})`;

/** Four triangles from the tip, fading out toward the open end. */
function drawCone(editor, group, id, color, tip, corners, { vp, size }) {
  corners.forEach((corner, i) => {
    const next = corners[(i + 1) % 4];
    const screen = projectFace([tip, corner, next], vp, size);
    if (!screen) return;
    const middle = M.mul(M.add(corner, next), 0.5);
    const axis = M.projectGroundLine(tip, middle, vp, size);
    const edge = M.projectGroundLine(corner, next, vp, size);
    let fill = color;
    if (axis && edge) {
      // Perpendicular to the open edge, so the whole edge reaches zero.
      const from = axis[0].slice(0, 2);
      const along = M.norm(M.sub(edge[1].slice(0, 2), edge[0].slice(0, 2)));
      const reach = M.sub(from, edge[0].slice(0, 2));
      const to = M.add(edge[0].slice(0, 2), M.mul(along, M.dot(reach, along)));
      const gradient = editor.node(
        "linearGradient",
        {
          id: `${id}-${i}`,
          gradientUnits: "userSpaceOnUse",
          x1: from[0],
          y1: from[1],
          x2: to[0],
          y2: to[1],
        },
        group,
      );
      for (const [offset, opacity] of FADE)
        editor.node(
          "stop",
          { offset, "stop-color": color, "stop-opacity": opacity },
          gradient,
        );
      fill = `url(#${id}-${i})`;
    }
    editor.node(
      "polygon",
      {
        points: polygonPoints(screen),
        fill,
        ...(fill === color ? { "fill-opacity": 0.12 } : {}),
      },
      group,
    );
  });
}

/** A small shaded camera sitting behind the tip of its view cone. */
function drawBody(editor, group, color, local, eye, { vp, size }) {
  const rect = (x, y, z) => [
    local(-x, y, z),
    local(x, y, z),
    local(x, -y, z),
    local(-x, -y, z),
  ];
  const box = (back, front) => [
    back,
    [...front].reverse(),
    ...[0, 1, 2, 3].map((i) => [
      back[(i + 1) % 4],
      back[i],
      front[i],
      front[(i + 1) % 4],
    ]),
  ];
  const solids = [
    box(rect(0.19, 0.13, -0.5), rect(0.19, 0.13, -0.16)),
    box(rect(0.07, 0.07, -0.16), rect(0.13, 0.11, 0)),
  ];
  const faces = [];
  for (const solid of solids) {
    const all = solid.flat();
    const center = M.mul(all.reduce(M.add), 1 / all.length);
    for (const points of solid) {
      const middle = M.mul(points.reduce(M.add), 1 / points.length);
      let normal = M.norm(
        M.cross(M.sub(points[1], points[0]), M.sub(points[2], points[0])),
      );
      if (M.dot(normal, M.sub(middle, center)) < 0) normal = M.mul(normal, -1);
      const view = M.sub(eye, middle);
      if (M.dot(normal, view) <= 0) continue;
      faces.push({
        points,
        distance: M.length(view),
        light: 0.5 + 0.5 * Math.max(0, M.dot(normal, LIGHT)),
      });
    }
  }
  // The marker on top tells which way is up.
  const marker = [
    local(-0.1, 0.17, -0.33),
    local(0.1, 0.17, -0.33),
    local(0, 0.31, -0.33),
  ];
  faces.push({
    points: marker,
    distance: M.length(M.sub(eye, local(0, 0.21, -0.33))),
    light: 1,
  });
  for (const face of faces.sort((a, b) => b.distance - a.distance)) {
    const screen = projectFace(face.points, vp, size);
    if (!screen) continue;
    const fill = shade(color, face.light);
    editor.node(
      "polygon",
      {
        points: polygonPoints(screen),
        fill,
        // Closes the hairline gaps between neighbouring faces.
        stroke: fill,
        "stroke-width": 0.6,
        "stroke-linejoin": "round",
      },
      group,
    );
  }
}

/** Name tag with a small pointer toward what it names. */
function drawTag(editor, group, label, color, [x, y]) {
  const width = Array.from(label).length * 7 + 20;
  const tag = editor.node(
    "g",
    { style: "filter:drop-shadow(0 2px 5px rgba(0,0,0,.35))" },
    group,
  );
  editor.node(
    "rect",
    { x: x - width / 2, y: y - 31, width, height: 22, rx: 11, fill: color },
    tag,
  );
  editor.node(
    "polygon",
    {
      points: `${x - 5},${y - 10} ${x + 5},${y - 10} ${x},${y - 4}`,
      fill: color,
    },
    tag,
  );
  const text = editor.node(
    "text",
    {
      x,
      y: y - 16,
      "text-anchor": "middle",
      fill: "#101112",
      "font-family": "system-ui",
      "font-size": 12,
      "font-weight": 600,
    },
    tag,
  );
  text.textContent = label;
}

export class PeerOverlay {
  items = new Map();
  animating = false;

  constructor(redraw) {
    this.redraw = redraw;
  }

  get size() {
    return this.items.size;
  }

  clear() {
    this.items.clear();
  }

  set(list) {
    if (!Array.isArray(list) || list.length > 16)
      throw new Error("Invalid participants");
    const next = new Map();
    for (const value of list) {
      if (
        typeof value?.id !== "string" ||
        typeof value.label !== "string" ||
        !/^#[0-9a-f]{6}$/.test(value.color) ||
        !validPose(value)
      )
        continue;
      const target = {
        position: value.position,
        rotation: M.norm(value.rotation),
        ...(value.zoom === undefined ? {} : { zoom: value.zoom }),
      };
      next.set(value.id, {
        label: value.label.slice(0, 80),
        color: value.color,
        selected: typeof value.selected === "string" ? value.selected : null,
        pose: this.items.get(value.id)?.pose ?? target,
        target,
      });
    }
    this.items = next;
    this.start();
  }

  start() {
    const moving = () =>
      [...this.items.values()].some(
        (item) => JSON.stringify(item.pose) !== JSON.stringify(item.target),
      );
    if (this.animating || !moving()) return;
    this.animating = true;
    animate((amount) => {
      for (const item of this.items.values()) {
        const { moving: _, ...pose } = approach(item.pose, item.target, amount);
        item.pose = pose;
      }
      this.redraw();
      this.animating = moving();
      return this.animating;
    });
  }

  draw(editor, { vp, size }) {
    if (!this.items.size || !vp) return;
    // Draw against the frame on screen, like the local selection.
    const shown = editor.view();
    const own = shown.camera.slice(12, 15);
    const far = (item) => M.length(M.sub(item.pose.position, own));
    // Nearer participants are painted over farther ones.
    const items = [...this.items].sort((a, b) => far(b[1]) - far(a[1]));
    items.forEach(([id, item], index) => {
      const group = editor.node("g", {
        "data-peer": id,
        "pointer-events": "none",
      });
      const selected = shown.entities.find(
        (e) => e.id === item.selected,
      );
      if (selected) {
        const corners = M.boxCorners(selected);
        let path = "";
        for (const [a, b] of BOX_EDGES) {
          const line = M.projectGroundLine(corners[a], corners[b], vp, size);
          if (line)
            path += `M${line[0][0].toFixed(1)},${line[0][1].toFixed(1)}L${line[1][0].toFixed(1)},${line[1][1].toFixed(1)}`;
        }
        if (path)
          editor.node(
            "path",
            {
              d: path,
              fill: "none",
              stroke: item.color,
              "stroke-width": 1.4,
              "stroke-dasharray": "5 4",
            },
            group,
          );
      }
      const { position, rotation, zoom } = item.pose;
      let anchor;
      if (shown.zoom && zoom) {
        // 2D: the area this participant sees, for a window like ours.
        const width = size[0] / zoom / 2;
        const height = size[1] / zoom / 2;
        const corner = (x, y, inset = 0) => [
          position[0] + x * (width - inset),
          position[1] + y * (height - inset),
          0,
        ];
        const signs = [
          [-1, 1],
          [1, 1],
          [1, -1],
          [-1, -1],
        ];
        const area = projectFace(
          signs.map(([x, y]) => corner(x, y)),
          vp,
          size,
        );
        if (area)
          editor.node(
            "polygon",
            {
              points: polygonPoints(area),
              fill: item.color,
              "fill-opacity": 0.1,
            },
            group,
          );
        const mark = Math.min(width, height) * 0.18;
        for (const [x, y] of signs) {
          const triangle = projectFace(
            [
              corner(x, y),
              [position[0] + x * (width - mark), position[1] + y * height, 0],
              [position[0] + x * width, position[1] + y * (height - mark), 0],
            ],
            vp,
            size,
          );
          if (triangle)
            editor.node(
              "polygon",
              { points: polygonPoints(triangle), fill: item.color },
              group,
            );
        }
        anchor = M.project(corner(0, 1), vp, size);
      } else {
        // Following someone puts our camera inside theirs.
        if (far(item) < 0.25) return;
        const local = (x, y, z) =>
          M.add(position, M.rotate(rotation, [x, y, z]));
        const corners = [
          local(-HALF_WIDTH, HALF_HEIGHT, DEPTH),
          local(HALF_WIDTH, HALF_HEIGHT, DEPTH),
          local(HALF_WIDTH, -HALF_HEIGHT, DEPTH),
          local(-HALF_WIDTH, -HALF_HEIGHT, DEPTH),
        ];
        const geometry = { vp, size };
        drawCone(
          editor,
          group,
          `ada-peer-${index}`,
          item.color,
          position,
          corners,
          geometry,
        );
        drawBody(editor, group, item.color, local, own, geometry);
        anchor = M.project(M.add(local(0, 0, -0.33), [0, 0.38, 0]), vp, size);
        if (anchor && (anchor[2] < 0 || anchor[2] > 1)) anchor = null;
      }
      if (
        anchor &&
        anchor[0] >= 0 &&
        anchor[0] <= size[0] &&
        anchor[1] >= 0 &&
        anchor[1] <= size[1]
      )
        drawTag(editor, group, item.label, item.color, anchor);
    });
  }
}
