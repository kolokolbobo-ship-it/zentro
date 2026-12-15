// Generates Zetti's original sound assets (synthesized, no samples/copyrighted
// music). Run: node tool/generate_zetti_audio.mjs
// Output: assets/audio/{dance-melody,kick,jump,land,success,sad}.wav
// 16-bit PCM mono 22050 Hz.

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const SR = 22050;
const outDir = join(dirname(fileURLToPath(import.meta.url)), '..', 'assets', 'audio');
mkdirSync(outDir, { recursive: true });

const midi = (n) => 440 * Math.pow(2, (n - 69) / 12);

function encodeWav(samples) {
  const n = samples.length;
  const buf = Buffer.alloc(44 + n * 2);
  buf.write('RIFF', 0);
  buf.writeUInt32LE(36 + n * 2, 4);
  buf.write('WAVE', 8);
  buf.write('fmt ', 12);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20); // PCM
  buf.writeUInt16LE(1, 22); // mono
  buf.writeUInt32LE(SR, 24);
  buf.writeUInt32LE(SR * 2, 28);
  buf.writeUInt16LE(2, 32);
  buf.writeUInt16LE(16, 34);
  buf.write('data', 36);
  buf.writeUInt32LE(n * 2, 40);
  for (let i = 0; i < n; i++) {
    const s = Math.max(-1, Math.min(1, samples[i]));
    buf.writeInt16LE(Math.round(s * 32767), 44 + i * 2);
  }
  return buf;
}

function save(name, samples, peak = 0.9) {
  let max = 0;
  for (const s of samples) max = Math.max(max, Math.abs(s));
  const gain = max > 0 ? peak / max : 1;
  const out = Float32Array.from(samples, (s) => s * gain);
  writeFileSync(join(outDir, name), encodeWav(out));
  console.log(name, (out.length / SR).toFixed(2) + 's');
}

function make(seconds) { return new Float32Array(Math.ceil(seconds * SR)); }

function tone(buf, { start = 0, dur, freq, type = 'sine', vol = 0.5, glideTo = null, decay = 6 }) {
  const s0 = Math.floor(start * SR);
  const len = Math.floor(dur * SR);
  let phase = 0;
  for (let i = 0; i < len && s0 + i < buf.length; i++) {
    const t = i / SR;
    const f = glideTo ? freq + (glideTo - freq) * (i / len) : freq;
    phase += (2 * Math.PI * f) / SR;
    let v;
    if (type === 'sine') v = Math.sin(phase);
    else if (type === 'triangle') v = (2 / Math.PI) * Math.asin(Math.sin(phase));
    else v = Math.sin(phase) + 0.35 * Math.sin(phase * 2) + 0.12 * Math.sin(phase * 3); // soft square-ish
    const env = Math.exp(-decay * t) * Math.min(1, t * 40);
    buf[s0 + i] += v * vol * env;
  }
}

function noiseBurst(buf, { start = 0, dur = 0.03, vol = 0.3 }) {
  const s0 = Math.floor(start * SR);
  const len = Math.floor(dur * SR);
  let seed = 22222;
  for (let i = 0; i < len && s0 + i < buf.length; i++) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    const r = (seed / 0x7fffffff) * 2 - 1;
    buf[s0 + i] += r * vol * (1 - i / len);
  }
}

// --- Dance melody: 8 s seamless loop, original pentatonic groove ---
{
  const buf = make(8);
  const step = 0.5; // eighth notes
  // Melody (MIDI): cheerful original line over C – Am – F – G.
  const melody = [
    72, 76, 79, 76, 69, 72, 76, 74,
    77, 76, 74, 72, 74, 72, 69, 67,
  ];
  melody.forEach((n, i) => {
    tone(buf, { start: i * step, dur: 0.42, freq: midi(n), type: 'soft', vol: 0.32, decay: 3.2 });
    tone(buf, { start: i * step, dur: 0.2, freq: midi(n) * 2, type: 'sine', vol: 0.07, decay: 8 });
  });
  const bassLine = [48, 55, 57, 53]; // C3 G3 A3 F3 per bar (2 s each)
  bassLine.forEach((root, bar) => {
    for (let beat = 0; beat < 4; beat++) {
      tone(buf, { start: bar * 2 + beat, dur: 0.9, freq: midi(root), type: 'triangle', vol: 0.30, decay: 2.2 });
    }
    // soft kick on beats 1 and 3
    tone(buf, { start: bar * 2, dur: 0.16, freq: 120, glideTo: 45, type: 'sine', vol: 0.5, decay: 22 });
    tone(buf, { start: bar * 2 + 1, dur: 0.16, freq: 120, glideTo: 45, type: 'sine', vol: 0.5, decay: 22 });
    // hat tick on off-beats
    noiseBurst(buf, { start: bar * 2 + 0.5, dur: 0.03, vol: 0.05 });
    noiseBurst(buf, { start: bar * 2 + 1.5, dur: 0.03, vol: 0.05 });
  });
  // 10 ms crossfade guard at the loop point to avoid clicks.
  const fade = Math.floor(0.01 * SR);
  for (let i = 0; i < fade; i++) {
    const k = i / fade;
    buf[buf.length - fade + i] *= 1 - k;
    buf[i] *= k;
  }
  save('dance-melody.wav', buf, 0.75);
}

// --- One-shots ---
{
  const kick = make(0.22);
  tone(kick, { dur: 0.2, freq: 160, glideTo: 42, type: 'sine', vol: 0.95, decay: 20 });
  noiseBurst(kick, { dur: 0.012, vol: 0.25 });
  save('kick.wav', kick, 0.95);

  const jump = make(0.3);
  tone(jump, { dur: 0.26, freq: 320, glideTo: 760, type: 'sine', vol: 0.6, decay: 5 });
  save('jump.wav', jump, 0.8);

  const land = make(0.18);
  tone(land, { dur: 0.16, freq: 130, glideTo: 55, type: 'sine', vol: 0.8, decay: 18 });
  noiseBurst(land, { dur: 0.02, vol: 0.12 });
  save('land.wav', land, 0.85);

  const success = make(0.85);
  [72, 76, 79, 84].forEach((n, i) => {
    tone(success, { start: i * 0.11, dur: 0.5, freq: midi(n), type: 'soft', vol: 0.5, decay: 4 });
  });
  tone(success, { start: 0.44, dur: 0.4, freq: midi(88), type: 'sine', vol: 0.12, decay: 6 });
  save('success.wav', success, 0.85);

  const sad = make(0.65);
  tone(sad, { dur: 0.3, freq: midi(69), type: 'triangle', vol: 0.55, decay: 4 });
  tone(sad, { start: 0.24, dur: 0.4, freq: midi(65), type: 'triangle', vol: 0.55, decay: 4 });
  save('sad.wav', sad, 0.8);
}
console.log('done ->', outDir);
