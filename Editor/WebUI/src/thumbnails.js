import { bytes } from "./platform.js";
import { contentKey, waveform } from "./project-files.js";

// Keyed by file content, so renames and re-uploads reuse the work.
const audio = new Map();

function remember(cache, key, create, limit = 128) {
  if (cache.has(key)) return cache.get(key);
  const value = create();
  cache.set(key, value);
  // A failure is retried the next time it is asked for.
  value.catch(() => cache.get(key) === value && cache.delete(key));
  if (cache.size > limit) cache.delete(cache.keys().next().value);
  return value;
}

/** Duration and peaks of a sound, decoded in the browser. */
export function audioSummary(data) {
  return remember(audio, contentKey(data), async () => {
    const context = new OfflineAudioContext(1, 1, 44100);
    const buffer = await context.decodeAudioData(bytes(data).buffer);
    return {
      duration: buffer.duration,
      peaks: waveform(buffer.getChannelData(0)),
    };
  });
}

export const imageURL = (path, data) =>
  `data:image/${/\.png$/i.test(path) ? "png" : "jpeg"};base64,${data}`;

export const audioURL = (path, data) =>
  `data:audio/${/\.ogg$/i.test(path) ? "ogg" : "wav"};base64,${data}`;
