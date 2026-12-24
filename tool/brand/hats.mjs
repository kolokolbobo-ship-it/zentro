// Puts the current mark on Zetti's hats:  node hats.mjs
// Reads the renders as they were first made, from git, so it can run again.
import { Resvg } from '@resvg/resvg-js';
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { crc32, deflateSync } from 'node:zlib';
import { BOTTOM, TOP, svgPath } from './generate.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const ORIGINAL = 'de8377e'; // the last commit with the first mark on the hats
const SIDE = 1024;

const wrap = (body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${SIDE} ${SIDE}">${body}</svg>`;
const image = (png, x = 0) => `<image href="data:image/png;base64,${png.toString('base64')}" x="${x}" width="${SIDE}" height="${SIDE}"/>`;

function encode(rgba) {
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(crc32(body), body.length + 4);
    return out;
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(SIDE, 0);
  head.writeUInt32BE(SIDE, 4);
  head.set([8, 6], 8);
  const rows = Buffer.alloc(SIDE * (SIDE * 4 + 1));
  for (let y = 0; y < SIDE; y++) rgba.copy(rows, y * (SIDE * 4 + 1) + 1, y * SIDE * 4, (y + 1) * SIDE * 4);
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', deflateSync(rows)), chunk('IEND', Buffer.alloc(0))]);
}

/** Smooth cloth: the white of the old mark is filled in from its edge. */
function dye(png, [x0, y0, x1, y1]) {
  const px = Buffer.from(new Resvg(wrap(image(png))).render().pixels);
  const at = (x, y) => (y * SIDE + x) * 4;
  const white = new Set();
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      if (px[at(x, y) + 1] < 135) continue; // the violet cloth has little green
      for (let j = -4; j <= 4; j++) for (let i = -4; i <= 4; i++) white.add(at(x + i, y + j));
    }
  }
  const cells = [...white];
  for (let c = 0; c < 3; c++) {
    const v = Float32Array.from({ length: SIDE * SIDE }, (_, i) => px[i * 4 + c]);
    for (const p of cells) v[p / 4] = 100;
    for (let round = 0; round < 1500; round++) {
      for (const p of cells) {
        const i = p / 4;
        v[i] += 1.85 * ((v[i - 1] + v[i + 1] + v[i - SIDE] + v[i + SIDE]) / 4 - v[i]);
      }
    }
    // The weave: a little of the unevenness that cloth has beside the mark.
    for (const p of cells) px[p + c] = v[p / 4] + (((p / 4) % SIDE + ((p / 4 / SIDE) | 0) * 2) % 4) - 1.5;
  }
  return encode(px);
}

/** Knitted cloth: ribs from the left of the old mark fade into ribs from the right. */
function knit(png, [x, y, w, h], [left, right]) {
  return Buffer.from(new Resvg(wrap(`<defs>
<linearGradient id="side"><stop offset=".35" stop-color="#fff"/><stop offset=".65" stop-color="#000"/></linearGradient>
<filter id="soft"><feGaussianBlur stdDeviation="3"/></filter>
<mask id="left" maskUnits="userSpaceOnUse" x="0" y="0" width="${SIDE}" height="${SIDE}"><rect x="${x}" y="${y}" width="${w}" height="${h}" fill="url(#side)"/></mask>
<mask id="patch" maskUnits="userSpaceOnUse" x="0" y="0" width="${SIDE}" height="${SIDE}"><rect x="${x + 4}" y="${y + 4}" width="${w - 8}" height="${h - 8}" rx="8" fill="#fff" filter="url(#soft)"/></mask></defs>
${image(png)}<g mask="url(#patch)">${image(png, -right)}<g mask="url(#left)">${image(png, -left)}</g></g>`)).render().asPng());
}

const HATS = {
  cap: { clean: (png) => dye(png, [445, 128, 580, 250]), mark: [462, 138, 100] },
  beanie: { clean: (png) => knit(png, [464, 248, 96, 86], [-98, 97]), mark: [473, 252, 78] },
};
for (const [hat, { clean, mark: [x, y, side] }] of Object.entries(HATS)) {
  for (const file of [`zetti-${hat}.png`, `zetti-${hat}-body.png`]) {
    const path = `assets/branding/${file}`;
    const png = clean(execFileSync('git', ['show', `${ORIGINAL}:${path}`], { cwd: root, maxBuffer: 1 << 26 }));
    const mark = `<g transform="translate(${x} ${y}) scale(${side / 100}) skewX(-2)" opacity=".94"><path fill="#fff" d="${svgPath(TOP)}"/><path fill="#0B0714" d="${svgPath(BOTTOM)}"/></g>`;
    writeFileSync(resolve(root, path), new Resvg(wrap(image(png) + mark)).render().asPng());
  }
}
console.log('Hats written');
