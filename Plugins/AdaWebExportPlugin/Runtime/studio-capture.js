// A WebGPU canvas can only be read between the engine drawing a frame and that
// frame reaching the screen, so a single read is often blank. Read on
// successive animation frames until the picture is there.
function hasPicture(context, width, height) {
  const { data } = context.getImageData(0, 0, width, height);
  for (let index = 0; index < data.length; index += 4)
    if (data[index] || data[index + 1] || data[index + 2]) return true;
  return false;
}

export async function captureLiveFrame(
  source,
  {
    createCanvas = () => document.createElement("canvas"),
    nextFrame = () => new Promise((resolve) => requestAnimationFrame(resolve)),
    attempts = 60,
    maxWidth = 1024,
  } = {},
) {
  const probe = createCanvas();
  probe.width = 32;
  probe.height = 20;
  const probeContext = probe.getContext("2d", { willReadFrequently: true });
  const image = createCanvas();
  const scale = Math.min(1, maxWidth / source.width);
  image.width = Math.max(1, Math.round(source.width * scale));
  image.height = Math.max(1, Math.round(source.height * scale));
  const context = image.getContext("2d");
  for (let attempt = 1; ; attempt++) {
    await nextFrame();
    probeContext.drawImage(source, 0, 0, probe.width, probe.height);
    // Copy in the same task: the next frame may already have taken it away.
    context.drawImage(source, 0, 0, image.width, image.height);
    if (
      attempt >= attempts ||
      hasPicture(probeContext, probe.width, probe.height)
    )
      return image;
  }
}
