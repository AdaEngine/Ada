import { LocalizedError } from "./localization.js";

export const drawingColors = ["#ff5d6c", "#ffd23f", "#53b7ff"];

// Points are fractions of the frame, so a drawing fits any image size.
export const newStroke = (tool, color, point) => ({
  tool,
  color,
  points: [point],
});

export function extendStroke(stroke, point) {
  if (stroke.tool === "text") return stroke;
  if (stroke.tool !== "pen")
    return { ...stroke, points: [stroke.points[0], point] };
  const [x, y] = stroke.points.at(-1);
  if (
    stroke.points.length >= 2000 ||
    Math.hypot(point[0] - x, point[1] - y) < 0.002
  )
    return stroke;
  return { ...stroke, points: [...stroke.points, point] };
}

export function isVisible(stroke) {
  if (stroke.tool === "pen") return true;
  if (stroke.tool === "text") return !!stroke.text?.trim();
  if (stroke.points.length < 2) return false;
  const [[x, y], [endX, endY]] = stroke.points;
  return Math.hypot(endX - x, endY - y) > 0.01;
}

export function renderStrokes(context, strokes, width, height) {
  const line = Math.max(2, width / 260);
  const at = ([x, y]) => [x * width, y * height];
  for (const stroke of strokes) {
    context.strokeStyle = context.fillStyle = stroke.color;
    context.lineWidth = line;
    context.lineCap = context.lineJoin = "round";
    const [x, y] = at(stroke.points[0]);
    const [endX, endY] = at(stroke.points.at(-1));
    if (stroke.tool === "rect") {
      context.strokeRect(x, y, endX - x, endY - y);
    } else if (stroke.tool === "text") {
      context.font = `600 ${Math.round(line * 7)}px Inter, "Segoe UI", sans-serif`;
      // A dark edge keeps labels readable over a bright sky.
      context.lineWidth = line * 1.4;
      context.strokeStyle = "#101112";
      context.strokeText(stroke.text, x, y);
      context.fillText(stroke.text, x, y);
    } else {
      context.beginPath();
      context.moveTo(x, y);
      if (stroke.tool === "pen") {
        for (const point of stroke.points) context.lineTo(...at(point));
      } else {
        context.lineTo(endX, endY);
        const angle = Math.atan2(endY - y, endX - x);
        for (const side of [-0.5, 0.5]) {
          context.moveTo(endX, endY);
          context.lineTo(
            endX - line * 6 * Math.cos(angle + side),
            endY - line * 6 * Math.sin(angle + side),
          );
        }
      }
      context.stroke();
    }
  }
}

const createCanvas = (width, height) =>
  Object.assign(document.createElement("canvas"), { width, height });

/** The frame with its drawing, small enough for a chat attachment. */
export function composeDrawing(frame, strokes, canvas = createCanvas) {
  for (const scale of [1, 0.75, 0.5]) {
    const width = Math.max(1, Math.round(frame.width * scale));
    const height = Math.max(1, Math.round(frame.height * scale));
    const image = canvas(width, height);
    const context = image.getContext("2d");
    context.drawImage(frame, 0, 0, width, height);
    renderStrokes(context, strokes, width, height);
    for (const quality of [0.65, 0.45, 0.3, 0.2]) {
      const data = image.toDataURL("image/jpeg", quality);
      if (data.length <= 96 * 1024) return data;
    }
  }
  throw new LocalizedError("The preview image is unavailable");
}
