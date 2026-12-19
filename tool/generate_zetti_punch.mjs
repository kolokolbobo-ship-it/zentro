/// Generates the extra Zetti one-shots (wall punch + crack) in the same
/// synthesized style as generate_zetti_audio.mjs. Run:
///   node tool/generate_zetti_punch.mjs
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const SR = 22050;
const outDir = join(dirname(fileURLToPath(import.meta.url)), '..', 'assets', 'audio');
mkdirSync(outDir, { recursive: true });

function encodeWav(samples) {
  const n = samples.length;
  const buf = Buffer.alloc(44 + n * 2);
  buf.write('RIFF', 0);
  buf.writeUInt32LE(36 + n * 2, 4);
  buf.write('WAVE', 8);
  buf.write('fmt ', 12);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20);
  buf.writeUInt16LE(1, 22);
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
  writeFileSync(join(outDir, name), encodeWav(Float32Array.from(samples, (s) => s * gain)));
  console.log(name);
}
function make(sec) { return new Float32Array(Math.ceil(sec * SR)); }
function tone(buf, { start = 0, dur, freq, glideTo = null, vol = 0.8, decay = 18 }) {
  const s0 = Math.floor(start * SR);
  const len = Math.floor(dur * SR);
  let phase = 0;
  for (let i = 0; i < len && s0 + i < buf.length; i++) {
    const f = glideTo ? freq + (glideTo - freq) * (i / len) : freq;
    phase += (2 * Math.PI * f) / SR;
    buf[s0 + i] += Math.sin(phase) * vol * Math.exp(-decay * (i / SR)) * Math.min(1, (i / SR) * 60);
  }
}
function noise(buf, { start = 0, dur, vol = 0.4, decay = 14, seed0 = 999 }) {
  const s0 = Math.floor(start * SR);
  const len = Math.floor(dur * SR);
  let seed = seed0;
  let prev = 0;
  for (let i = 0; i < len && s0 + i < buf.length; i++) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    const r = (seed / 0x7fffffff) * 2 - 1;
    // crude high-pass: brightness for the crack transient
    const hp = r - prev * 0.72;
    prev = r;
    buf[s0 + i] += hp * vol * Math.exp(-decay * (i / SR));
  }
}

// Punch: deep thump + knuckle noise.
{
  const buf = make(0.28);
  tone(buf, { dur: 0.24, freq: 150, glideTo: 40, vol: 0.95, decay: 16 });
  noise(buf, { dur: 0.05, vol: 0.5, decay: 30, seed0: 4242 });
  save('punch.wav', buf, 0.95);
}
// Crack: bright shard burst.
{
  const buf = make(0.4);
  noise(buf, { dur: 0.35, vol: 0.6, decay: 9, seed0: 777 });
  tone(buf, { dur: 0.1, freq: 2400, glideTo: 900, vol: 0.18, decay: 22 });
  save('crack.wav', buf, 0.85);
}
console.log('done');
