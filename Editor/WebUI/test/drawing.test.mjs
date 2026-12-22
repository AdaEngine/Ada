import test from "node:test";
import assert from "node:assert/strict";
import { Studio } from "../src/studio.js";
import { Document, template } from "../src/documents.js";
import {
  composeDrawing,
  extendStroke,
  isVisible,
  newStroke,
  renderStrokes,
} from "../src/drawing.js";

test("pen strokes follow the pointer; shapes keep two corners", () => {
  let pen = newStroke("pen", "#ff5d6c", [0, 0]);
  pen = extendStroke(pen, [0.1, 0.1]);
  pen = extendStroke(pen, [0.1001, 0.1001]);
  pen = extendStroke(pen, [0.2, 0.2]);
  assert.equal(pen.points.length, 3);
  let rect = newStroke("rect", "#ffd23f", [0.2, 0.2]);
  rect = extendStroke(rect, [0.4, 0.4]);
  rect = extendStroke(rect, [0.5, 0.6]);
  assert.deepEqual(rect.points, [
    [0.2, 0.2],
    [0.5, 0.6],
  ]);
});

test("accidental clicks and empty labels leave nothing", () => {
  assert.equal(isVisible(newStroke("rect", "#ffd23f", [0.2, 0.2])), false);
  assert.equal(isVisible(newStroke("arrow", "#ffd23f", [0.2, 0.2])), false);
  assert.equal(
    isVisible({ ...newStroke("text", "#ffd23f", [0.2, 0.2]), text: "  " }),
    false,
  );
  assert.equal(isVisible(newStroke("pen", "#ffd23f", [0.2, 0.2])), true);
});

function recorder() {
  const calls = [];
  const context = new Proxy(
    {},
    {
      get: (target, name) =>
        name in target
          ? target[name]
          : (...args) => calls.push([name, ...args]),
    },
  );
  return { context, calls };
}

test("strokes are drawn at the size of the target image", () => {
  const { context, calls } = recorder();
  renderStrokes(
    context,
    [
      extendStroke(newStroke("rect", "#53b7ff", [0.25, 0.5]), [0.75, 1]),
      { ...newStroke("text", "#53b7ff", [0.5, 0.5]), text: "сюда ящик" },
      extendStroke(newStroke("arrow", "#53b7ff", [0, 0]), [1, 0]),
    ],
    800,
    400,
  );
  assert.deepEqual(
    calls.find((c) => c[0] === "strokeRect"),
    ["strokeRect", 200, 200, 400, 200],
  );
  assert.deepEqual(
    calls.find((c) => c[0] === "fillText"),
    ["fillText", "сюда ящик", 400, 200],
  );
  assert.equal(calls.filter((c) => c[0] === "lineTo").length, 3);
});

test("the composed frame stays within the attachment limit", () => {
  const sizes = [];
  const canvas = (width, height) => ({
    width,
    height,
    getContext: () => recorder().context,
    toDataURL(type, quality) {
      sizes.push([this.width, quality]);
      return (
        "data:image/jpeg;base64," +
        "A".repeat(Math.round(this.width * this.height * quality * 0.5))
      );
    },
  });
  const image = composeDrawing(
    { width: 1024, height: 640 },
    [newStroke("pen", "#ff5d6c", [0.5, 0.5])],
    canvas,
  );
  assert.ok(image.length <= 96 * 1024);
  assert.ok(sizes.length > 1);
});

test("a drawing becomes one numbered attachment and nothing is sent", () => {
  globalThis.window = { addEventListener() {} };
  const s = new Studio();
  s.document = new Document(template(3));
  s.changed = () => {};
  s.emit = () => {};
  s.updateChat(() => {});
  s.toggleAnnotations();
  const image = "data:image/jpeg;base64,QUJD";
  s.attachDrawing(image, "  ");
  const [item] = s.session.annotations;
  assert.equal(s.session.annotations.length, 1);
  assert.equal(item.number, 1);
  assert.equal(item.image, image);
  assert.equal(item.target.drawing, true);
  assert.ok(item.note);
  assert.ok(s.prompt.includes(item.fragment));
  assert.equal(s.annotationMode, false);
  assert.equal(s.running, false);
});
