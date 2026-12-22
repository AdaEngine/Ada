import { base64 } from "./platform.js";

// Original eight-bar scores. A voice wraps into the beginning of the loop so
// its release is audible over the downbeat without a crossfade or a silent tail.
const scores = {
  forest: [
    88,
    50,
    [0, 7, 9, 4, 0, 7, 5, 4],
    [12, 16, 19, 23, 21, 19, 16, 14],
    0.06,
  ],
  ice: [
    96,
    53,
    [0, 5, 9, 7, 0, 5, 4, 7],
    [19, 26, 23, 21, 16, 19, 14, 12],
    0.12,
  ],
  lava: [
    136,
    45,
    [0, 0, 3, 5, 0, 7, 8, 7],
    [12, 15, 12, 19, 17, 15, 12, 10],
    0.8,
  ],
  roofs: [
    124,
    48,
    [0, 9, 5, 7, 0, 4, 5, 7],
    [16, 19, 21, 26, 24, 21, 19, 14],
    0.5,
  ],
  ruins: [84, 43, [0, 3, 0, 5, 0, 8, 5, 7], [12, 7, 12, 15, 14, 10, 7, 5], 0.7],
  station: [
    118,
    47,
    [0, 0, 8, 5, 0, 3, 8, 7],
    [24, 19, 15, 19, 24, 26, 27, 19],
    0.38,
  ],
};
const rate = 22050;
const tau = Math.PI * 2;
function instrument(seconds, write) {
  const pcm = new Float32Array(Math.round(seconds * rate));
  function voice(at, note, length, level, kind = "bell") {
    const start = Math.round(at * rate);
    const omega = tau * 440 * 2 ** ((note - 69) / 12);
    const pad = kind === "pad";
    let seed = 711;
    for (let i = 0; i < length * rate; i++) {
      const t = i / rate,
        phase = t * omega,
        p = t / length;
      const attack = Math.min(1, t / (pad ? 0.12 : 0.005));
      const envelope = attack * (1 - p) ** (pad ? 1 : 3);
      let v;
      if (kind === "drum") v = Math.sin(phase + 18 * (1 - Math.exp(-45 * t)));
      else if (kind === "hat") {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        v = (seed / 2147483648 - 1) * Math.exp(-90 * t);
      } else if (pad) v = (Math.sin(phase) + Math.sin(phase * 1.003)) * 0.5;
      else
        v = Math.sin(phase + Math.sin(phase * 2.005) * Math.exp(-7 * t) * 1.3);
      pcm[(start + i) % pcm.length] += level * envelope * v;
    }
  }
  write(voice);
  const bytes = new Uint8Array(44 + pcm.length * 2),
    view = new DataView(bytes.buffer);
  const label = (index, text) =>
    bytes.set(new TextEncoder().encode(text), index);
  const u32 = (index, n) => view.setUint32(index, n, true);
  label(0, "RIFF");
  u32(4, bytes.length - 8);
  label(8, "WAVEfmt ");
  u32(16, 16);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  u32(24, rate);
  u32(28, rate * 2);
  view.setUint16(32, 2, true);
  view.setUint16(34, 16, true);
  label(36, "data");
  u32(40, bytes.length - 44);
  for (let i = 0; i < pcm.length; i++)
    view.setInt16(44 + i * 2, Math.round(30000 * Math.tanh(pcm[i])), true);
  return base64(bytes);
}

export function soundtrack(world, needed) {
  const [tempo, root, bass, melody, drive] = scores[world];
  const beat = 60 / tempo;
  const score = () =>
    instrument(32 * beat, (voice) => {
      for (let bar = 0; bar < 8; bar++) {
        const time = 4 * bar * beat,
          base = root + bass[bar];
        for (const interval of [0, 7, 12])
          voice(time, base + interval, beat * 5, 0.12, "pad");
        for (let j = 0; j < 4; j++) {
          const at = time + beat * j;
          voice(at, 35, 0.31, drive * (j % 2 ? 0.19 : 0.5), "drum");
          voice(at + beat * 0.5, 65, 0.12, drive * 0.23, "hat");
          if (j === 0 || j === 2) voice(at, base - 12, beat * 1.8, 0.27);
          if ((bar + j) % 4 === 3) continue;
          const pitch = root + melody[(bar * 3 + j + (bar > 3 ? 1 : 0)) % 8];
          const when = at + (j % 2 ? beat * 0.5 : 0);
          voice(when, pitch, beat * 1.36, 0.24);
          voice(when + beat * 0.75, pitch, beat, 0.055);
        }
      }
    });
  const arpeggio = (notes, spacing) =>
    instrument(notes.length * spacing + 0.52, (voice) => {
      notes.forEach((note, i) => voice(i * spacing, root + note, 0.5, 0.52));
    });
  const voices = {
    Score: score,
    Jump: () => arpeggio([12, 19], 0.06),
    Land: () =>
      instrument(0.25, (v) => {
        v(0, 39, 0.24, 0.55, "drum");
        v(0, 45, 0.1, 0.3, "hat");
      }),
    Reward: () => arpeggio([19, 24, 28], 0.07),
    Victory: () => arpeggio([12, 16, 19, 24, 28, 31], 0.115),
    Fall: () => arpeggio([10, 7, 3, 0], 0.09),
  };
  return Object.fromEntries(needed.map((name) => [name, voices[name]()]));
}
