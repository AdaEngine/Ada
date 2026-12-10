import test from "node:test";
import assert from "node:assert/strict";
import { menuPlacement } from "../src/ui/menu-placement.js";

const viewport = { width: 1440, height: 900 };

test("a popup near the bottom edge opens upwards within the window", () => {
  const place = menuPlacement(
    { left: 1174, right: 1392, top: 454, bottom: 495 },
    260,
    "start",
    { width: 1440, height: 700 },
  );
  assert.equal(place.left, 1172);
  assert.equal(place.bottom, 252);
  assert.equal(place.maxHeight, 440);
  assert.equal(place.top, undefined);
});

test("a popup with room below opens downwards and is bounded by it", () => {
  const place = menuPlacement(
    { left: 500, right: 600, top: 20, bottom: 58 },
    208,
    "end",
    viewport,
  );
  assert.deepEqual(place, { left: 392, maxHeight: 828, top: 64 });
});
