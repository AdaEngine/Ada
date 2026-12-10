import test from "node:test";
import assert from "node:assert/strict";
import { captureLiveFrame } from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-capture.js";

// A WebGPU canvas reads as black once its frame is already on screen.
function player(visibleOn) {
  let frame = 0;
  const source = { width: 2048, height: 1000 };
  const createCanvas = () => ({
    getContext: () => {
      let lit = false;
      return {
        drawImage: () => (lit = visibleOn(frame)),
        getImageData: (x, y, width, height) => ({
          data: new Uint8Array(width * height * 4).fill(lit ? 90 : 0),
        }),
      };
    },
  });
  const nextFrame = async () => void frame++;
  return { source, options: { createCanvas, nextFrame }, frames: () => frame };
}

test("the capture waits for a frame that still holds the picture", async () => {
  const live = player((frame) => frame === 7);
  const image = await captureLiveFrame(live.source, live.options);
  assert.equal(live.frames(), 7);
  assert.equal(image.width, 1024);
  assert.equal(image.height, 500);
});

test("a scene that really is black is returned after a bounded wait", async () => {
  const dark = player(() => false);
  const image = await captureLiveFrame(dark.source, dark.options);
  assert.equal(image.width, 1024);
  assert.equal(dark.frames(), 60);
});

test("a frame can be kept at the size of the canvas", async () => {
  const live = player((frame) => frame === 1);
  const image = await captureLiveFrame(live.source, {
    ...live.options,
    maxWidth: 4096,
  });
  assert.equal(image.width, 2048);
  assert.equal(image.height, 1000);
});
